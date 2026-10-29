-- =============================================================================
-- vvvf_inverter
-- Núcleo del inversor trifásico VVVF (modulación por ancho de pulso).
--
--   DDS fundamental (30 bits) ─┬─> fase U = θ
--                              ├─> fase V = θ - 120°   (2^30/3)
--                              └─> fase W = θ + 120°
--        │
--        ▼  muestreo regular: en cada pico/valle de la portadora un
--           secuenciador (1 ROM síncrona + 1 multiplicador compartidos) calcula
--   seno(θ) × amplitud  ──>  [inyección SVPWM opcional]  ──>  umbrales
--        │
--        ▼
--   comparador con portadora triangular de 16 bits
--        │       (asíncrona: DDS propio | síncrona: N × θ, enganchada en fase)
--        ▼
--   3 × vvvf_deadtime  ──>  6 compuertas IGBT
--
-- Referencias:
--   freq_ref    : 0.1 Hz por LSB (900 = 90.0 Hz)
--   voltage_ref : 0..4095 -> índice de modulación 0..1
--                 (con G_SVPWM = true el máximo lineal sube a 2/sqrt(3))
--   sync_n      : 0 = portadora asíncrona de carrier_hz Hz; N>0 = N pulsos/ciclo
--                 (usar N impar y múltiplo de 3 para simetría trifásica)
--   enable      : '0' apaga los 6 IGBTs (motor en rueda libre)
-- =============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.vvvf_inverter_pkg.all;

entity vvvf_inverter is
    generic (
        G_DEADTIME_CLKS  : positive := DEADTIME_CLKS;
        G_MIN_PULSE_CLKS : natural  := MIN_PULSE_CLKS;
        G_SVPWM          : boolean  := true
    );
    port (
        clk              : in  std_logic;
        reset            : in  std_logic;
        enable           : in  std_logic := '1';
        voltage_ref      : in  std_logic_vector(11 downto 0);
        freq_ref         : in  std_logic_vector(FREQ_REF_BITS - 1 downto 0);
        sync_n           : in  std_logic_vector(SYNC_N_BITS - 1 downto 0) := (others => '0');
        carrier_hz       : in  std_logic_vector(CARRIER_HZ_BITS - 1 downto 0) :=
                               std_logic_vector(to_unsigned(PWM_FREQ_MIN, CARRIER_HZ_BITS));
        pwm_u_high       : out std_logic;
        pwm_u_low        : out std_logic;
        pwm_v_high       : out std_logic;
        pwm_v_low        : out std_logic;
        pwm_w_high       : out std_logic;
        pwm_w_low        : out std_logic;
        phase_sync       : out std_logic;   -- '1' durante el semiciclo positivo de U
        pwm_freq_out     : out std_logic;   -- onda cuadrada a la frecuencia de portadora
        phase_index_out  : out std_logic_vector(7 downto 0)
    );
end entity vvvf_inverter;

architecture rtl of vvvf_inverter is

    -- ---------------------------------------------------------------- DDS
    subtype inc_t is integer range 0 to PHASE_MOD / 2 - 1;
    signal theta        : phase_t := 0;
    signal fund_inc     : inc_t := 0;
    signal fund_inc_c   : inc_t;

    -- ---------------------------------------------------------- portadora
    signal carr_async   : phase_t := 0;
    signal carr_inc     : inc_t := 0;
    signal carr_inc_c   : inc_t;
    signal carr_sync    : phase_t := 0;
    signal sync_inc_c   : phase_t;             -- N * fund_inc (mod 2^30)
    signal sync_n_i     : integer range 0 to 2 ** SYNC_N_BITS - 1;
    signal sync_n_d     : integer range 0 to 2 ** SYNC_N_BITS - 1 := 0;
    signal carr_phase   : phase_t := 0;
    signal carr_msb_d   : std_logic := '0';
    subtype tri_t is integer range 0 to 65535;
    signal tri          : tri_t := 0;
    signal sample_req   : std_logic := '0';

    -- Cuarto de ciclo de portadora: alinea picos/valles con θ = 90° (simetría)
    constant QUARTER    : phase_t := PHASE_MOD / 4;

    function wrap_add(a, b : phase_t) return phase_t is
    begin
        return (a + b) mod PHASE_MOD;          -- a + b < 2^31: sin desbordamiento
    end function;

    function msb_of(p : phase_t) return std_logic is
    begin
        if p >= PHASE_MOD / 2 then return '1'; else return '0'; end if;
    end function;

    function rom_index(p : phase_t) return natural is
    begin
        return p / 2 ** (PHASE_BITS - SINE_ADDR_BITS);
    end function;

    -- --------------------------------------------- ROM seno (síncrona -> M9K)
    constant SINE_ROM   : sine_table_type := make_sine_table;
    signal rom_addr     : integer range 0 to SINE_POINTS - 1 := 0;
    signal rom_data     : signed(11 downto 0) := (others => '0');

    -- ------------------------------------------------ secuenciador U, V, W
    subtype ampl_t is integer range 0 to 8191;
    subtype duty_t is integer range -65536 to 65535;   -- ±32768 = ± media escala
    subtype thr_t  is integer range 0 to 65536;        -- 65536 = siempre encendido
    signal ampl_c       : ampl_t;
    signal ampl         : ampl_t := 0;
    signal step         : integer range 0 to 5 := 0;
    signal busy         : std_logic := '0';
    signal th_v, th_w   : phase_t := 0;
    signal d_u, d_v     : duty_t := 0;

    signal thr_u, thr_v, thr_w    : thr_t := 32768;
    signal want_u, want_v, want_w : std_logic := '0';

    -- Saturación cerca de 0 % / 100 % (evita pulsos de 1 ciclo en los extremos)
    constant THR_EDGE   : integer := 64;

    function to_thr(d : integer) return thr_t is
        variable t : integer;
    begin
        t := 32768 + d;
        if t <= THR_EDGE then
            return 0;
        elsif t >= 65536 - THR_EDGE then
            return 65536;
        else
            return t;
        end if;
    end function;

    function max3(a, b, c : integer) return integer is
    begin
        if a >= b and a >= c then return a;
        elsif b >= c then return b;
        else return c;
        end if;
    end function;

    function min3(a, b, c : integer) return integer is
    begin
        if a <= b and a <= c then return a;
        elsif b <= c then return b;
        else return c;
        end if;
    end function;

begin

    -- =========================================================================
    -- Incrementos DDS y amplitud
    -- Productos combinacionales (sólo cambian cuando cambian las referencias)
    -- registrados antes de llegar a los acumuladores.
    -- =========================================================================
    fund_inc_c <= (to_integer(unsigned(freq_ref)) * FREQ_INC_MULT + 2 ** 17) / 2 ** 18;
    carr_inc_c <= (to_integer(unsigned(carrier_hz)) * CARRIER_INC_MULT + 2 ** 11) / 2 ** 12;
    ampl_c     <= (to_integer(unsigned(voltage_ref)) * SVPWM_GAIN_Q12) / 2 ** 12 when G_SVPWM else
                  to_integer(unsigned(voltage_ref));
    -- N * inc (mod 2^30): la portadora síncrona avanza exactamente N veces más rápido que θ
    sync_n_i   <= to_integer(unsigned(sync_n));
    sync_inc_c <= to_integer(resize(to_unsigned(fund_inc, PHASE_BITS) * unsigned(sync_n), PHASE_BITS));

    process(clk, reset)
    begin
        if reset = '1' then
            fund_inc <= 0;
            carr_inc <= 0;
            ampl     <= 0;
        elsif rising_edge(clk) then
            fund_inc <= fund_inc_c;
            carr_inc <= carr_inc_c;
            ampl     <= ampl_c;
        end if;
    end process;

    -- =========================================================================
    -- Acumuladores de fase
    --   carr_sync = N·θ + 90° se mantiene exacto incrementándolo con N·inc en el
    --   mismo ciclo que θ; al cambiar N se re-engancha con una multiplicación.
    -- =========================================================================
    process(clk, reset)
        variable theta_next : phase_t;
        variable prod       : unsigned(PHASE_BITS + SYNC_N_BITS - 1 downto 0);
    begin
        if reset = '1' then
            theta      <= 0;
            carr_async <= 0;
            carr_sync  <= QUARTER;
            carr_phase <= 0;
            sync_n_d   <= 0;
        elsif rising_edge(clk) then
            theta_next := wrap_add(theta, fund_inc);
            theta      <= theta_next;
            carr_async <= wrap_add(carr_async, carr_inc);

            sync_n_d <= sync_n_i;
            if sync_n_i /= sync_n_d then
                prod      := to_unsigned(theta_next, PHASE_BITS) * to_unsigned(sync_n_i, SYNC_N_BITS);
                carr_sync <= wrap_add(to_integer(prod(PHASE_BITS - 1 downto 0)), QUARTER);
            else
                carr_sync <= wrap_add(carr_sync, sync_inc_c);
            end if;

            if sync_n_i = 0 then
                carr_phase <= carr_async;
            else
                carr_phase <= carr_sync;
            end if;
        end if;
    end process;

    -- =========================================================================
    -- Portadora triangular de 16 bits y detección de picos/valles
    -- =========================================================================
    process(clk, reset)
        variable msb : std_logic;
        variable fr  : tri_t;
    begin
        if reset = '1' then
            tri        <= 0;
            carr_msb_d <= '0';
            sample_req <= '0';
        elsif rising_edge(clk) then
            msb := msb_of(carr_phase);
            fr  := (carr_phase / 2 ** (PHASE_BITS - 17)) mod 2 ** 16;
            if msb = '0' then
                tri <= fr;              -- subida
            else
                tri <= 65535 - fr;      -- bajada
            end if;
            carr_msb_d <= msb;
            -- Pico (MSB 0->1) o valle (MSB 1->0): instante de muestreo regular
            if carr_msb_d /= msb then
                sample_req <= '1';
            else
                sample_req <= '0';
            end if;
        end if;
    end process;

    pwm_freq_out <= carr_msb_d;

    -- =========================================================================
    -- Secuenciador de modulación (se activa sólo en cada muestreo)
    --   paso 0: dirección U, captura θ de V y W   paso 1: dirección V
    --   paso 2: dirección W, d_u                   paso 3: d_v
    --   paso 4: d_w -> inyección SVPWM -> umbrales activos
    -- La ROM entrega su dato 1 ciclo después de la dirección.
    -- =========================================================================
    process(clk)
    begin
        if rising_edge(clk) then
            rom_data <= SINE_ROM(rom_addr);
        end if;
    end process;

    process(clk, reset)
        variable d_w : duty_t;
        variable d   : duty_t;
        variable off : integer;
    begin
        if reset = '1' then
            busy     <= '0';
            step     <= 0;
            rom_addr <= 0;
            th_v     <= 0;
            th_w     <= 0;
            d_u      <= 0;
            d_v      <= 0;
            thr_u    <= 32768;
            thr_v    <= 32768;
            thr_w    <= 32768;
        elsif rising_edge(clk) then
            -- d = seno(±2047) * amplitud(0..4728) / 256  ->  ±37806 máx.
            d := (to_integer(rom_data) * ampl) / 256;

            if busy = '0' then
                if sample_req = '1' then
                    busy     <= '1';
                    step     <= 1;
                    rom_addr <= rom_index(theta);
                    th_v     <= wrap_add(theta, PHASE_MOD - PHASE_120);   -- θ - 120°
                    th_w     <= wrap_add(theta, PHASE_120);               -- θ + 120°
                end if;
            else
                case step is
                    when 1 =>
                        rom_addr <= rom_index(th_v);
                        step     <= 2;
                    when 2 =>
                        rom_addr <= rom_index(th_w);
                        d_u      <= d;
                        step     <= 3;
                    when 3 =>
                        d_v      <= d;
                        step     <= 4;
                    when others =>
                        d_w := d;
                        if G_SVPWM then
                            -- Inyección de secuencia cero min-max (equivalente a SVPWM)
                            off := (max3(d_u, d_v, d_w) + min3(d_u, d_v, d_w)) / 2;
                        else
                            off := 0;
                        end if;
                        thr_u <= to_thr(d_u - off);
                        thr_v <= to_thr(d_v - off);
                        thr_w <= to_thr(d_w - off);
                        busy  <= '0';
                        step  <= 0;
                end case;
            end if;
        end if;
    end process;

    -- =========================================================================
    -- Comparador
    -- =========================================================================
    process(clk, reset)
    begin
        if reset = '1' then
            want_u <= '0';
            want_v <= '0';
            want_w <= '0';
        elsif rising_edge(clk) then
            if tri < thr_u then want_u <= '1'; else want_u <= '0'; end if;
            if tri < thr_v then want_v <= '1'; else want_v <= '0'; end if;
            if tri < thr_w then want_w <= '1'; else want_w <= '0'; end if;
        end if;
    end process;

    -- =========================================================================
    -- Tiempo muerto / pulso mínimo por rama
    -- =========================================================================
    dt_u : entity work.vvvf_deadtime
        generic map (DEADTIME_CLKS => G_DEADTIME_CLKS, MIN_ON_CLKS => G_MIN_PULSE_CLKS)
        port map (clk => clk, reset => reset, enable => enable,
                  want_h => want_u, gate_h => pwm_u_high, gate_l => pwm_u_low);

    dt_v : entity work.vvvf_deadtime
        generic map (DEADTIME_CLKS => G_DEADTIME_CLKS, MIN_ON_CLKS => G_MIN_PULSE_CLKS)
        port map (clk => clk, reset => reset, enable => enable,
                  want_h => want_v, gate_h => pwm_v_high, gate_l => pwm_v_low);

    dt_w : entity work.vvvf_deadtime
        generic map (DEADTIME_CLKS => G_DEADTIME_CLKS, MIN_ON_CLKS => G_MIN_PULSE_CLKS)
        port map (clk => clk, reset => reset, enable => enable,
                  want_h => want_w, gate_h => pwm_w_high, gate_l => pwm_w_low);

    phase_sync      <= not msb_of(theta);
    phase_index_out <= std_logic_vector(to_unsigned(theta / 2 ** (PHASE_BITS - 8), 8));

end architecture rtl;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.vvvf_inverter_pkg.all;

entity vvvf_inverter is
    port (
        clk              : in std_logic;
        reset            : in std_logic;
        voltage_ref      : in std_logic_vector(11 downto 0);
        freq_ref         : in std_logic_vector(9 downto 0);
        pwm_u_high       : out std_logic;
        pwm_u_low        : out std_logic;
        pwm_v_high       : out std_logic;
        pwm_v_low        : out std_logic;
        pwm_w_high       : out std_logic;
        pwm_w_low        : out std_logic;
        phase_sync       : out std_logic;
        pwm_freq_out     : out std_logic;
        phase_index_out  : out std_logic_vector(7 downto 0)
    );
end entity vvvf_inverter;

architecture rtl of vvvf_inverter is

    -- === DDS ===
    signal freq_accumulator : unsigned(27 downto 0) := (others => '0');
    signal phase_index      : integer range 0 to 255 := 0;
    signal sine_u, sine_v, sine_w : unsigned(11 downto 0) := (others => '0');

    -- === PORTADORA ===
    signal current_carrier_period : integer range 0 to 33334 := 33333;
    signal carrier_counter        : integer range 0 to 33334 := 0;
    signal carrier_tri            : integer range 0 to 33334 := 0;
    signal carrier_ramp           : std_logic := '0';

    -- === PIPELINE ETAPA 1: sine × voltage_ref → 24 bits (registrado) ===
    signal modulated_u, modulated_v, modulated_w : unsigned(23 downto 0) := (others => '0');

    -- === PIPELINE ETAPA 2: (mod × period) >> 16 → threshold (registrado) ===
    -- También se registra carrier_tri para sincronizar con threshold
    signal thr_u_pipe, thr_v_pipe, thr_w_pipe : integer range 0 to 33334 := 0;
    signal carrier_tri_pipe                    : integer range 0 to 33334 := 0;

    -- === PWM + DEAD-TIME ===
    signal dt_u_h, dt_u_l : integer range 0 to DEADTIME_CLKS := 0;
    signal dt_v_h, dt_v_l : integer range 0 to DEADTIME_CLKS := 0;
    signal dt_w_h, dt_w_l : integer range 0 to DEADTIME_CLKS := 0;
    signal pwm_u_h_int, pwm_u_l_int : std_logic := '0';
    signal pwm_v_h_int, pwm_v_l_int : std_logic := '0';
    signal pwm_w_h_int, pwm_w_l_int : std_logic := '0';

begin

    -- ==================== DDS: ACUMULADOR DE FASE ====================
    -- Camino crítico: solo suma de 28 bits → rápido
    process(clk, reset)
        variable inc_temp : unsigned(19 downto 0);
    begin
        if reset = '1' then
            freq_accumulator <= (others => '0');
        elsif rising_edge(clk) then
            inc_temp := unsigned(freq_ref) * to_unsigned(537, 10);
            freq_accumulator <= freq_accumulator + resize(inc_temp(19 downto 10), 28);
        end if;
    end process;

    -- LUT lookup combinatoria (lectura de ROM, ~1-2 ns)
    phase_index <= to_integer(freq_accumulator(27 downto 20));
    sine_u <= to_unsigned(sine_lut(phase_index), 12);
    sine_v <= to_unsigned(sine_lut((phase_index + 85)  mod 256), 12);
    sine_w <= to_unsigned(sine_lut((phase_index + 170) mod 256), 12);

    -- ==================== PORTADORA TRIANGULAR ====================
    -- Sin división: carrier_tri sube/baja directamente
    process(clk, reset)
        variable f_ref_int : integer;
    begin
        if reset = '1' then
            current_carrier_period <= 33333;
            carrier_counter <= 0;
            carrier_ramp    <= '0';
            carrier_tri     <= 0;
        elsif rising_edge(clk) then
            f_ref_int := to_integer(unsigned(freq_ref));
            current_carrier_period <= 33333 - (f_ref_int * 21);

            if carrier_counter >= current_carrier_period then
                carrier_counter <= 0;
                carrier_ramp    <= not carrier_ramp;
            else
                carrier_counter <= carrier_counter + 1;
            end if;

            if carrier_ramp = '0' then
                carrier_tri <= carrier_counter;
            else
                carrier_tri <= current_carrier_period - carrier_counter;
            end if;
        end if;
    end process;

    pwm_freq_out <= carrier_ramp;

    -- ==================== PIPELINE ETAPA 1 ====================
    -- Registro de: sine (12 bits) × voltage_ref (12 bits) = 24 bits
    -- Camino: LUT salida (comb) → multiplicador 12×12 → registro
    -- Latencia añadida: 1 ciclo (20 ns) — despreciable frente al período de portadora
    process(clk, reset)
    begin
        if reset = '1' then
            modulated_u <= (others => '0');
            modulated_v <= (others => '0');
            modulated_w <= (others => '0');
        elsif rising_edge(clk) then
            modulated_u <= sine_u * unsigned(voltage_ref);
            modulated_v <= sine_v * unsigned(voltage_ref);
            modulated_w <= sine_w * unsigned(voltage_ref);
        end if;
    end process;

    -- ==================== PIPELINE ETAPA 2 ====================
    -- Registro de: (mod[23:8] × period) >> 16 = threshold en espacio de carrier_tri
    -- Camino: registro → bit-slice → multiplicador 16×16 → bit-slice → registro
    -- Solo una multiplicación por ciclo → Slack alto garantizado
    process(clk, reset)
        variable mod_u_n, mod_v_n, mod_w_n : unsigned(15 downto 0);
        variable prod_u, prod_v, prod_w     : unsigned(31 downto 0);
    begin
        if reset = '1' then
            thr_u_pipe      <= 0;
            thr_v_pipe      <= 0;
            thr_w_pipe      <= 0;
            carrier_tri_pipe <= 0;
        elsif rising_edge(clk) then
            -- Bit-slice para normalizar a 16 bits
            mod_u_n := modulated_u(23 downto 8);
            mod_v_n := modulated_v(23 downto 8);
            mod_w_n := modulated_w(23 downto 8);

            -- Multiplicación 16×16 → 32 bits, tomar 16 bits superiores (>> 16)
            -- Máximo: 65535 × 33333 = 2 184 892 455 < 2^32 (sin overflow)
            prod_u := mod_u_n * to_unsigned(current_carrier_period, 16);
            prod_v := mod_v_n * to_unsigned(current_carrier_period, 16);
            prod_w := mod_w_n * to_unsigned(current_carrier_period, 16);

            thr_u_pipe <= to_integer(prod_u(31 downto 16));
            thr_v_pipe <= to_integer(prod_v(31 downto 16));
            thr_w_pipe <= to_integer(prod_w(31 downto 16));

            -- Sincronizar carrier_tri con el threshold (misma latencia de pipeline)
            carrier_tri_pipe <= carrier_tri;
        end if;
    end process;

    -- ==================== ETAPA 3: COMPARADOR + DEAD-TIME ====================
    -- Camino: solo comparación de enteros → muy rápido (~2 ns)
    -- Ambas entradas son registros de la etapa 2 → sin lógica combinatoria profunda
    -- Dead-time: se aplica SOLO en transiciones (HIGH→LOW o LOW→HIGH), no en cada ciclo.
    -- Variables para calcular el estado deseado y actuar en el mismo ciclo de reloj.
    process(clk, reset)
        variable want_u_h, want_v_h, want_w_h : std_logic;
    begin
        if reset = '1' then
            pwm_u_h_int <= '0'; pwm_u_l_int <= '0';
            pwm_v_h_int <= '0'; pwm_v_l_int <= '0';
            pwm_w_h_int <= '0'; pwm_w_l_int <= '0';
            dt_u_h <= 0; dt_u_l <= 0;
            dt_v_h <= 0; dt_v_l <= 0;
            dt_w_h <= 0; dt_w_l <= 0;
        elsif rising_edge(clk) then

            -- Calcular estado deseado (variable: efecto inmediato en este ciclo)
            if carrier_tri_pipe < thr_u_pipe then want_u_h := '1'; else want_u_h := '0'; end if;
            if carrier_tri_pipe < thr_v_pipe then want_v_h := '1'; else want_v_h := '0'; end if;
            if carrier_tri_pipe < thr_w_pipe then want_w_h := '1'; else want_w_h := '0'; end if;

            -- ===== FASE U =====
            if dt_u_h > 0 then
                -- Tiempo muerto tras apagar HIGH (esperando antes de encender LOW)
                dt_u_h <= dt_u_h - 1;
                pwm_u_h_int <= '0';
                pwm_u_l_int <= '0';
            elsif dt_u_l > 0 then
                -- Tiempo muerto tras apagar LOW (esperando antes de encender HIGH)
                dt_u_l <= dt_u_l - 1;
                pwm_u_h_int <= '0';
                pwm_u_l_int <= '0';
            else
                if want_u_h = '1' then
                    if pwm_u_l_int = '1' then
                        -- Transición LOW→HIGH: apagar LOW, iniciar tiempo muerto
                        pwm_u_l_int <= '0';
                        pwm_u_h_int <= '0';
                        dt_u_l <= DEADTIME_CLKS;
                    else
                        -- Mantener HIGH (o encender tras tiempo muerto)
                        pwm_u_h_int <= '1';
                        pwm_u_l_int <= '0';
                    end if;
                else
                    if pwm_u_h_int = '1' then
                        -- Transición HIGH→LOW: apagar HIGH, iniciar tiempo muerto
                        pwm_u_h_int <= '0';
                        pwm_u_l_int <= '0';
                        dt_u_h <= DEADTIME_CLKS;
                    else
                        -- Mantener LOW (o encender tras tiempo muerto)
                        pwm_u_h_int <= '0';
                        pwm_u_l_int <= '1';
                    end if;
                end if;
            end if;

            -- ===== FASE V =====
            if dt_v_h > 0 then
                dt_v_h <= dt_v_h - 1;
                pwm_v_h_int <= '0';
                pwm_v_l_int <= '0';
            elsif dt_v_l > 0 then
                dt_v_l <= dt_v_l - 1;
                pwm_v_h_int <= '0';
                pwm_v_l_int <= '0';
            else
                if want_v_h = '1' then
                    if pwm_v_l_int = '1' then
                        pwm_v_l_int <= '0';
                        pwm_v_h_int <= '0';
                        dt_v_l <= DEADTIME_CLKS;
                    else
                        pwm_v_h_int <= '1';
                        pwm_v_l_int <= '0';
                    end if;
                else
                    if pwm_v_h_int = '1' then
                        pwm_v_h_int <= '0';
                        pwm_v_l_int <= '0';
                        dt_v_h <= DEADTIME_CLKS;
                    else
                        pwm_v_h_int <= '0';
                        pwm_v_l_int <= '1';
                    end if;
                end if;
            end if;

            -- ===== FASE W =====
            if dt_w_h > 0 then
                dt_w_h <= dt_w_h - 1;
                pwm_w_h_int <= '0';
                pwm_w_l_int <= '0';
            elsif dt_w_l > 0 then
                dt_w_l <= dt_w_l - 1;
                pwm_w_h_int <= '0';
                pwm_w_l_int <= '0';
            else
                if want_w_h = '1' then
                    if pwm_w_l_int = '1' then
                        pwm_w_l_int <= '0';
                        pwm_w_h_int <= '0';
                        dt_w_l <= DEADTIME_CLKS;
                    else
                        pwm_w_h_int <= '1';
                        pwm_w_l_int <= '0';
                    end if;
                else
                    if pwm_w_h_int = '1' then
                        pwm_w_h_int <= '0';
                        pwm_w_l_int <= '0';
                        dt_w_h <= DEADTIME_CLKS;
                    else
                        pwm_w_h_int <= '0';
                        pwm_w_l_int <= '1';
                    end if;
                end if;
            end if;

        end if;
    end process;

    pwm_u_high <= pwm_u_h_int; pwm_u_low <= pwm_u_l_int;
    pwm_v_high <= pwm_v_h_int; pwm_v_low <= pwm_v_l_int;
    pwm_w_high <= pwm_w_h_int; pwm_w_low <= pwm_w_l_int;
    phase_sync <= freq_accumulator(27);
    phase_index_out <= std_logic_vector(to_unsigned(phase_index, 8));

end architecture rtl;

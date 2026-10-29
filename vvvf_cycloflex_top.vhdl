-- =============================================================================
-- vvvf_cycloflex_top
-- Top-level para la placa CycloFlex (Cyclone 10 LP 10CL016YE144C8G, 50 MHz).
--
-- Control:
--   btn_1 (SW1)  : ACELERAR   (+1 Hz por pulsación; auto-repetición al mantener)
--   btn_2 (SW2)  : DESACELERAR (-1 Hz por pulsación; auto-repetición al mantener)
--   btn_1+btn_2  : PARO DE EMERGENCIA (IGBTs apagados, frecuencia a 0 al instante)
--   USB (FT220X, puerto serie virtual en el PC):
--       AA nn        frecuencia = nn * 0.3 Hz        (compatible con la versión anterior)
--       AB hh ll     frecuencia = (hh:ll) * 0.1 Hz    (0..900)
--       AC pp        perfil de modulación 0..3 (ver vvvf_pattern.vhdl)
--       AD           parar (rampa a 0 Hz)
--     Mientras llegan comandos válidos (timeout 500 ms) los botones se ignoran.
--   Telemetría a 1 kHz hacia el PC: FF ff pp
--       ff = frecuencia * 73 / 256 (0..254), pp = fase U (0..254)
--
-- La frecuencia real sigue a la referencia con una rampa de aceleración
-- limitada (RAMP_HZ_PER_S) y el voltaje sigue una curva V/f con refuerzo de
-- arranque. Con frecuencia y referencia en 0 los IGBTs se apagan.
--
-- Indicadores:
--   led_green(0) inversor habilitado      led_green(1) semiciclo positivo fase U
--   led_green(2) TX USB activo            led_green(3) control por USB
--   led_green(7..4) barra de frecuencia   (22.5 / 45 / 67.5 / 90 Hz)
--   RGB: rojo = paro/reset, verde = byte USB recibido, azul = TX USB
--   Displays: D2 = decenas de Hz, D1 = unidades de Hz,
--             D3 = estado (P acelera, b frena, C crucero, - parado, E emergencia)
--             punto decimal de D3 = control USB activo
-- =============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.vvvf_inverter_pkg.all;

entity vvvf_cycloflex_top is
    generic (
        G_CLK_FREQ        : integer  := CLK_FREQ;
        G_SCLK_FREQ       : integer  := 1_000_000;
        G_DEBOUNCE_TICKS  : positive := 500_000;       -- 10 ms
        G_REPEAT_DELAY    : positive := 25_000_000;    -- 500 ms
        G_REPEAT_PERIOD   : natural  := 5_000_000;     -- 100 ms
        G_RAMP_HZ_PER_S   : positive := 5;             -- aceleración: 5 Hz/s
        G_TELEM_TICKS     : positive := 50_000;        -- 1 kHz
        G_USB_TIMEOUT     : positive := 25_000_000;    -- 500 ms
        G_FRAME_TIMEOUT   : positive := 2_500_000;     -- 50 ms máx. entre bytes de un comando
        G_LED_PULSE_TICKS : positive := 250_000;       -- 5 ms
        G_POR_TICKS       : positive := 65_536;        -- ~1.3 ms de reset al encender
        G_DEFAULT_PROFILE : natural range 0 to 3 := 0;
        G_SVPWM           : boolean  := true;
        G_VF_OFFSET       : natural  := 400;           -- voltaje mínimo de arranque (boost)
        G_VF_SLOPE        : natural  := 4;             -- voltaje por 0.1 Hz
        G_SEG_ACTIVE_LOW  : boolean  := true;          -- displays de ánodo común (sumidero)
        G_RGB_ACTIVE_LOW  : boolean  := true
    );
    port (
        clk_50      : in    std_logic;
        btn_1       : in    std_logic;  -- ACELERADOR (activo en bajo)
        btn_2       : in    std_logic;  -- DESACELERADOR (activo en bajo)

        led_green   : out   std_logic_vector(7 downto 0);
        led_rgb_r   : out   std_logic;
        led_rgb_g   : out   std_logic;
        led_rgb_b   : out   std_logic;

        -- 3 displays de 7 segmentos: [6:0] = D1, [13:7] = D2, [20:14] = D3 (orden a..g)
        seg_display : out   std_logic_vector(20 downto 0);
        seg_dp      : out   std_logic_vector(2 downto 0);

        pwm_u_high  : out   std_logic;
        pwm_u_low   : out   std_logic;
        pwm_v_high  : out   std_logic;
        pwm_v_low   : out   std_logic;
        pwm_w_high  : out   std_logic;
        pwm_w_low   : out   std_logic;

        -- Puerto USB-C vía FT220X (FT1248 1-bit)
        ft_ss_n     : out   std_logic;   -- PIN_121 SPI_SS
        ft_sclk     : out   std_logic;   -- PIN_125 SPI_SCLK
        ft_miso     : in    std_logic;   -- PIN_115 SPI_MISO
        ft_miosio   : inout std_logic    -- PIN_120 SPI_MIOSIO
    );
end entity vvvf_cycloflex_top;

architecture rtl of vvvf_cycloflex_top is

    constant RAMP_TICKS : positive := G_CLK_FREQ / (G_RAMP_HZ_PER_S * 10);   -- ciclos por 0.1 Hz
    constant F_MAX      : integer  := MAX_FREQ_REF;

    -- ------------------------------------------------------------- reset
    signal por_cnt      : integer range 0 to G_POR_TICKS := 0;
    signal reset        : std_logic := '1';

    -- ----------------------------------------------------------- botones
    signal b1_pressed, b1_step : std_logic;
    signal b2_pressed, b2_step : std_logic;
    signal estop        : std_logic := '0';

    -- ------------------------------------------------------- consignas V/f
    signal freq_target  : unsigned(FREQ_REF_BITS - 1 downto 0) := (others => '0');
    signal freq_actual  : unsigned(FREQ_REF_BITS - 1 downto 0) := (others => '0');
    signal voltage_ref  : unsigned(11 downto 0) := (others => '0');
    signal ramp_cnt     : integer range 0 to RAMP_TICKS - 1 := 0;
    signal inv_enable   : std_logic := '0';
    signal profile      : unsigned(1 downto 0) := to_unsigned(G_DEFAULT_PROFILE, 2);

    type drive_t is (D_STOP, D_ACCEL, D_BRAKE, D_CRUISE);
    signal drive_state  : drive_t := D_STOP;

    -- ---------------------------------------------------------- inversor
    signal sync_n       : std_logic_vector(SYNC_N_BITS - 1 downto 0);
    signal carrier_hz   : std_logic_vector(CARRIER_HZ_BITS - 1 downto 0);
    signal phase_sync   : std_logic;
    signal phase_index  : std_logic_vector(7 downto 0);

    -- --------------------------------------------------------------- USB
    signal usb_tx_data  : std_logic_vector(7 downto 0) := (others => '0');
    signal usb_tx_start : std_logic := '0';
    signal usb_tx_ready : std_logic;
    signal usb_rx_data  : std_logic_vector(7 downto 0);
    signal usb_rx_valid : std_logic;

    type rx_state_t is (R_CMD, R_FREQ8, R_FREQ_HI, R_FREQ_LO, R_PROFILE);
    signal rx_state     : rx_state_t := R_CMD;
    signal rx_hi        : std_logic_vector(7 downto 0) := (others => '0');
    signal usb_timeout  : integer range 0 to G_USB_TIMEOUT := 0;
    signal rx_gap       : integer range 0 to G_FRAME_TIMEOUT := 0;
    signal usb_active   : std_logic := '0';

    signal telem_count  : integer range 0 to G_TELEM_TICKS - 1 := 0;
    type telem_state_t is (T_IDLE, T_SEND_SYNC, T_WAIT_SYNC, T_SEND_FREQ, T_WAIT_FREQ,
                           T_SEND_PHASE, T_WAIT_PHASE);
    signal telem_state  : telem_state_t := T_IDLE;

    signal led_rx_count : integer range 0 to G_LED_PULSE_TICKS := 0;
    signal led_rx_pulse : std_logic := '0';

    -- ------------------------------------------------------------ displays
    signal hz_r         : unsigned(6 downto 0) := (others => '0');
    signal seg_r        : std_logic_vector(20 downto 0) := (others => '0');
    signal dp_r         : std_logic_vector(2 downto 0)  := (others => '0');

    -- Segmentos "gfedcba" -> se entregan en orden a..g (bit 0 = a)
    function seg_digit(d : integer) return std_logic_vector is
    begin
        case d is
            when 0 => return "0111111";
            when 1 => return "0000110";
            when 2 => return "1011011";
            when 3 => return "1001111";
            when 4 => return "1100110";
            when 5 => return "1101101";
            when 6 => return "1111101";
            when 7 => return "0000111";
            when 8 => return "1111111";
            when 9 => return "1101111";
            when others => return "0000000";
        end case;
    end function;

    constant SEG_BLANK : std_logic_vector(6 downto 0) := "0000000";
    constant SEG_P     : std_logic_vector(6 downto 0) := "1110011";
    constant SEG_B     : std_logic_vector(6 downto 0) := "1111100";   -- 'b'
    constant SEG_C     : std_logic_vector(6 downto 0) := "0111001";
    constant SEG_DASH  : std_logic_vector(6 downto 0) := "1000000";
    constant SEG_E     : std_logic_vector(6 downto 0) := "1111001";

    function sat_freq(v : integer) return unsigned is
    begin
        if v > F_MAX then
            return to_unsigned(F_MAX, FREQ_REF_BITS);
        elsif v < 0 then
            return to_unsigned(0, FREQ_REF_BITS);
        else
            return to_unsigned(v, FREQ_REF_BITS);
        end if;
    end function;

    function pol(v : std_logic; active_low : boolean) return std_logic is
    begin
        if active_low then
            return not v;
        else
            return v;
        end if;
    end function;

begin

    -- =========================================================================
    -- Reset de encendido (las entradas de la FPGA se estabilizan antes de operar)
    -- =========================================================================
    process(clk_50)
    begin
        if rising_edge(clk_50) then
            if por_cnt = G_POR_TICKS then
                reset <= '0';
            else
                por_cnt <= por_cnt + 1;
                reset   <= '1';
            end if;
        end if;
    end process;

    -- =========================================================================
    -- Botones
    -- =========================================================================
    btn1_inst : entity work.cycloflex_button
        generic map (DEBOUNCE_TICKS => G_DEBOUNCE_TICKS, REPEAT_DELAY => G_REPEAT_DELAY,
                     REPEAT_PERIOD => G_REPEAT_PERIOD)
        port map (clk => clk_50, reset => reset, btn_n => btn_1,
                  pressed => b1_pressed, step => b1_step);

    btn2_inst : entity work.cycloflex_button
        generic map (DEBOUNCE_TICKS => G_DEBOUNCE_TICKS, REPEAT_DELAY => G_REPEAT_DELAY,
                     REPEAT_PERIOD => G_REPEAT_PERIOD)
        port map (clk => clk_50, reset => reset, btn_n => btn_2,
                  pressed => b2_pressed, step => b2_step);

    -- =========================================================================
    -- Inversor y planificador de modulación
    -- =========================================================================
    pattern_inst : entity work.vvvf_pattern
        port map (
            clk        => clk_50,
            reset      => reset,
            profile    => std_logic_vector(profile),
            freq_ref   => std_logic_vector(freq_actual),
            sync_n     => sync_n,
            carrier_hz => carrier_hz,
            mode_index => open
        );

    vvvf_inst : entity work.vvvf_inverter
        generic map (G_SVPWM => G_SVPWM)
        port map (
            clk             => clk_50,
            reset           => reset,
            enable          => inv_enable,
            voltage_ref     => std_logic_vector(voltage_ref),
            freq_ref        => std_logic_vector(freq_actual),
            sync_n          => sync_n,
            carrier_hz      => carrier_hz,
            pwm_u_high      => pwm_u_high,
            pwm_u_low       => pwm_u_low,
            pwm_v_high      => pwm_v_high,
            pwm_v_low       => pwm_v_low,
            pwm_w_high      => pwm_w_high,
            pwm_w_low       => pwm_w_low,
            phase_sync      => phase_sync,
            pwm_freq_out    => open,
            phase_index_out => phase_index
        );

    -- =========================================================================
    -- Transceptor USB FT1248
    -- =========================================================================
    usb_trx_inst : entity work.cycloflex_ft1248_trx
        generic map (CLK_FREQ => G_CLK_FREQ, SCLK_FREQ => G_SCLK_FREQ)
        port map (
            clk       => clk_50,
            reset     => reset,
            tx_data   => usb_tx_data,
            tx_start  => usb_tx_start,
            tx_ready  => usb_tx_ready,
            rx_data   => usb_rx_data,
            rx_valid  => usb_rx_valid,
            ft_ss_n   => ft_ss_n,
            ft_sclk   => ft_sclk,
            ft_miso   => ft_miso,
            ft_miosio => ft_miosio
        );

    -- =========================================================================
    -- Consigna de frecuencia: USB, botones, rampa y curva V/f
    -- =========================================================================
    process(clk_50)
        variable target : integer range -16 to 2 ** FREQ_REF_BITS + 16;
        variable cmd_ok : boolean;
        variable volt   : integer;
    begin
        if rising_edge(clk_50) then
            if reset = '1' then
                freq_target <= (others => '0');
                freq_actual <= (others => '0');
                voltage_ref <= (others => '0');
                ramp_cnt    <= 0;
                inv_enable  <= '0';
                estop       <= '0';
                rx_state    <= R_CMD;
                rx_gap      <= 0;
                usb_timeout <= 0;
                usb_active  <= '0';
                profile     <= to_unsigned(G_DEFAULT_PROFILE, 2);
                drive_state <= D_STOP;
            else
                target := to_integer(freq_target);
                cmd_ok := false;

                -- ------------------------------------ re-sincronización de tramas
                -- Un comando a medias se descarta si el siguiente byte no llega a tiempo
                if usb_rx_valid = '1' or rx_state = R_CMD then
                    rx_gap <= 0;
                elsif rx_gap = G_FRAME_TIMEOUT then
                    rx_state <= R_CMD;
                else
                    rx_gap <= rx_gap + 1;
                end if;

                -- ---------------------------------------------- comandos USB
                if usb_rx_valid = '1' then
                    case rx_state is
                        when R_CMD =>
                            case usb_rx_data is
                                when x"AA"  => rx_state <= R_FREQ8;
                                when x"AB"  => rx_state <= R_FREQ_HI;
                                when x"AC"  => rx_state <= R_PROFILE;
                                when x"AD"  => target := 0; cmd_ok := true;
                                when others => null;           -- basura: se ignora
                            end case;
                        when R_FREQ8 =>
                            target   := to_integer(unsigned(usb_rx_data)) * 3;
                            cmd_ok   := true;
                            rx_state <= R_CMD;
                        when R_FREQ_HI =>
                            rx_hi    <= usb_rx_data;
                            rx_state <= R_FREQ_LO;
                        when R_FREQ_LO =>
                            if unsigned(rx_hi) > 3 then
                                target := F_MAX;
                            else
                                target := to_integer(unsigned(rx_hi(1 downto 0)) & unsigned(usb_rx_data));
                            end if;
                            cmd_ok   := true;
                            rx_state <= R_CMD;
                        when R_PROFILE =>
                            if unsigned(usb_rx_data) <= 3 then
                                profile <= unsigned(usb_rx_data(1 downto 0));
                                cmd_ok  := true;
                            end if;
                            rx_state <= R_CMD;
                    end case;
                end if;

                -- --------------------------------- timeout del control por USB
                if cmd_ok then
                    usb_timeout <= G_USB_TIMEOUT;
                    usb_active  <= '1';
                elsif usb_timeout > 0 then
                    usb_timeout <= usb_timeout - 1;
                else
                    usb_active <= '0';
                end if;

                -- ------------------------------------------------- botones
                if usb_active = '0' and not cmd_ok then
                    if b1_step = '1' and b2_pressed = '0' then
                        target := target + 10;
                    elsif b2_step = '1' and b1_pressed = '0' then
                        target := target - 10;
                    end if;
                end if;

                -- ----------------------------------------- paro de emergencia
                if b1_pressed = '1' and b2_pressed = '1' then
                    estop <= '1';
                elsif b1_pressed = '0' and b2_pressed = '0' then
                    estop <= '0';
                end if;

                if estop = '1' then
                    freq_target <= (others => '0');
                    freq_actual <= (others => '0');
                    ramp_cnt    <= 0;
                    inv_enable  <= '0';
                    drive_state <= D_STOP;
                else
                    freq_target <= sat_freq(target);

                    -- -------------------------------------- rampa de aceleración
                    if ramp_cnt = RAMP_TICKS - 1 then
                        ramp_cnt <= 0;
                        if freq_actual < freq_target then
                            freq_actual <= freq_actual + 1;
                        elsif freq_actual > freq_target then
                            freq_actual <= freq_actual - 1;
                        end if;
                    else
                        ramp_cnt <= ramp_cnt + 1;
                    end if;

                    if freq_actual /= 0 or freq_target /= 0 then
                        inv_enable <= '1';
                    else
                        inv_enable <= '0';
                    end if;

                    if freq_actual < freq_target then
                        drive_state <= D_ACCEL;
                    elsif freq_actual > freq_target then
                        drive_state <= D_BRAKE;
                    elsif freq_actual = 0 then
                        drive_state <= D_STOP;
                    else
                        drive_state <= D_CRUISE;
                    end if;
                end if;

                -- ----------------------------------------------- curva V/f
                if freq_actual = 0 then
                    voltage_ref <= (others => '0');
                else
                    volt := to_integer(freq_actual) * G_VF_SLOPE + G_VF_OFFSET;
                    if volt > MAX_VOLTAGE then
                        volt := MAX_VOLTAGE;
                    end if;
                    voltage_ref <= to_unsigned(volt, 12);
                end if;
            end if;
        end if;
    end process;

    -- =========================================================================
    -- Telemetría USB: trama de 3 bytes [0xFF, frecuencia, fase] a 1 kHz
    -- =========================================================================
    process(clk_50)
        variable f : integer;
    begin
        if rising_edge(clk_50) then
            usb_tx_start <= '0';
            if reset = '1' then
                telem_count <= 0;
                telem_state <= T_IDLE;
            else
                if telem_count = G_TELEM_TICKS - 1 then
                    telem_count <= 0;
                    if telem_state = T_IDLE then
                        telem_state <= T_SEND_SYNC;
                    end if;
                else
                    telem_count <= telem_count + 1;
                end if;

                case telem_state is
                    when T_IDLE =>
                        null;
                    when T_SEND_SYNC =>
                        if usb_tx_ready = '1' then
                            usb_tx_data  <= x"FF";
                            usb_tx_start <= '1';
                            telem_state  <= T_WAIT_SYNC;
                        end if;
                    when T_WAIT_SYNC =>
                        if usb_tx_ready = '0' then
                            telem_state <= T_SEND_FREQ;
                        end if;
                    when T_SEND_FREQ =>
                        if usb_tx_ready = '1' then
                            f := (to_integer(freq_actual) * 73) / 256;
                            if f > 254 then
                                f := 254;
                            end if;
                            usb_tx_data  <= std_logic_vector(to_unsigned(f, 8));
                            usb_tx_start <= '1';
                            telem_state  <= T_WAIT_FREQ;
                        end if;
                    when T_WAIT_FREQ =>
                        if usb_tx_ready = '0' then
                            telem_state <= T_SEND_PHASE;
                        end if;
                    when T_SEND_PHASE =>
                        if usb_tx_ready = '1' then
                            if phase_index = x"FF" then
                                usb_tx_data <= x"FE";   -- 0xFF reservado para sincronía
                            else
                                usb_tx_data <= phase_index;
                            end if;
                            usb_tx_start <= '1';
                            telem_state  <= T_WAIT_PHASE;
                        end if;
                    when T_WAIT_PHASE =>
                        if usb_tx_ready = '0' then
                            telem_state <= T_IDLE;
                        end if;
                end case;
            end if;
        end if;
    end process;

    -- =========================================================================
    -- Extensor de pulso para el LED de recepción
    -- =========================================================================
    process(clk_50)
    begin
        if rising_edge(clk_50) then
            if reset = '1' then
                led_rx_count <= 0;
                led_rx_pulse <= '0';
            elsif usb_rx_valid = '1' then
                led_rx_count <= G_LED_PULSE_TICKS;
                led_rx_pulse <= '1';
            elsif led_rx_count > 0 then
                led_rx_count <= led_rx_count - 1;
                led_rx_pulse <= '1';
            else
                led_rx_pulse <= '0';
            end if;
        end if;
    end process;

    -- =========================================================================
    -- Displays de 7 segmentos (registrados)
    -- =========================================================================
    -- División entre 10 sin divisor: x/10 = (x * 205) >> 11, exacto para x <= 1028.
    -- Dos etapas registradas (el display no necesita latencia mínima).
    process(clk_50)
        variable p1       : unsigned(FREQ_REF_BITS + 8 - 1 downto 0);
        variable p2       : unsigned(7 + 8 - 1 downto 0);
        variable tens     : integer range 0 to 10;
        variable ones     : integer range 0 to 15;
        variable d1, d2, d3 : std_logic_vector(6 downto 0);
    begin
        if rising_edge(clk_50) then
            p1     := freq_actual * to_unsigned(205, 8);
            hz_r   <= p1(p1'high downto 11);                      -- Hz enteros (0..102)

            p2     := resize(hz_r, 7) * to_unsigned(205, 8);
            tens   := to_integer(p2(p2'high downto 11));
            ones   := to_integer(hz_r) - 10 * tens;

            d1 := seg_digit(ones);
            if tens = 0 then
                d2 := SEG_BLANK;           -- sin cero a la izquierda
            else
                d2 := seg_digit(tens);
            end if;

            if estop = '1' or reset = '1' then
                d3 := SEG_E;
            else
                case drive_state is
                    when D_ACCEL  => d3 := SEG_P;
                    when D_BRAKE  => d3 := SEG_B;
                    when D_CRUISE => d3 := SEG_C;
                    when D_STOP   => d3 := SEG_DASH;
                end case;
            end if;

            seg_r <= d3 & d2 & d1;
            dp_r  <= usb_active & "00";
        end if;
    end process;

    seg_out : for i in 0 to 20 generate
        seg_display(i) <= pol(seg_r(i), G_SEG_ACTIVE_LOW);
    end generate;
    dp_out : for i in 0 to 2 generate
        seg_dp(i) <= pol(dp_r(i), G_SEG_ACTIVE_LOW);
    end generate;

    -- =========================================================================
    -- LEDs
    -- =========================================================================
    led_green(0) <= inv_enable;
    led_green(1) <= phase_sync and inv_enable;
    led_green(2) <= not usb_tx_ready;
    led_green(3) <= usb_active;
    led_green(4) <= '1' when freq_actual > 0   else '0';
    led_green(5) <= '1' when freq_actual >= 225 else '0';
    led_green(6) <= '1' when freq_actual >= 450 else '0';
    led_green(7) <= '1' when freq_actual >= 675 else '0';

    led_rgb_r <= pol(reset or estop, G_RGB_ACTIVE_LOW);
    led_rgb_g <= pol(led_rx_pulse, G_RGB_ACTIVE_LOW);
    led_rgb_b <= pol(not usb_tx_ready, G_RGB_ACTIVE_LOW);

end architecture rtl;

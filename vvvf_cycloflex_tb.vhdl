-- =============================================================================
-- vvvf_cycloflex_tb
-- Testbench auto-verificable del sistema completo (top-level CycloFlex) con el
-- modelo del FT220X. Usa constantes de tiempo reducidas (genéricos) para que la
-- simulación dure segundos en lugar de minutos.
--
--   1. Arranque: inversor apagado, display "  -"
--   2. USB  AA 64      -> 30.0 Hz (telemetría, display "30", control USB)
--   3. USB  AB 02 BC   -> 70.0 Hz
--   4. USB  AC 01      -> perfil GTO: a 70 Hz debe usar 3 pulsos síncronos
--   5. USB  AD         -> rampa a 0 Hz y apagado de IGBTs
--   6. Timeout USB -> botones: 3 pulsaciones = 3 Hz, auto-repetición, bajar
--   7. Paro de emergencia con ambos botones
-- Siempre: ninguna rama con ambos IGBTs encendidos.
-- =============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity vvvf_cycloflex_tb is
end entity vvvf_cycloflex_tb;

architecture sim of vvvf_cycloflex_tb is

    constant CLK_PERIOD : time := 20 ns;

    signal clk_50       : std_logic := '0';
    signal btn_1        : std_logic := '1';
    signal btn_2        : std_logic := '1';
    signal led_green    : std_logic_vector(7 downto 0);
    signal led_rgb_r, led_rgb_g, led_rgb_b : std_logic;
    signal seg_display  : std_logic_vector(20 downto 0);
    signal seg_dp       : std_logic_vector(2 downto 0);
    signal pwm_u_high, pwm_u_low : std_logic;
    signal pwm_v_high, pwm_v_low : std_logic;
    signal pwm_w_high, pwm_w_low : std_logic;
    signal ft_ss_n, ft_sclk, ft_miso : std_logic;
    signal ft_miosio    : std_logic;

    signal host_byte    : std_logic_vector(7 downto 0) := (others => '0');
    signal host_push    : std_logic := '0';
    signal dev_byte     : std_logic_vector(7 downto 0);
    signal dev_strobe   : std_logic;
    signal rx_level     : natural;

    signal done         : boolean := false;

    -- Telemetría decodificada
    signal telem_freq   : integer := -1;
    signal telem_frames : natural := 0;

    -- Decodificación de un display (activo en bajo) a carácter
    function seg_char(s : std_logic_vector(6 downto 0)) return character is
        variable v : std_logic_vector(6 downto 0);
    begin
        v := not s;             -- activo en bajo -> activo en alto, bit 0 = a
        case v is
            when "0111111" => return '0';
            when "0000110" => return '1';
            when "1011011" => return '2';
            when "1001111" => return '3';
            when "1100110" => return '4';
            when "1101101" => return '5';
            when "1111101" => return '6';
            when "0000111" => return '7';
            when "1111111" => return '8';
            when "1101111" => return '9';
            when "0000000" => return ' ';
            when "1110011" => return 'P';
            when "1111100" => return 'b';
            when "0111001" => return 'C';
            when "1000000" => return '-';
            when "1111001" => return 'E';
            when others    => return '?';
        end case;
    end function;

    -- Texto del display en orden D2 D1 D3 (decenas, unidades, estado)
    function display_text(s : std_logic_vector(20 downto 0)) return string is
    begin
        return seg_char(s(13 downto 7)) & seg_char(s(6 downto 0)) & seg_char(s(20 downto 14));
    end function;

    function telem_of(f_ref : natural) return integer is
    begin
        return f_ref * 73 / 256;
    end function;

begin

    clk_50 <= not clk_50 after CLK_PERIOD / 2 when not done;

    dut : entity work.vvvf_cycloflex_top
        generic map (
            G_DEBOUNCE_TICKS  => 50,
            G_REPEAT_DELAY    => 50_000,      -- 1 ms
            G_REPEAT_PERIOD   => 10_000,      -- 200 us
            G_RAMP_HZ_PER_S   => 10_000,      -- 0.1 Hz cada 500 ciclos
            G_TELEM_TICKS     => 5_000,       -- 100 us
            G_USB_TIMEOUT     => 400_000,     -- 8 ms
            G_FRAME_TIMEOUT   => 20_000,      -- 400 us
            G_LED_PULSE_TICKS => 1_000,
            G_POR_TICKS       => 100
        )
        port map (
            clk_50 => clk_50, btn_1 => btn_1, btn_2 => btn_2,
            led_green => led_green,
            led_rgb_r => led_rgb_r, led_rgb_g => led_rgb_g, led_rgb_b => led_rgb_b,
            seg_display => seg_display, seg_dp => seg_dp,
            pwm_u_high => pwm_u_high, pwm_u_low => pwm_u_low,
            pwm_v_high => pwm_v_high, pwm_v_low => pwm_v_low,
            pwm_w_high => pwm_w_high, pwm_w_low => pwm_w_low,
            ft_ss_n => ft_ss_n, ft_sclk => ft_sclk, ft_miso => ft_miso, ft_miosio => ft_miosio
        );

    ft : entity work.ft220x_model
        port map (
            ft_ss_n => ft_ss_n, ft_sclk => ft_sclk, ft_miso => ft_miso, ft_miosio => ft_miosio,
            host_byte => host_byte, host_push => host_push,
            dev_byte => dev_byte, dev_strobe => dev_strobe,
            tx_full => '0', nak_writes => '0', rx_level => rx_level
        );

    -- Seguridad: nunca ambos IGBTs de una rama
    process(clk_50)
    begin
        if rising_edge(clk_50) then
            assert not ((pwm_u_high and pwm_u_low) = '1' or (pwm_v_high and pwm_v_low) = '1' or
                        (pwm_w_high and pwm_w_low) = '1')
                report "SHOOT-THROUGH en el top-level" severity failure;
        end if;
    end process;

    -- Decodificador de tramas de telemetría [FF, freq, fase]
    process(dev_strobe)
        variable pos : integer := -1;
    begin
        if rising_edge(dev_strobe) then
            if dev_byte = x"FF" then
                assert pos = -1 or pos = 2
                    report "Trama de telemetría incompleta" severity failure;
                pos := 0;
            elsif pos = 0 then
                telem_freq <= to_integer(unsigned(dev_byte));
                pos := 1;
            elsif pos = 1 then
                telem_frames <= telem_frames + 1;
                pos := 2;
            else
                report "Byte de telemetría fuera de trama" severity failure;
            end if;
        end if;
    end process;

    stim : process

        procedure host_send(b : std_logic_vector(7 downto 0)) is
        begin
            host_byte <= b;
            host_push <= '1';
            wait for 10 ns;
            host_push <= '0';
            wait for 10 ns;
        end procedure;

        procedure wait_telem(expected : integer; timeout : time) is
        begin
            if telem_freq /= expected then
                wait until telem_freq = expected for timeout;
            end if;
            assert telem_freq = expected
                report "Telemetría: frecuencia " & integer'image(telem_freq) &
                       ", esperada " & integer'image(expected) severity failure;
            -- Debe quedarse ahí (no sólo pasar por el valor durante la rampa)
            wait for 300 us;
            assert telem_freq = expected
                report "Telemetría no estable en " & integer'image(expected) &
                       " (ahora " & integer'image(telem_freq) & ")" severity failure;
        end procedure;

        procedure check_state(expected : character) is
            variable t : string(1 to 3);
        begin
            t := display_text(seg_display);
            assert t(3) = expected
                report "Estado en display: '" & t(3) & "', esperado '" & expected & "'"
                severity failure;
        end procedure;

        procedure check_display(expected : string) is
        begin
            assert display_text(seg_display) = expected
                report "Display: '" & display_text(seg_display) & "', esperado '" & expected & "'"
                severity failure;
            report "  display = '" & display_text(seg_display) & "'";
        end procedure;

        procedure check_switching(active : boolean) is
            variable edges : natural := 0;
            variable prev  : std_logic := pwm_u_high;
        begin
            for i in 1 to 100_000 loop      -- 2 ms
                wait until rising_edge(clk_50);
                if pwm_u_high /= prev then edges := edges + 1; end if;
                prev := pwm_u_high;
            end loop;
            if active then
                assert edges > 0 report "El inversor no conmuta" severity failure;
            else
                assert (pwm_u_high or pwm_u_low or pwm_v_high or pwm_v_low or
                        pwm_w_high or pwm_w_low) = '0'
                    report "Hay IGBTs encendidos con el inversor parado" severity failure;
            end if;
        end procedure;

        -- Pulsos de compuerta de la fase U en una ventana de tiempo
        procedure count_pulses(window : time; n : out natural) is
            variable t_end : time := now + window;
            variable cnt   : natural := 0;
        begin
            while now < t_end loop
                wait until rising_edge(pwm_u_high) for t_end - now;
                if pwm_u_high = '1' and pwm_u_high'last_event = 0 ns then
                    cnt := cnt + 1;
                end if;
            end loop;
            n := cnt;
        end procedure;

        variable pulses : natural;

        procedure press(signal b : out std_logic; hold : time) is
        begin
            b <= '0';
            wait for hold;
            b <= '1';
            wait for 20 us;
        end procedure;

    begin
        -- 1. Arranque -------------------------------------------------------
        report "Prueba 1: arranque";
        wait for 50 us;
        check_switching(false);
        check_display(" 0-");
        assert led_green(0) = '0' report "LED de inversor habilitado en reposo" severity failure;

        -- 2. USB AA 64 -> 30.0 Hz -------------------------------------------
        report "Prueba 2: USB AA 64 -> 30.0 Hz";
        host_send(x"AA");
        host_send(x"64");
        wait_telem(telem_of(300), 5 ms);
        assert led_green(3) = '1' report "Control USB no indicado" severity failure;
        assert seg_dp(2) = '0' report "Punto decimal de USB apagado" severity failure;
        check_switching(true);
        check_display("30C");

        -- 3. USB AB 02 BC -> 70.0 Hz ----------------------------------------
        report "Prueba 3: USB AB 02 BC -> 70.0 Hz";
        host_send(x"AB");
        host_send(x"02");
        host_send(x"BC");
        wait for 300 us;
        check_state('P');                 -- acelerando
        wait_telem(telem_of(700), 5 ms);
        check_display("70C");

        -- 4. Perfil GTO -> 3 pulsos a 70 Hz ---------------------------------
        report "Prueba 4: USB AC 01 -> perfil GTO";
        host_send(x"AC");
        host_send(x"01");
        -- 3 pulsos síncronos a 70 Hz: ~210 pulsos/s (async a ~3 kHz serían ~3000/s)
        wait for 300 us;
        count_pulses(10 ms, pulses);
        report "  perfil 1: " & integer'image(pulses) & " pulsos en 10 ms";
        assert pulses >= 1 and pulses <= 4
            report "Perfil 1 a 70 Hz deberia usar 3 pulsos/ciclo" severity failure;
        host_send(x"AC");
        host_send(x"00");
        wait for 300 us;
        count_pulses(10 ms, pulses);
        report "  perfil 0: " & integer'image(pulses) & " pulsos en 10 ms";
        assert pulses >= 20 and pulses <= 35
            report "Perfil 0 a 70 Hz deberia ser asincrono a ~3 kHz" severity failure;

        -- 5. USB AD -> parar ---------------------------------------------------
        report "Prueba 5: USB AD -> parar";
        host_send(x"AD");
        wait for 300 us;
        check_state('b');                 -- frenando
        wait_telem(0, 10 ms);
        check_switching(false);
        check_display(" 0-");

        -- 6. Botones -------------------------------------------------------------
        report "Prueba 6: botones";
        wait for 9 ms;                    -- expira el timeout USB
        assert led_green(3) = '0' report "El control USB no expiró" severity failure;
        for i in 1 to 3 loop
            press(btn_1, 100 us);
        end loop;
        wait_telem(telem_of(30), 2 ms);
        check_switching(true);
        check_display(" 3C");
        -- Auto-repetición: pulsación + 5 repeticiones (1.0, 1.2 ... 1.8 ms)
        press(btn_1, 1.9 ms);
        wait_telem(telem_of(90), 5 ms);
        press(btn_2, 100 us);
        wait_telem(telem_of(80), 2 ms);

        -- 7. Paro de emergencia --------------------------------------------------
        report "Prueba 7: paro de emergencia";
        btn_1 <= '0';
        btn_2 <= '0';
        wait for 50 us;
        assert (pwm_u_high or pwm_u_low or pwm_v_high or pwm_v_low or pwm_w_high or pwm_w_low) = '0'
            report "IGBTs encendidos durante el paro de emergencia" severity failure;
        assert led_rgb_r = '0' report "LED rojo apagado en paro de emergencia" severity failure;
        check_display(" 0E");
        btn_1 <= '1';
        btn_2 <= '1';
        wait for 50 us;
        wait_telem(0, 1 ms);
        check_switching(false);

        report "ALL TESTS PASSED (vvvf_cycloflex_tb)";
        done <= true;
        wait;
    end process;

end architecture sim;

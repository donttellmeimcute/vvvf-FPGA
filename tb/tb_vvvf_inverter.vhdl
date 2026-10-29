-- =============================================================================
-- tb_vvvf_inverter
-- Testbench auto-verificable del núcleo del inversor.
--
-- Comprueba continuamente:
--   * nunca hay IGBT alto y bajo encendidos a la vez (shoot-through)
--   * tiempo muerto >= DEADTIME entre apagar un IGBT y encender el complementario
-- Y por escenario:
--   * enable = '0' mantiene los 6 IGBTs apagados
--   * periodo de la fundamental (phase_sync) = 1 / f
--   * amplitud de la fundamental de cada rama (análisis de Fourier)
--   * desfase U-V y U-W de 120° / 240°
--   * frecuencia de portadora en modo asíncrono
--   * N pulsos de portadora por ciclo en modo síncrono
-- Termina con "ALL TESTS PASSED" o con un error (severity failure).
-- =============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
use work.vvvf_inverter_pkg.all;

entity tb_vvvf_inverter is
end entity tb_vvvf_inverter;

architecture sim of tb_vvvf_inverter is

    constant CLK_PERIOD : time := 20 ns;
    constant DT_CLKS    : integer := DEADTIME_CLKS;

    signal clk          : std_logic := '0';
    signal reset        : std_logic := '1';
    signal enable       : std_logic := '0';
    signal voltage_ref  : std_logic_vector(11 downto 0) := (others => '0');
    signal freq_ref     : std_logic_vector(FREQ_REF_BITS - 1 downto 0) := (others => '0');
    signal sync_n       : std_logic_vector(SYNC_N_BITS - 1 downto 0) := (others => '0');
    signal carrier_hz   : std_logic_vector(CARRIER_HZ_BITS - 1 downto 0) :=
                              std_logic_vector(to_unsigned(2000, CARRIER_HZ_BITS));
    signal uh, ul, vh, vl, wh, wl : std_logic;
    signal phase_sync   : std_logic;
    signal pwm_freq_out : std_logic;
    signal phase_index  : std_logic_vector(7 downto 0);
    signal done         : boolean := false;

    type real3 is array (0 to 2) of real;

    function wrap180(x : real) return real is
        variable y : real := x;
    begin
        while y > 180.0 loop y := y - 360.0; end loop;
        while y <= -180.0 loop y := y + 360.0; end loop;
        return y;
    end function;

    function leg_v(h, l : std_logic) return real is
    begin
        if h = '1' then return 1.0;
        elsif l = '1' then return 0.0;
        else return 0.5;                    -- tiempo muerto (sin corriente de carga)
        end if;
    end function;

begin

    clk <= not clk after CLK_PERIOD / 2 when not done;

    dut : entity work.vvvf_inverter
        generic map (G_SVPWM => true)
        port map (
            clk => clk, reset => reset, enable => enable,
            voltage_ref => voltage_ref, freq_ref => freq_ref,
            sync_n => sync_n, carrier_hz => carrier_hz,
            pwm_u_high => uh, pwm_u_low => ul,
            pwm_v_high => vh, pwm_v_low => vl,
            pwm_w_high => wh, pwm_w_low => wl,
            phase_sync => phase_sync, pwm_freq_out => pwm_freq_out,
            phase_index_out => phase_index
        );

    -- -------------------------------------------------------------------------
    -- Monitor de seguridad (siempre activo)
    -- -------------------------------------------------------------------------
    safety : process(clk)
        type int3 is array (0 to 2) of integer;
        variable off_h, off_l : int3 := (others => -1_000_000);
        variable n            : integer := 0;
        variable ph, pl       : std_logic_vector(0 to 2) := "000";
        variable h, l         : std_logic_vector(0 to 2);
    begin
        if rising_edge(clk) then
            n := n + 1;
            h := uh & vh & wh;
            l := ul & vl & wl;
            for i in 0 to 2 loop
                assert not (h(i) = '1' and l(i) = '1')
                    report "SHOOT-THROUGH en la rama " & integer'image(i) severity failure;
                if ph(i) = '1' and h(i) = '0' then off_h(i) := n; end if;
                if pl(i) = '1' and l(i) = '0' then off_l(i) := n; end if;
                if pl(i) = '0' and l(i) = '1' then
                    assert n - off_h(i) >= DT_CLKS
                        report "Tiempo muerto violado (H->L) rama " & integer'image(i) &
                               ": " & integer'image(n - off_h(i)) & " ciclos" severity failure;
                end if;
                if ph(i) = '0' and h(i) = '1' then
                    assert n - off_l(i) >= DT_CLKS
                        report "Tiempo muerto violado (L->H) rama " & integer'image(i) &
                               ": " & integer'image(n - off_l(i)) & " ciclos" severity failure;
                end if;
            end loop;
            ph := h;
            pl := l;
        end if;
    end process;

    -- -------------------------------------------------------------------------
    -- Estímulos y mediciones
    -- -------------------------------------------------------------------------
    stim : process

        -- Mide un ciclo completo de la fundamental (entre flancos de phase_sync)
        procedure measure_cycle(f_hz          : in  real;
                                ampl          : out real3;
                                ang           : out real3;
                                period_s      : out real;
                                carrier_edges : out integer) is
            variable re, im : real3 := (others => 0.0);
            variable v      : real3;
            variable n      : integer := 0;
            variable w, t   : real;
            variable c, sn  : real;
            variable pc     : std_logic;
            variable pps    : std_logic;
        begin
            wait until rising_edge(phase_sync);
            wait until rising_edge(clk);
            w   := 2.0 * MATH_PI * f_hz;
            pc  := pwm_freq_out;
            pps := phase_sync;
            carrier_edges := 0;
            loop
                t    := real(n) * 20.0e-9;
                v(0) := leg_v(uh, ul);
                v(1) := leg_v(vh, vl);
                v(2) := leg_v(wh, wl);
                c  := cos(w * t);
                sn := sin(w * t);
                for i in 0 to 2 loop
                    re(i) := re(i) + v(i) * c;
                    im(i) := im(i) - v(i) * sn;
                end loop;
                if pc = '0' and pwm_freq_out = '1' then
                    carrier_edges := carrier_edges + 1;
                end if;
                pc := pwm_freq_out;
                n  := n + 1;
                wait until rising_edge(clk);
                exit when pps = '0' and phase_sync = '1';
                pps := phase_sync;
            end loop;
            period_s := real(n) * 20.0e-9;
            for i in 0 to 2 loop
                ampl(i) := 2.0 * sqrt(re(i) ** 2 + im(i) ** 2) / real(n);
                ang(i)  := arctan(im(i), re(i)) * 180.0 / MATH_PI;
            end loop;
        end procedure;

        procedure check_close(name : string; got, expected, tol : real) is
        begin
            assert abs (got - expected) <= tol
                report name & ": obtenido " & real'image(got) & ", esperado " &
                       real'image(expected) & " +/- " & real'image(tol) severity failure;
            report "  OK " & name & " = " & real'image(got);
        end procedure;

        procedure run_scenario(name    : string;
                               f_ref   : integer;     -- 0.1 Hz
                               v_ref   : integer;
                               n_sync  : integer;
                               c_hz    : integer) is
            variable a, ph : real3;
            variable per   : real;
            variable ce    : integer;
            variable f     : real := real(f_ref) / 10.0;
            variable m     : real := real(v_ref) / 4095.0 * real(SVPWM_GAIN_Q12) / 4096.0;
        begin
            report "Escenario: " & name;
            freq_ref    <= std_logic_vector(to_unsigned(f_ref, FREQ_REF_BITS));
            voltage_ref <= std_logic_vector(to_unsigned(v_ref, 12));
            sync_n      <= std_logic_vector(to_unsigned(n_sync, SYNC_N_BITS));
            carrier_hz  <= std_logic_vector(to_unsigned(c_hz, CARRIER_HZ_BITS));
            -- Asentamiento (varios periodos de portadora) y medición de un ciclo
            wait for 3 ms;
            measure_cycle(f, a, ph, per, ce);

            check_close("periodo fundamental [ms]", per * 1000.0, 1000.0 / f, 0.002 * 1000.0 / f + 0.0001);
            for i in 0 to 2 loop
                check_close("amplitud rama " & integer'image(i), a(i), m / 2.0, 0.03);
            end loop;
            check_close("desfase U-V [grados]", wrap180(ph(0) - ph(1)), 120.0, 2.0);
            check_close("desfase U-W [grados]", wrap180(ph(0) - ph(2)), -120.0, 2.0);
            if n_sync = 0 then
                check_close("pulsos de portadora por ciclo", real(ce), real(c_hz) / f, 1.01);
            else
                check_close("pulsos de portadora por ciclo (sincrono)", real(ce), real(n_sync), 0.0);
            end if;
        end procedure;

    begin
        -- ---------------------------------------------------------- reset
        wait for 10 * CLK_PERIOD;
        reset <= '0';
        freq_ref    <= std_logic_vector(to_unsigned(500, FREQ_REF_BITS));
        voltage_ref <= std_logic_vector(to_unsigned(2000, 12));

        -- ---------------------------------------- enable = '0' -> todo apagado
        report "Escenario: inversor deshabilitado";
        for i in 1 to 20_000 loop
            wait until rising_edge(clk);
            assert (uh or ul or vh or vl or wh or wl) = '0'
                report "Hay compuertas activas con enable = '0'" severity failure;
        end loop;
        enable <= '1';

        run_scenario("asincrono 50 Hz, portadora 2 kHz, m=0.56", 500, 2000, 0, 2000);
        run_scenario("asincrono 90 Hz, portadora 3.5 kHz, m=1.0 (SVPWM)", 900, 4095, 0, 3500);
        run_scenario("sincrono 9P a 60 Hz", 600, 2800, 9, 0);
        run_scenario("sincrono 3P a 70 Hz", 700, 3500, 3, 0);
        run_scenario("asincrono 1050 Hz a 35 Hz (relacion 30)", 350, 1800, 0, 1050);

        -- ------------------------------------- deshabilitar en plena marcha
        report "Escenario: apagado en marcha";
        wait until rising_edge(clk);
        enable <= '0';
        wait until rising_edge(clk);
        wait until rising_edge(clk);
        for i in 1 to 1000 loop
            wait until rising_edge(clk);
            assert (uh or ul or vh or vl or wh or wl) = '0'
                report "Las compuertas no se apagaron con enable = '0'" severity failure;
        end loop;

        report "ALL TESTS PASSED (tb_vvvf_inverter)";
        done <= true;
        wait;
    end process;

end architecture sim;

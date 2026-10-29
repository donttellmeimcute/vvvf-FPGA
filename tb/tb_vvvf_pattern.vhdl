-- =============================================================================
-- tb_vvvf_pattern
-- Verifica los perfiles de modulación: portadora lineal del perfil 0,
-- secuencia de modos síncronos del perfil 1 al acelerar y la histéresis al
-- desacelerar.
-- =============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.vvvf_inverter_pkg.all;

entity tb_vvvf_pattern is
end entity tb_vvvf_pattern;

architecture sim of tb_vvvf_pattern is

    signal clk        : std_logic := '0';
    signal reset      : std_logic := '1';
    signal profile    : std_logic_vector(1 downto 0) := "00";
    signal freq_ref   : std_logic_vector(FREQ_REF_BITS - 1 downto 0) := (others => '0');
    signal sync_n     : std_logic_vector(SYNC_N_BITS - 1 downto 0);
    signal carrier_hz : std_logic_vector(CARRIER_HZ_BITS - 1 downto 0);
    signal mode_index : std_logic_vector(2 downto 0);
    signal done       : boolean := false;

begin

    clk <= not clk after 10 ns when not done;

    dut : entity work.vvvf_pattern
        generic map (HYST => 10)
        port map (clk => clk, reset => reset, profile => profile, freq_ref => freq_ref,
                  sync_n => sync_n, carrier_hz => carrier_hz, mode_index => mode_index);

    process
        procedure set_f(f : natural) is
        begin
            freq_ref <= std_logic_vector(to_unsigned(f, FREQ_REF_BITS));
            for i in 1 to 10 loop
                wait until rising_edge(clk);
            end loop;
        end procedure;

        procedure expect(f : natural; n : natural; hz : integer) is
        begin
            set_f(f);
            assert to_integer(unsigned(sync_n)) = n
                report "f=" & integer'image(f) & ": N=" & integer'image(to_integer(unsigned(sync_n))) &
                       ", esperado " & integer'image(n) severity failure;
            if hz >= 0 then
                assert abs (to_integer(unsigned(carrier_hz)) - hz) <= 2
                    report "f=" & integer'image(f) & ": portadora " &
                           integer'image(to_integer(unsigned(carrier_hz))) & " Hz, esperado " &
                           integer'image(hz) severity failure;
            end if;
        end procedure;
    begin
        wait for 50 ns;
        reset <= '0';

        -- Perfil 0: rampa lineal 1500 -> 3500 Hz
        profile <= "00";
        expect(0,   0, 1500);
        expect(450, 0, 2500);
        expect(900, 0, 3500);
        expect(1000, 0, 3500);           -- saturado

        -- Perfil 1 acelerando: async 400 Hz, 27P, 15P, 9P, 5P, 3P
        profile <= "01";
        expect(0,   0, 400);
        expect(99,  0, 400);
        expect(100, 27, -1);
        expect(250, 15, -1);
        expect(350, 9, -1);
        expect(500, 5, -1);
        expect(800, 3, -1);

        -- Desacelerando: histéresis de 1 Hz en la frontera 55 Hz (5P/3P)
        expect(545, 3, -1);              -- dentro de la histéresis: sigue en 3P
        expect(539, 5, -1);              -- por debajo de 55 - 1 Hz: baja a 5P
        expect(95,  27, -1);             -- 9.5 Hz: aún 27P (histéresis)
        expect(89,  0, 400);             -- 8.9 Hz: asíncrono

        -- Perfil 3: fijo 2 kHz
        profile <= "11";
        expect(600, 0, 2000);

        report "ALL TESTS PASSED (tb_vvvf_pattern)";
        done <= true;
        wait;
    end process;

end architecture sim;

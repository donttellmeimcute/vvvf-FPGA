-- =============================================================================
-- tb_ft1248_trx
-- Testbench auto-verificable del maestro FT1248 contra el modelo del FT220X.
--   1. PC -> FPGA: 4 bytes llegan íntegros y en orden
--   2. FPGA -> PC: 6 bytes llegan íntegros y en orden
--   3. Tráfico simultáneo en ambos sentidos (alternancia, sin inanición)
--   4. Buffer lleno (TXE# = '1'): el byte queda pendiente y luego se entrega
--   5. NAK en escritura: el byte se reintenta y se entrega exactamente una vez
-- =============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_ft1248_trx is
end entity tb_ft1248_trx;

architecture sim of tb_ft1248_trx is

    constant CLK_PERIOD : time := 20 ns;

    signal clk        : std_logic := '0';
    signal reset      : std_logic := '1';
    signal done       : boolean := false;

    signal tx_data    : std_logic_vector(7 downto 0) := (others => '0');
    signal tx_start   : std_logic := '0';
    signal tx_ready   : std_logic;
    signal rx_data    : std_logic_vector(7 downto 0);
    signal rx_valid   : std_logic;

    signal ft_ss_n, ft_sclk, ft_miso : std_logic;
    signal ft_miosio  : std_logic;

    signal host_byte  : std_logic_vector(7 downto 0) := (others => '0');
    signal host_push  : std_logic := '0';
    signal dev_byte   : std_logic_vector(7 downto 0);
    signal dev_strobe : std_logic;
    signal tx_full    : std_logic := '0';
    signal nak_writes : std_logic := '0';
    signal rx_level   : natural;

    type byte_list is array (natural range <>) of std_logic_vector(7 downto 0);
    constant RX_BYTES : byte_list := (x"AA", x"12", x"00", x"FF");
    constant TX_BYTES : byte_list := (x"FF", x"55", x"A5", x"01", x"80", x"7E");

    -- Registro de lo recibido por cada lado
    signal rx_log     : byte_list(0 to 63);
    signal rx_count   : natural := 0;
    signal dev_log    : byte_list(0 to 63);
    signal dev_count  : natural := 0;

begin

    clk <= not clk after CLK_PERIOD / 2 when not done;

    dut : entity work.cycloflex_ft1248_trx
        generic map (CLK_FREQ => 50_000_000, SCLK_FREQ => 1_000_000)
        port map (
            clk => clk, reset => reset,
            tx_data => tx_data, tx_start => tx_start, tx_ready => tx_ready,
            rx_data => rx_data, rx_valid => rx_valid,
            ft_ss_n => ft_ss_n, ft_sclk => ft_sclk, ft_miso => ft_miso, ft_miosio => ft_miosio
        );

    ft : entity work.ft220x_model
        port map (
            ft_ss_n => ft_ss_n, ft_sclk => ft_sclk, ft_miso => ft_miso, ft_miosio => ft_miosio,
            host_byte => host_byte, host_push => host_push,
            dev_byte => dev_byte, dev_strobe => dev_strobe,
            tx_full => tx_full, nak_writes => nak_writes, rx_level => rx_level
        );

    -- Registro de bytes recibidos por la FPGA
    process(clk)
    begin
        if rising_edge(clk) and rx_valid = '1' then
            rx_log(rx_count) <= rx_data;
            rx_count <= rx_count + 1;
        end if;
    end process;

    -- Registro de bytes recibidos por el "PC"
    process(dev_strobe)
    begin
        if rising_edge(dev_strobe) then
            dev_log(dev_count) <= dev_byte;
            dev_count <= dev_count + 1;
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

        procedure fpga_send(b : std_logic_vector(7 downto 0)) is
        begin
            wait until rising_edge(clk) and tx_ready = '1';
            tx_data  <= b;
            tx_start <= '1';
            wait until rising_edge(clk);
            tx_start <= '0';
            wait until rising_edge(clk);
            assert tx_ready = '0' report "tx_ready no bajó tras tx_start" severity failure;
        end procedure;

        procedure wait_counts(rx_n, dev_n : natural; timeout : time) is
        begin
            if rx_count < rx_n or dev_count < dev_n then
                wait until (rx_count >= rx_n and dev_count >= dev_n) for timeout;
            end if;
            assert rx_count >= rx_n
                report "Faltan bytes PC->FPGA: " & integer'image(rx_count) & "/" & integer'image(rx_n)
                severity failure;
            assert dev_count >= dev_n
                report "Faltan bytes FPGA->PC: " & integer'image(dev_count) & "/" & integer'image(dev_n)
                severity failure;
        end procedure;

        variable rx_base, dev_base : natural;

    begin
        wait for 5 * CLK_PERIOD;
        reset <= '0';
        wait for 10 us;

        -- 1. PC -> FPGA ----------------------------------------------------
        report "Prueba 1: PC -> FPGA";
        for i in RX_BYTES'range loop
            host_send(RX_BYTES(i));
        end loop;
        wait_counts(RX_BYTES'length, 0, 1 ms);
        for i in RX_BYTES'range loop
            assert rx_log(i) = RX_BYTES(i)
                report "Byte RX " & integer'image(i) & " incorrecto" severity failure;
        end loop;

        -- 2. FPGA -> PC ----------------------------------------------------
        report "Prueba 2: FPGA -> PC";
        for i in TX_BYTES'range loop
            fpga_send(TX_BYTES(i));
        end loop;
        wait_counts(RX_BYTES'length, TX_BYTES'length, 1 ms);
        for i in TX_BYTES'range loop
            assert dev_log(i) = TX_BYTES(i)
                report "Byte TX " & integer'image(i) & " incorrecto: " & to_hstring(dev_log(i)) severity failure;
        end loop;

        -- 3. Simultáneo ------------------------------------------------------
        report "Prueba 3: trafico simultaneo";
        rx_base  := rx_count;
        dev_base := dev_count;
        for i in 0 to 9 loop
            host_send(std_logic_vector(to_unsigned(16 + i, 8)));
        end loop;
        for i in 0 to 9 loop
            fpga_send(std_logic_vector(to_unsigned(100 + i, 8)));
        end loop;
        wait_counts(rx_base + 10, dev_base + 10, 2 ms);
        for i in 0 to 9 loop
            assert rx_log(rx_base + i) = std_logic_vector(to_unsigned(16 + i, 8))
                report "Simultaneo: byte RX " & integer'image(i) & " incorrecto" severity failure;
            assert dev_log(dev_base + i) = std_logic_vector(to_unsigned(100 + i, 8))
                report "Simultaneo: byte TX " & integer'image(i) & " incorrecto" severity failure;
        end loop;

        -- 4. Buffer lleno ----------------------------------------------------
        report "Prueba 4: buffer de escritura lleno";
        dev_base := dev_count;
        tx_full  <= '1';
        wait for 5 us;
        fpga_send(x"C3");
        wait for 200 us;
        assert dev_count = dev_base report "Se escribió con TXE# = '1'" severity failure;
        assert tx_ready = '0' report "El byte pendiente se perdió" severity failure;
        tx_full <= '0';
        wait_counts(0, dev_base + 1, 1 ms);
        assert dev_log(dev_base) = x"C3" report "Byte tras buffer lleno incorrecto" severity failure;

        -- 5. NAK ---------------------------------------------------------------
        report "Prueba 5: NAK y reintento";
        dev_base   := dev_count;
        nak_writes <= '1';
        fpga_send(x"3C");
        wait for 200 us;
        assert dev_count = dev_base report "Byte aceptado pese a NAK" severity failure;
        assert tx_ready = '0' report "Byte con NAK descartado en vez de reintentado" severity failure;
        nak_writes <= '0';
        wait_counts(0, dev_base + 1, 1 ms);
        wait for 200 us;
        assert dev_count = dev_base + 1 report "Byte duplicado tras NAK" severity failure;
        assert dev_log(dev_base) = x"3C" report "Byte tras NAK incorrecto" severity failure;
        assert rx_count = RX_BYTES'length + 10 report "Lecturas espurias" severity failure;

        report "ALL TESTS PASSED (tb_ft1248_trx)";
        done <= true;
        wait;
    end process;

end architecture sim;

-- =============================================================================
-- ft220x_model
-- Modelo de comportamiento (sólo simulación) del FT220X en modo FT1248 1-bit,
-- CPOL = 0, MSB primero, con estado de buffers visible con SS_n inactivo.
-- Sigue los diagramas de DS_FT232H §4.6.2 / DS_FT221X §5:
--   7 ciclos de comando, 1 de turnaround, 8 de datos, ACK ('0') en MISO.
--
-- Lado "PC":
--   host_byte/host_push : encola un byte que la FPGA leerá (PC -> FPGA)
--   dev_byte/dev_strobe : cada byte que la FPGA escribió (FPGA -> PC)
--   tx_full             : simula el buffer de escritura lleno (TXE# = '1')
--   nak_writes          : responde NAK a las escrituras (prueba de reintento)
--
-- Verifica el protocolo y detiene la simulación ante cualquier violación:
-- comando inválido, contienda en MIOSIO, SCLK activo con SS_n inactivo,
-- transacción truncada.
-- =============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity ft220x_model is
    port (
        ft_ss_n    : in    std_logic;
        ft_sclk    : in    std_logic;
        ft_miso    : out   std_logic;
        ft_miosio  : inout std_logic;

        host_byte  : in    std_logic_vector(7 downto 0);
        host_push  : in    std_logic;                     -- flanco de subida = encolar
        dev_byte   : out   std_logic_vector(7 downto 0);
        dev_strobe : out   std_logic;                     -- pulso por byte recibido
        tx_full    : in    std_logic := '0';
        nak_writes : in    std_logic := '0';
        rx_level   : out   natural                        -- bytes pendientes para la FPGA
    );
end entity ft220x_model;

architecture behav of ft220x_model is

    type byte_array is array (0 to 1023) of std_logic_vector(7 downto 0);
    signal fifo     : byte_array;
    signal wr_ptr   : natural := 0;
    signal rd_ptr   : natural := 0;
    signal pop      : boolean := false;

    signal drive    : std_logic := 'Z';     -- lo que el modelo pone en MIOSIO
    signal miso_r   : std_logic := '1';

begin

    -- Pull-up interno del FT220X + driver del modelo
    ft_miosio <= 'H';
    ft_miosio <= drive;
    ft_miso   <= miso_r;
    rx_level  <= wr_ptr - rd_ptr;

    -- Cola PC -> FPGA
    process(host_push, pop)
    begin
        if rising_edge(host_push) then
            fifo(wr_ptr mod 1024) <= host_byte;
            wr_ptr <= wr_ptr + 1;
        end if;
        if pop'event and pop then
            rd_ptr <= rd_ptr + 1;
        end if;
    end process;

    -- Contienda en el bus
    process(ft_miosio)
    begin
        assert ft_miosio /= 'X'
            report "FT220X: contienda en MIOSIO (maestro y esclavo manejando a la vez)" severity failure;
    end process;

    -- Motor del protocolo
    process
        variable cycle   : natural;
        variable cmd     : std_logic_vector(0 to 6);
        variable is_read : boolean;
        variable data    : std_logic_vector(7 downto 0);
        variable ack     : std_logic;
        variable nak     : boolean;
    begin
        dev_strobe <= '0';
        pop        <= false;

        -- --------------------------------------------- SS_n inactivo: estado
        while ft_ss_n /= '0' loop
            if wr_ptr /= rd_ptr then miso_r <= '0'; else miso_r <= '1'; end if;   -- RXF#
            if tx_full = '1' then drive <= '1'; else drive <= '0'; end if;        -- TXE#
            wait on ft_ss_n, ft_sclk, wr_ptr, rd_ptr, tx_full;
            assert not (ft_ss_n = '1' and rising_edge(ft_sclk))
                report "FT220X: SCLK activo con SS_n inactivo" severity failure;
        end loop;

        -- --------------------------------------------- SS_n activo
        drive <= 'Z';                       -- el esclavo suelta MIOSIO de inmediato
        cycle := 0;
        is_read := false;
        nak     := false;
        data    := (others => '0');

        loop
            wait until rising_edge(ft_sclk) or rising_edge(ft_ss_n);
            exit when ft_ss_n = '1';
            cycle := cycle + 1;

            -- Flanco de subida: el esclavo pone datos / estado
            if cycle = 8 then
                -- turnaround: decodificar comando
                if cmd = "0000001" then
                    is_read := true;
                    nak     := wr_ptr = rd_ptr;
                elsif cmd = "0000000" then
                    is_read := false;
                    nak     := tx_full = '1' or nak_writes = '1';
                else
                    report "FT220X: comando no soportado" severity failure;
                end if;
            elsif cycle >= 9 and cycle <= 16 then
                if nak then ack := '1'; else ack := '0'; end if;
                miso_r <= ack;
                if is_read then
                    if cycle = 9 then
                        data := fifo(rd_ptr mod 1024);
                    end if;
                    drive <= data(16 - cycle);
                end if;
            end if;

            wait until falling_edge(ft_sclk) or rising_edge(ft_ss_n);
            exit when ft_ss_n = '1';

            -- Flanco de bajada: el esclavo muestrea
            if cycle <= 7 then
                cmd(cycle - 1) := to_x01(ft_miosio);
            elsif cycle >= 9 and cycle <= 16 and not is_read then
                -- Hold: el maestro no debe cambiar MIOSIO en el flanco de muestreo
                assert ft_miosio'last_event > 0 ns
                    report "FT220X: MIOSIO cambia en el flanco de muestreo (violación de hold)"
                    severity failure;
                data(16 - cycle) := to_x01(ft_miosio);
            end if;
            if cycle = 16 then
                if is_read then
                    drive <= 'Z';           -- se recupera en cuanto SS_n sube
                end if;
            end if;
        end loop;

        -- --------------------------------------------- fin de transacción
        drive <= 'Z';
        if cycle = 16 and not nak then
            if is_read then
                pop <= true;
            else
                dev_byte   <= data;
                dev_strobe <= '1';
            end if;
            wait for 1 ns;
        elsif cycle > 8 and cycle < 16 and not nak then
            report "FT220X: transacción truncada en el ciclo " & integer'image(cycle) severity failure;
        end if;
    end process;

end architecture behav;

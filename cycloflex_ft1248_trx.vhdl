-- =============================================================================
-- cycloflex_ft1248_trx
-- Maestro FT1248 de 1 bit para el FT220X de la CycloFlex (puerto USB-C).
--
-- El PC ve el FT220X como un puerto serie virtual (VCP): lo que el PC escribe
-- aparece en rx_data/rx_valid y lo que se pone en tx_data/tx_start llega al PC.
--
-- Protocolo (DS_FT232H §4.6.2, DS_FT221X §5, CPOL = 0, CPHA = 1, MSB primero):
--   SS_n inactivo : MISO = RXF# ('0' = hay datos para leer)
--                   MIOSIO = TXE# ('0' = hay espacio para escribir)
--   SS_n activo   : 7 ciclos de comando  -> CMD3 x x CMD2 x CMD1 CMD0
--                   1 ciclo de bus turnaround (maestro en alta impedancia)
--                   8 ciclos de datos B7..B0
--                   MISO = ACK ('0') / NAK ('1') durante la fase de datos
--   Maestro y esclavo ponen el dato en el flanco de subida de SCLK y lo
--   muestrean en el flanco de bajada.
--   Comandos: write = 0x0, read = 0x1.
--
-- Interfaz de usuario:
--   tx_start (pulso, sólo se acepta con tx_ready = '1') encola tx_data;
--   tx_ready baja en el ciclo siguiente y vuelve a '1' cuando el byte fue
--   aceptado (ACK) por el FT220X. Un NAK reintenta el byte automáticamente.
--   rx_valid es un pulso de 1 ciclo con el byte recibido en rx_data.
--   Lectura y escritura se alternan si ambas están pendientes (sin inanición).
-- =============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity cycloflex_ft1248_trx is
    generic (
        CLK_FREQ  : integer := 50_000_000;
        SCLK_FREQ : integer := 1_000_000     -- máx. según datasheet: 12 MHz; 1 MHz = margen amplio
    );
    port (
        clk         : in    std_logic;
        reset       : in    std_logic;
        tx_data     : in    std_logic_vector(7 downto 0);
        tx_start    : in    std_logic;
        tx_ready    : out   std_logic;
        rx_data     : out   std_logic_vector(7 downto 0);
        rx_valid    : out   std_logic;
        ft_ss_n     : out   std_logic;
        ft_sclk     : out   std_logic;
        ft_miso     : in    std_logic;
        ft_miosio   : inout std_logic
    );
end entity cycloflex_ft1248_trx;

architecture rtl of cycloflex_ft1248_trx is

    constant HALF_CLKS : integer := CLK_FREQ / (2 * SCLK_FREQ);   -- ciclos por medio periodo SCLK

    -- Bits de comando en el orden en que salen por MIOSIO[0] (posición 0 primero)
    -- Posiciones: 0=CMD3 1=x 2=x 3=CMD2 4=x 5=CMD1 6=CMD0  (x = '0', como en el datasheet)
    constant CMD_WRITE : std_logic_vector(0 to 6) := "0000000";   -- CMD = 0x0
    constant CMD_READ  : std_logic_vector(0 to 6) := "0000001";   -- CMD = 0x1

    constant CMD_CYCLES   : integer := 7;
    constant TA_CYCLE     : integer := CMD_CYCLES + 1;            -- ciclo 8
    constant LAST_CYCLE   : integer := TA_CYCLE + 8;              -- ciclo 16
    constant IDLE_HALVES  : integer := 4;                          -- reposo entre transacciones

    type state_t is (S_IDLE, S_SETUP, S_RISE, S_FALL, S_RELEASE, S_END, S_GAP);
    signal state      : state_t := S_GAP;

    signal div_cnt    : integer range 0 to HALF_CLKS - 1 := 0;
    signal half_tick  : std_logic := '0';
    signal cycle      : integer range 0 to LAST_CYCLE := 0;
    signal gap_cnt    : integer range 0 to IDLE_HALVES := 0;

    signal is_read    : std_logic := '0';
    signal last_read  : std_logic := '0';
    signal ack_ok     : std_logic := '0';

    signal tx_pending : std_logic := '0';
    signal tx_buf     : std_logic_vector(7 downto 0) := (others => '0');
    signal shreg      : std_logic_vector(7 downto 0) := (others => '0');

    signal ss_n_r     : std_logic := '1';
    signal sclk_r     : std_logic := '0';
    signal oe_r       : std_logic := '0';
    signal dout_r     : std_logic := '0';

    signal miso_sync  : std_logic_vector(1 downto 0) := (others => '1');
    signal mio_sync   : std_logic_vector(1 downto 0) := (others => '1');

    signal rx_data_r  : std_logic_vector(7 downto 0) := (others => '0');
    signal rx_valid_r : std_logic := '0';

begin

    -- Pines físicos (todo registrado)
    ft_ss_n   <= ss_n_r;
    ft_sclk   <= sclk_r;
    ft_miosio <= dout_r when oe_r = '1' else 'Z';

    tx_ready  <= not tx_pending;
    rx_data   <= rx_data_r;
    rx_valid  <= rx_valid_r;

    -- Sincronizadores de entradas asíncronas
    process(clk)
    begin
        if rising_edge(clk) then
            miso_sync <= miso_sync(0) & to_x01(ft_miso);
            mio_sync  <= mio_sync(0)  & to_x01(ft_miosio);
        end if;
    end process;

    -- Base de tiempo: un pulso cada medio periodo de SCLK
    process(clk, reset)
    begin
        if reset = '1' then
            div_cnt   <= 0;
            half_tick <= '0';
        elsif rising_edge(clk) then
            if div_cnt = HALF_CLKS - 1 then
                div_cnt   <= 0;
                half_tick <= '1';
            else
                div_cnt   <= div_cnt + 1;
                half_tick <= '0';
            end if;
        end if;
    end process;

    process(clk, reset)
        variable rxf_n, txe_n : std_logic;
        variable do_read      : boolean;
        variable do_write     : boolean;
    begin
        if reset = '1' then
            state      <= S_GAP;
            gap_cnt    <= IDLE_HALVES;
            cycle      <= 0;
            ss_n_r     <= '1';
            sclk_r     <= '0';
            oe_r       <= '0';
            dout_r     <= '0';
            is_read    <= '0';
            last_read  <= '0';
            ack_ok     <= '0';
            tx_pending <= '0';
            tx_buf     <= (others => '0');
            shreg      <= (others => '0');
            rx_data_r  <= (others => '0');
            rx_valid_r <= '0';
        elsif rising_edge(clk) then
            rx_valid_r <= '0';

            -- Cola de transmisión de un byte
            if tx_start = '1' and tx_pending = '0' then
                tx_buf     <= tx_data;
                tx_pending <= '1';
            end if;

            if half_tick = '1' then
                case state is

                    -- ---------------------------------------------------------
                    when S_IDLE =>
                        ss_n_r <= '1';
                        sclk_r <= '0';
                        oe_r   <= '0';
                        rxf_n  := miso_sync(1);
                        txe_n  := mio_sync(1);
                        do_read  := rxf_n = '0';
                        do_write := tx_pending = '1' and txe_n = '0';
                        -- Alternar si ambos están pendientes
                        if do_read and do_write then
                            do_read  := last_read = '0';
                            do_write := not do_read;
                        end if;
                        if do_read or do_write then
                            if do_read then
                                is_read   <= '1';
                                last_read <= '1';
                            else
                                is_read   <= '0';
                                last_read <= '0';
                                shreg     <= tx_buf;
                            end if;
                            ss_n_r <= '0';           -- el esclavo suelta MIOSIO
                            cycle  <= 1;
                            ack_ok <= '1';
                            state  <= S_SETUP;
                        end if;

                    -- Medio periodo de setup de SS_n antes del primer flanco
                    when S_SETUP =>
                        state <= S_RISE;

                    -- ---------------------------------------------------------
                    -- Flanco de subida: el maestro pone su bit
                    when S_RISE =>
                        sclk_r <= '1';
                        if cycle <= CMD_CYCLES then
                            oe_r <= '1';
                            if is_read = '1' then
                                dout_r <= CMD_READ(cycle - 1);
                            else
                                dout_r <= CMD_WRITE(cycle - 1);
                            end if;
                        elsif cycle = TA_CYCLE then
                            oe_r <= '0';             -- bus turnaround
                        elsif is_read = '0' then
                            oe_r   <= '1';
                            dout_r <= shreg(7);
                            shreg  <= shreg(6 downto 0) & '0';
                        else
                            oe_r <= '0';
                        end if;
                        state <= S_FALL;

                    -- Flanco de bajada: el maestro muestrea
                    when S_FALL =>
                        sclk_r <= '0';
                        if cycle > TA_CYCLE then
                            -- ACK/NAK válido durante toda la fase de datos
                            if miso_sync(1) = '1' then
                                ack_ok <= '0';
                            end if;
                            if is_read = '1' then
                                shreg <= shreg(6 downto 0) & mio_sync(1);
                            end if;
                        end if;
                        if cycle = LAST_CYCLE then
                            state <= S_RELEASE;
                        elsif cycle > TA_CYCLE and miso_sync(1) = '1' then
                            state <= S_RELEASE;      -- NAK: abortar de inmediato
                        else
                            cycle <= cycle + 1;
                            state <= S_RISE;
                        end if;

                    -- Soltar MIOSIO medio periodo después del último muestreo
                    -- (respeta el hold del esclavo) y antes de subir SS_n
                    when S_RELEASE =>
                        oe_r  <= '0';
                        state <= S_END;

                    -- ---------------------------------------------------------
                    when S_END =>
                        ss_n_r <= '1';
                        if ack_ok = '1' and cycle = LAST_CYCLE then
                            if is_read = '1' then
                                rx_data_r  <= shreg;
                                rx_valid_r <= '1';
                            else
                                tx_pending <= '0';   -- byte entregado
                            end if;
                        end if;
                        gap_cnt <= IDLE_HALVES;
                        state   <= S_GAP;

                    -- Espera a que el esclavo vuelva a publicar RXF#/TXE#
                    when S_GAP =>
                        ss_n_r <= '1';
                        sclk_r <= '0';
                        oe_r   <= '0';
                        if gap_cnt = 0 then
                            state <= S_IDLE;
                        else
                            gap_cnt <= gap_cnt - 1;
                        end if;
                end case;
            end if;
        end if;
    end process;

end architecture rtl;

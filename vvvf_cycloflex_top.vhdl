library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.vvvf_inverter_pkg.all;

entity vvvf_cycloflex_top is
    port (
        clk_50      : in    std_logic;
        btn_1       : in    std_logic;  -- ACELERADOR (Sube Frecuencia y Voltaje)
        btn_2       : in    std_logic;  -- DESACELERADOR (Baja ambos)

        led_green   : out   std_logic_vector(6 downto 0);
        led_rgb_r   : out   std_logic;
        led_rgb_g   : out   std_logic;
        led_rgb_b   : out   std_logic;

        pwm_u_high  : out   std_logic;
        pwm_u_low   : out   std_logic;
        pwm_v_high  : out   std_logic;
        pwm_v_low   : out   std_logic;
        pwm_w_high  : out   std_logic;
        pwm_w_low   : out   std_logic;

        -- ── Puerto USB-C via FT220X (FT1248 1-bit) ───────────────────────────
        -- Conecta directamente a los pines SPI del esquemático CycloFlex
        ft_ss_n     : out   std_logic;   -- PIN_121 – SPI_SS   (Slave Select, activo bajo)
        ft_sclk     : out   std_logic;   -- PIN_125 – SPI_SCLK (Reloj)
        ft_miso     : in    std_logic;   -- PIN_115 – SPI_MISO (Estado buffer FT220X)
        ft_miosio   : inout std_logic    -- PIN_120 – SPI_MIOSIO_1 (Datos bidireccional)
    );
end entity vvvf_cycloflex_top;

architecture rtl of vvvf_cycloflex_top is

    -- ──────────────────────────────────────────────────────────────────────────
    -- Componente: Inversor VVVF
    -- ──────────────────────────────────────────────────────────────────────────
    component vvvf_inverter is
        port (
            clk          : in  std_logic;
            reset        : in  std_logic;
            voltage_ref  : in  std_logic_vector(11 downto 0);
            freq_ref     : in  std_logic_vector(9 downto 0);
            pwm_u_high   : out std_logic;
            pwm_u_low    : out std_logic;
            pwm_v_high   : out std_logic;
            pwm_v_low    : out std_logic;
            pwm_w_high   : out std_logic;
            pwm_w_low    : out std_logic;
            phase_sync   : out std_logic;
            pwm_freq_out : out std_logic;
            phase_index_out : out std_logic_vector(7 downto 0)
        );
    end component;

    -- ──────────────────────────────────────────────────────────────────────────
    -- Componente: Transmisor USB FT1248 (Full-Duplex)
    -- ──────────────────────────────────────────────────────────────────────────
    component cycloflex_ft1248_trx is
        generic (
            CLK_FREQ  : integer := 50_000_000;
            SCLK_FREQ : integer := 1_000_000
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
    end component;

    -- ──────────────────────────────────────────────────────────────────────────
    -- Señales de control VVVF
    -- ──────────────────────────────────────────────────────────────────────────
    signal reset            : std_logic := '0';
    signal voltage_ref_sig  : unsigned(11 downto 0) := (others => '0');
    signal freq_ref_sig     : unsigned(9 downto 0)  := (others => '0');
    signal pwm_freq_out     : std_logic;
    signal phase_index_sig  : std_logic_vector(7 downto 0);

    signal btn_1_sync, btn_2_sync : std_logic_vector(2 downto 0) := (others => '1');

    -- Debounce de botones (10 ms a 50 MHz)
    constant DEBOUNCE_TICKS : integer := 500_000;
    signal btn_1_db     : std_logic := '1';
    signal btn_2_db     : std_logic := '1';
    signal btn_1_cnt    : integer range 0 to DEBOUNCE_TICKS := 0;
    signal btn_2_cnt    : integer range 0 to DEBOUNCE_TICKS := 0;
    signal btn_1_prev   : std_logic := '1';
    signal btn_2_prev   : std_logic := '1';

    -- Parámetros de la curva V/f (Modo NM-02)
    constant VF_OFFSET : integer := 400;  -- Voltaje mínimo de arranque
    constant VF_SLOPE  : integer := 4;    -- Incremento de voltaje por punto de frecuencia

    -- ──────────────────────────────────────────────────────────────────────────
    -- Señales del transceptor USB
    -- ──────────────────────────────────────────────────────────────────────────
    signal usb_tx_data    : std_logic_vector(7 downto 0) := (others => '0');
    signal usb_tx_start   : std_logic := '0';
    signal usb_tx_ready   : std_logic;
    signal usb_rx_data    : std_logic_vector(7 downto 0);
    signal usb_rx_valid   : std_logic;

    -- Protocolo RX: espera [0xAA, dato] para rechazar basura
    signal rx_has_sync    : std_logic := '0';

    -- Timeout de control USB: si no llega comando valido en 500ms, botones retoman control
    constant USB_TIMEOUT_TICKS : integer := 25_000_000;  -- 500ms a 50 MHz
    signal usb_timeout_cnt     : integer range 0 to USB_TIMEOUT_TICKS := 0;
    signal usb_active          : std_logic := '0';  -- '1' = USB tiene control

    -- ── Timer para telemetría  ────────────────────────────────────────────────
    -- Enviar telemetría cada ~1 ms para no saturar el bus y animar fluido
    constant TELEM_TICKS  : integer := 50_000; -- 50 MHz / 50_000 = 1000 Hz
    signal telem_count    : integer range 0 to TELEM_TICKS := 0;
    
    type telem_state_t is (IDLE, SEND_SYNC, WAIT_SYNC, SEND_FREQ, WAIT_FREQ, SEND_PHASE, WAIT_PHASE);
    signal telem_state    : telem_state_t := IDLE;

    -- ── Timer para LED RX ─────────────────────────────────────────────────────
    -- Pulso visible (ej. 5 ms) cuando recibimos un paquete
    constant LED_PULSE_TICKS : integer := 250_000;
    signal led_rx_count      : integer range 0 to LED_PULSE_TICKS := 0;
    signal led_rx_pulse      : std_logic := '0';

begin

    -- ──────────────────────────────────────────────────────────────────────────
    -- Instancia del Inversor VVVF
    -- ──────────────────────────────────────────────────────────────────────────
    vvvf_inst : vvvf_inverter
    port map (
        clk          => clk_50,
        reset        => reset,
        voltage_ref  => std_logic_vector(voltage_ref_sig),
        freq_ref     => std_logic_vector(freq_ref_sig),
        pwm_u_high   => pwm_u_high,
        pwm_u_low    => pwm_u_low,
        pwm_v_high   => pwm_v_high,
        pwm_v_low    => pwm_v_low,
        pwm_w_high   => pwm_w_high,
        pwm_w_low    => pwm_w_low,
        phase_sync   => open,
        pwm_freq_out => pwm_freq_out,
        phase_index_out => phase_index_sig
    );

    -- ──────────────────────────────────────────────────────────────────────────
    -- Instancia del Transceptor USB FT1248
    -- ──────────────────────────────────────────────────────────────────────────
    usb_trx_inst : cycloflex_ft1248_trx
    generic map (
        CLK_FREQ  => 50_000_000,
        SCLK_FREQ => 1_000_000    -- 1 MHz SCLK
    )
    port map (
        clk         => clk_50,
        reset       => reset,
        tx_data     => usb_tx_data,
        tx_start    => usb_tx_start,
        tx_ready    => usb_tx_ready,
        rx_data     => usb_rx_data,
        rx_valid    => usb_rx_valid,
        ft_ss_n     => ft_ss_n,
        ft_sclk     => ft_sclk,
        ft_miso     => ft_miso,
        ft_miosio   => ft_miosio
    );

    -- ──────────────────────────────────────────────────────────────────────────
    -- Control V/f + sincronización y debounce de botones
    -- ──────────────────────────────────────────────────────────────────────────
    process(clk_50)
        variable target_volt : integer;
    begin
        if rising_edge(clk_50) then
            -- Sincronización de botones (3 flip-flops, evita metaestabilidad)
            btn_1_sync <= btn_1_sync(1 downto 0) & btn_1;
            btn_2_sync <= btn_2_sync(1 downto 0) & btn_2;

            -- Debounce btn_1: espera 10 ms estable antes de aceptar cambio
            if btn_1_sync(2) /= btn_1_db then
                if btn_1_cnt = DEBOUNCE_TICKS then
                    btn_1_db  <= btn_1_sync(2);
                    btn_1_cnt <= 0;
                else
                    btn_1_cnt <= btn_1_cnt + 1;
                end if;
            else
                btn_1_cnt <= 0;
            end if;

            -- Debounce btn_2
            if btn_2_sync(2) /= btn_2_db then
                if btn_2_cnt = DEBOUNCE_TICKS then
                    btn_2_db  <= btn_2_sync(2);
                    btn_2_cnt <= 0;
                else
                    btn_2_cnt <= btn_2_cnt + 1;
                end if;
            else
                btn_2_cnt <= 0;
            end if;

            -- Registro previo para detección de flancos (debounced)
            btn_1_prev <= btn_1_db;
            btn_2_prev <= btn_2_db;

            -- Reset de seguridad: presionar ambos botones simultáneamente
            if btn_1_db = '0' and btn_2_db = '0' then
                reset           <= '1';
                freq_ref_sig    <= (others => '0');
                voltage_ref_sig <= (others => '0');
                rx_has_sync     <= '0';
            else
                reset <= '0';

                -- Timeout USB: contador regresivo; se recarga con cada comando valido
                if usb_timeout_cnt > 0 then
                    usb_timeout_cnt <= usb_timeout_cnt - 1;
                    usb_active <= '1';
                else
                    usb_active <= '0';
                    rx_has_sync <= '0';  -- reset framing si USB inactivo
                end if;

                -- Control de frecuencia por recepción USB (protocolo: [0xAA, freq_byte])
                if usb_rx_valid = '1' then
                    if rx_has_sync = '0' then
                        -- Esperando byte de sincronización
                        if usb_rx_data = x"AA" then
                            rx_has_sync <= '1';
                        end if;
                    else
                        -- Byte de dato valido: aplicar frecuencia y recargar timeout
                        rx_has_sync     <= '0';
                        usb_timeout_cnt <= USB_TIMEOUT_TICKS;
                        usb_active      <= '1';
                        freq_ref_sig    <= to_unsigned(to_integer(unsigned(usb_rx_data)) * 3, 10);
                    end if;
                end if;

                -- Botones: solo actuan si USB no tiene control activo
                if usb_active = '0' then
                    if btn_1_prev = '1' and btn_1_db = '0' then  -- ACELERADOR
                        if freq_ref_sig < 900 then
                            freq_ref_sig <= freq_ref_sig + 10;
                        end if;
                    elsif btn_2_prev = '1' and btn_2_db = '0' then  -- DESACELERADOR
                        if freq_ref_sig >= 10 then
                            freq_ref_sig <= freq_ref_sig - 10;
                        else
                            freq_ref_sig <= (others => '0');  -- clamp a 0
                        end if;
                    end if;
                end if;

                -- Curva V/f automática: voltaje sigue a la frecuencia
                if freq_ref_sig = 0 then
                    voltage_ref_sig <= (others => '0');
                else
                    target_volt := (to_integer(freq_ref_sig) * VF_SLOPE) + VF_OFFSET;
                    if target_volt > 4095 then target_volt := 4095; end if;
                    voltage_ref_sig <= to_unsigned(target_volt, 12);
                end if;
            end if;
        end if;
    end process;

    -- ──────────────────────────────────────────────────────────────────────────
    -- Transmisión de Telemetría USB (Framing de 3 Bytes: [0xFF, Freq, Phase])
    -- ──────────────────────────────────────────────────────────────────────────
    process(clk_50)
        variable telem_val_f : integer;
    begin
        if rising_edge(clk_50) then
            usb_tx_start <= '0';
            
            if reset = '1' then
                telem_count <= 0;
                telem_state <= IDLE;
            else
                if telem_count < TELEM_TICKS then
                    telem_count <= telem_count + 1;
                else
                    telem_count <= 0;
                    if telem_state = IDLE then
                        telem_state <= SEND_SYNC;
                    end if;
                end if;

                case telem_state is
                    when IDLE =>
                        null;
                        
                    when SEND_SYNC =>
                        if usb_tx_ready = '1' then
                            usb_tx_data  <= x"FF";
                            usb_tx_start <= '1';
                            telem_state  <= WAIT_SYNC;
                        end if;
                        
                    when WAIT_SYNC =>
                        if usb_tx_ready = '0' then
                            telem_state <= SEND_FREQ;
                        end if;
                        
                    when SEND_FREQ =>
                        if usb_tx_ready = '1' then
                            telem_val_f := to_integer(freq_ref_sig) * 73 / 256;
                            if telem_val_f > 254 then telem_val_f := 254; end if;
                            usb_tx_data  <= std_logic_vector(to_unsigned(telem_val_f, 8));
                            usb_tx_start <= '1';
                            telem_state  <= WAIT_FREQ;
                        end if;
                        
                    when WAIT_FREQ =>
                        if usb_tx_ready = '0' then
                            telem_state <= SEND_PHASE;
                        end if;
                        
                    when SEND_PHASE =>
                        if usb_tx_ready = '1' then
                            if phase_index_sig = x"FF" then
                                usb_tx_data <= x"FE";
                            else
                                usb_tx_data <= phase_index_sig;
                            end if;
                            usb_tx_start <= '1';
                            telem_state  <= WAIT_PHASE;
                        end if;
                        
                    when WAIT_PHASE =>
                        if usb_tx_ready = '0' then
                            telem_state <= IDLE;
                        end if;
                end case;
            end if;
        end if;
    end process;
    
    -- ──────────────────────────────────────────────────────────────────────────
    -- Extensor de pulso para el LED RX
    -- ──────────────────────────────────────────────────────────────────────────
    process(clk_50)
    begin
        if rising_edge(clk_50) then
            if reset = '1' then
                led_rx_count <= 0;
                led_rx_pulse <= '0';
            else
                if usb_rx_valid = '1' then
                    led_rx_count <= LED_PULSE_TICKS;
                    led_rx_pulse <= '1';
                elsif led_rx_count > 0 then
                    led_rx_count <= led_rx_count - 1;
                    led_rx_pulse <= '1';
                else
                    led_rx_pulse <= '0';
                end if;
            end if;
        end if;
    end process;

    -- ──────────────────────────────────────────────────────────────────────────
    -- Indicadores de Estado (LEDs)
    -- ──────────────────────────────────────────────────────────────────────────
    led_green(0)          <= not reset;
    led_green(1)          <= pwm_freq_out;
    led_green(2)          <= not usb_tx_ready;   -- LED: TX USB activo
    led_green(6 downto 3) <= std_logic_vector(freq_ref_sig(9 downto 6));

    led_rgb_r <= reset;
    led_rgb_g <= not reset and not led_rx_pulse;  -- Verde al recibir comandos (telemetría RX)
    led_rgb_b <= not reset and not usb_tx_ready;  -- Azul al enviar (telemetría TX)

end architecture rtl;

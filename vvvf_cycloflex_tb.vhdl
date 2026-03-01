library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity vvvf_cycloflex_tb is
end entity vvvf_cycloflex_tb;

architecture sim of vvvf_cycloflex_tb is

    component vvvf_cycloflex_top is
        port (
            clk_50      : in std_logic;
            btn_1       : in std_logic;
            btn_2       : in std_logic;
            led_green   : out std_logic_vector(6 downto 0);
            led_rgb_r   : out std_logic;
            led_rgb_g   : out std_logic;
            led_rgb_b   : out std_logic;
            pwm_u_high  : out std_logic;
            pwm_u_low   : out std_logic;
            pwm_v_high  : out std_logic;
            pwm_v_low   : out std_logic;
            pwm_w_high  : out std_logic;
            pwm_w_low   : out std_logic;
            ft_ss_n     : out std_logic;
            ft_sclk     : out std_logic;
            ft_miso     : in  std_logic;
            ft_miosio   : inout std_logic
        );
    end component;

    signal clk_50       : std_logic := '0';
    signal btn_1        : std_logic := '1';
    signal btn_2        : std_logic := '1';
    signal led_green    : std_logic_vector(6 downto 0);
    signal led_rgb_r, led_rgb_g, led_rgb_b : std_logic;
    signal pwm_u_high, pwm_u_low : std_logic;
    signal pwm_v_high, pwm_v_low : std_logic;
    signal pwm_w_high, pwm_w_low : std_logic;

    signal ft_ss_n, ft_sclk : std_logic;
    signal ft_miso         : std_logic := '1';
    signal ft_miosio       : std_logic := 'Z';

    constant CLK_PERIOD : time := 20 ns;

begin

    dut: vvvf_cycloflex_top
    port map (
        clk_50 => clk_50, btn_1 => btn_1, btn_2 => btn_2,
        led_green => led_green, led_rgb_r => led_rgb_r, led_rgb_g => led_rgb_g, led_rgb_b => led_rgb_b,
        pwm_u_high => pwm_u_high, pwm_u_low => pwm_u_low,
        pwm_v_high => pwm_v_high, pwm_v_low => pwm_v_low,
        pwm_w_high => pwm_w_high, pwm_w_low => pwm_w_low,
        ft_ss_n => ft_ss_n,
        ft_sclk => ft_sclk,
        ft_miso => ft_miso,
        ft_miosio => ft_miosio
    );

    clk_process: process
    begin
        clk_50 <= '0'; wait for CLK_PERIOD/2;
        clk_50 <= '1'; wait for CLK_PERIOD/2;
    end process;

    stim_process: process
    begin
        wait for 100 ns;
        -- ft_miso a '0' indica a la FPGA que tenemos un dato listo para leer
        ft_miso <= '0'; 
        wait until ft_ss_n = '0';

        -- FASE DE COMANDO: Esperamos 8 flancos de bajada (comando de 8 bits)
        for i in 1 to 8 loop
            wait until falling_edge(ft_sclk);
        end loop;

        -- FASE DE TURNAROUND: 1 flanco de bajada extra
        wait until falling_edge(ft_sclk);
        
        -- DATA_XFER: Simulamos envío del byte x"AA" (170) -> freq_ref = 170 * 3 = 510 Hz
        -- El chip FT220X pone el dato inmediatamente después del flanco de bajada
        ft_miosio <= '1'; wait until falling_edge(ft_sclk); -- bit 7
        ft_miosio <= '0'; wait until falling_edge(ft_sclk); -- bit 6
        ft_miosio <= '1'; wait until falling_edge(ft_sclk); -- bit 5
        ft_miosio <= '0'; wait until falling_edge(ft_sclk); -- bit 4
        ft_miosio <= '1'; wait until falling_edge(ft_sclk); -- bit 3
        ft_miosio <= '0'; wait until falling_edge(ft_sclk); -- bit 2
        ft_miosio <= '1'; wait until falling_edge(ft_sclk); -- bit 1
        ft_miosio <= '0'; wait until falling_edge(ft_sclk); -- bit 0
        
        -- Termina el byte, liberamos el bus (alta impedancia)
        ft_miosio <= 'Z';
        
        -- Esperamos a que la FPGA termine y cierre la transacción
        wait until ft_ss_n = '1';
        ft_miso <= '1'; -- Buffer del FT220X vacío de nuevo
        
        report "====== TRAMA RX ENVIADA (0xAA) ======";
        wait for 5 ms;
        
    end process;

end architecture sim;

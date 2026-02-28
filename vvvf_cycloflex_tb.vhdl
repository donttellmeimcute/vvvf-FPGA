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
            seg_display : out std_logic_vector(20 downto 0);
            pwm_u_high  : out std_logic;
            pwm_u_low   : out std_logic;
            pwm_v_high  : out std_logic;
            pwm_v_low   : out std_logic;
            pwm_w_high  : out std_logic;
            pwm_w_low   : out std_logic;
            io_ext      : inout std_logic_vector(64 downto 0)
        );
    end component;

    signal clk_50       : std_logic := '0';
    signal btn_1        : std_logic := '1';
    signal btn_2        : std_logic := '1';
    signal led_green    : std_logic_vector(6 downto 0);
    signal led_rgb_r, led_rgb_g, led_rgb_b : std_logic;
    signal seg_display  : std_logic_vector(20 downto 0);
    signal pwm_u_high, pwm_u_low : std_logic;
    signal pwm_v_high, pwm_v_low : std_logic;
    signal pwm_w_high, pwm_w_low : std_logic;
    signal io_ext       : std_logic_vector(64 downto 0) := (others => 'Z');

    constant CLK_PERIOD : time := 20 ns;

begin

    dut: vvvf_cycloflex_top
    port map (
        clk_50 => clk_50, btn_1 => btn_1, btn_2 => btn_2,
        led_green => led_green, led_rgb_r => led_rgb_r, led_rgb_g => led_rgb_g, led_rgb_b => led_rgb_b,
        seg_display => seg_display,
        pwm_u_high => pwm_u_high, pwm_u_low => pwm_u_low,
        pwm_v_high => pwm_v_high, pwm_v_low => pwm_v_low,
        pwm_w_high => pwm_w_high, pwm_w_low => pwm_w_low,
        io_ext => io_ext
    );

    clk_process: process
    begin
        clk_50 <= '0'; wait for CLK_PERIOD/2;
        clk_50 <= '1'; wait for CLK_PERIOD/2;
    end process;

    stim_process: process
    begin
        wait for 100 ns;
        -- Incrementar frecuencia
        for i in 1 to 20 loop
            btn_1 <= '0'; wait for 1 ms; btn_1 <= '1'; wait for 1 ms;
        end loop;
        -- Incrementar voltaje
        for i in 1 to 20 loop
            btn_2 <= '0'; wait for 1 ms; btn_2 <= '1'; wait for 1 ms;
        end loop;
        wait for 100 ms;
        report "Simulacion finalizada exitosamente";
        wait;
    end process;

end architecture sim;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.vvvf_inverter_pkg.all;

entity vvvf_inverter is
    port (
        clk              : in std_logic;
        reset            : in std_logic;
        voltage_ref      : in std_logic_vector(11 downto 0);
        freq_ref         : in std_logic_vector(9 downto 0);
        pwm_u_high       : out std_logic;
        pwm_u_low        : out std_logic;
        pwm_v_high       : out std_logic;
        pwm_v_low        : out std_logic;
        pwm_w_high       : out std_logic;
        pwm_w_low        : out std_logic;
        phase_sync       : out std_logic;
        pwm_freq_out     : out std_logic
    );
end entity vvvf_inverter;

architecture rtl of vvvf_inverter is

    signal freq_accumulator : unsigned(27 downto 0) := (others => '0');
    signal phase_index      : integer range 0 to 255 := 0;
    
    -- Control de Portadora (Melodía NM-02)
    signal current_carrier_period : integer := 33333;
    signal carrier_counter        : integer := 0;
    signal carrier_value          : unsigned(15 downto 0) := (others => '0');
    signal carrier_ramp           : std_logic := '0';
    
    signal sine_u, sine_v, sine_w : unsigned(11 downto 0) := (others => '0');
    signal modulated_u, modulated_v, modulated_w : unsigned(23 downto 0) := (others => '0');
    
    signal dt_u_h, dt_u_l : integer range 0 to DEADTIME_CLKS := 0;
    signal dt_v_h, dt_v_l : integer range 0 to DEADTIME_CLKS := 0;
    signal dt_w_h, dt_w_l : integer range 0 to DEADTIME_CLKS := 0;
    
    signal pwm_u_h_int, pwm_u_l_int : std_logic := '0';
    signal pwm_v_h_int, pwm_v_l_int : std_logic := '0';
    signal pwm_w_h_int, pwm_w_l_int : std_logic := '0';

begin

    -- DDS y Generación de Seno
    process(clk, reset)
        variable inc_temp : unsigned(19 downto 0);
    begin
        if reset = '1' then
            freq_accumulator <= (others => '0');
        elsif rising_edge(clk) then
            inc_temp := unsigned(freq_ref) * to_unsigned(537, 10);
            freq_accumulator <= freq_accumulator + resize(inc_temp(19 downto 10), 28);
        end if;
    end process;

    phase_index <= to_integer(freq_accumulator(27 downto 20));
    sine_u <= to_unsigned(sine_lut(phase_index), 12);
    sine_v <= to_unsigned(sine_lut((phase_index + 85) mod 256), 12);
    sine_w <= to_unsigned(sine_lut((phase_index + 170) mod 256), 12);

    modulated_u <= sine_u * unsigned(voltage_ref);
    modulated_v <= sine_v * unsigned(voltage_ref);
    modulated_w <= sine_w * unsigned(voltage_ref);

    -- ==================== GENERADOR DE PORTADORA PWM ====================
    -- Portadora triangular con período variable según f_ref
    -- f_carrier = 50MHz / (33333 - f_ref * 21)
    -- Rango: 1500 Hz (f_ref=0) a 3463 Hz (f_ref=900)
    process(clk, reset)
        variable f_ref_int : integer;
    begin
        if reset = '1' then
            current_carrier_period <= 33333; -- 1.5 kHz (Inicio)
        elsif rising_edge(clk) then
            f_ref_int := to_integer(unsigned(freq_ref));

            -- Portadora lineal: período decrece según f_ref
            current_carrier_period <= 33333 - (f_ref_int * 21);

            -- Lógica de contador síncrono para rampa triangular
            if carrier_counter >= current_carrier_period then
                carrier_counter <= 0;
                carrier_ramp <= not carrier_ramp;
            else
                carrier_counter <= carrier_counter + 1;
            end if;

            -- Cálculo de rampa triangular (0 a 65535)
            if carrier_ramp = '0' then
                carrier_value <= resize((to_unsigned(carrier_counter, 32) * 65535) / to_unsigned(current_carrier_period, 32), 16);
            else
                carrier_value <= resize((to_unsigned(current_carrier_period - carrier_counter, 32) * 65535) / to_unsigned(current_carrier_period, 32), 16);
            end if;
        end if;
    end process;

    pwm_freq_out <= carrier_ramp;

    -- ==================== COMPARADOR CON DEAD-TIME ====================
    -- Dead-time sincrónico: garantiza que high y low nunca estén activos simultáneamente
    -- Comparación PWM: modulated (sin escala) > carrier_value (ambos 16 bits)
    process(clk, reset)
        variable mod_u_n, mod_v_n, mod_w_n : unsigned(15 downto 0);
    begin
        if reset = '1' then
            pwm_u_h_int <= '0'; pwm_u_l_int <= '0';
            pwm_v_h_int <= '0'; pwm_v_l_int <= '0';
            pwm_w_h_int <= '0'; pwm_w_l_int <= '0';
            dt_u_h <= 0; dt_u_l <= 0;
            dt_v_h <= 0; dt_v_l <= 0;
            dt_w_h <= 0; dt_w_l <= 0;
        elsif rising_edge(clk) then
            -- Normalizar modulated a 16 bits: tomar bits 23-8
            -- modulated va de 0 a 16,776,960 (24 bits)
            -- Dividir entre 256 → rango 0 a 65535 (16 bits)
            mod_u_n := modulated_u(23 downto 8);
            mod_v_n := modulated_v(23 downto 8);
            mod_w_n := modulated_w(23 downto 8);

            -- ===== FASE U =====
            if dt_u_h > 0 then
                dt_u_h <= dt_u_h - 1;
                pwm_u_h_int <= '0';
            elsif dt_u_l > 0 then
                dt_u_l <= dt_u_l - 1;
                pwm_u_l_int <= '0';
            else
                -- Dead-time terminado, hacer comparación
                if mod_u_n > carrier_value then
                    pwm_u_h_int <= '1';
                    pwm_u_l_int <= '0';
                    dt_u_h <= DEADTIME_CLKS;
                else
                    pwm_u_h_int <= '0';
                    pwm_u_l_int <= '1';
                    dt_u_l <= DEADTIME_CLKS;
                end if;
            end if;

            -- ===== FASE V =====
            if dt_v_h > 0 then
                dt_v_h <= dt_v_h - 1;
                pwm_v_h_int <= '0';
            elsif dt_v_l > 0 then
                dt_v_l <= dt_v_l - 1;
                pwm_v_l_int <= '0';
            else
                -- Dead-time terminado, hacer comparación
                if mod_v_n > carrier_value then
                    pwm_v_h_int <= '1';
                    pwm_v_l_int <= '0';
                    dt_v_h <= DEADTIME_CLKS;
                else
                    pwm_v_h_int <= '0';
                    pwm_v_l_int <= '1';
                    dt_v_l <= DEADTIME_CLKS;
                end if;
            end if;

            -- ===== FASE W =====
            if dt_w_h > 0 then
                dt_w_h <= dt_w_h - 1;
                pwm_w_h_int <= '0';
            elsif dt_w_l > 0 then
                dt_w_l <= dt_w_l - 1;
                pwm_w_l_int <= '0';
            else
                -- Dead-time terminado, hacer comparación
                if mod_w_n > carrier_value then
                    pwm_w_h_int <= '1';
                    pwm_w_l_int <= '0';
                    dt_w_h <= DEADTIME_CLKS;
                else
                    pwm_w_h_int <= '0';
                    pwm_w_l_int <= '1';
                    dt_w_l <= DEADTIME_CLKS;
                end if;
            end if;
        end if;
    end process;

    pwm_u_high <= pwm_u_h_int; pwm_u_low <= pwm_u_l_int;
    pwm_v_high <= pwm_v_h_int; pwm_v_low <= pwm_v_l_int;
    pwm_w_high <= pwm_w_h_int; pwm_w_low <= pwm_w_l_int;
    phase_sync <= freq_accumulator(27);

end architecture rtl;

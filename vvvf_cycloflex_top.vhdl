library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.vvvf_inverter_pkg.all;

entity vvvf_cycloflex_top is
    port (
        clk_50      : in std_logic;
        btn_1       : in std_logic;  -- ACELERADOR (Sube Frecuencia y Voltaje)
        btn_2       : in std_logic;  -- DESACELERADOR (Baja ambos)
        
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
end entity vvvf_cycloflex_top;

architecture rtl of vvvf_cycloflex_top is

    component vvvf_inverter is
        port (
            clk          : in std_logic;
            reset        : in std_logic;
            voltage_ref  : in std_logic_vector(11 downto 0);
            freq_ref     : in std_logic_vector(9 downto 0);
            pwm_u_high   : out std_logic;
            pwm_u_low    : out std_logic;
            pwm_v_high   : out std_logic;
            pwm_v_low    : out std_logic;
            pwm_w_high   : out std_logic;
            pwm_w_low    : out std_logic;
            phase_sync   : out std_logic;
            pwm_freq_out : out std_logic
        );
    end component;

    signal reset            : std_logic := '0';
    signal voltage_ref_sig  : unsigned(11 downto 0) := (others => '0');
    signal freq_ref_sig     : unsigned(9 downto 0) := (others => '0');
    signal pwm_freq_out     : std_logic;

    signal btn_1_sync, btn_2_sync : std_logic_vector(2 downto 0) := (others => '1');
    
    -- Parámetros de la curva V/f (Modo NM-02)
    constant VF_OFFSET      : integer := 400;  -- Voltaje mínimo para arranque (Torque inicial)
    constant VF_SLOPE       : integer := 4;    -- Cuántos puntos de voltaje suben por cada punto de frecuencia

begin

    -- Instancia del Inversor
    vvvf_inst: vvvf_inverter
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
        pwm_freq_out => pwm_freq_out
    );

    -- ==================== CONTROL AUTOMATIZADO V/f ====================
    process(clk_50)
        variable target_volt : integer;
    begin
        if rising_edge(clk_50) then
            -- Sincronización
            btn_1_sync <= btn_1_sync(1 downto 0) & btn_1;
            btn_2_sync <= btn_2_sync(1 downto 0) & btn_2;
            
            -- Reset de seguridad (Ambos botones)
            if btn_1_sync(2) = '0' and btn_2_sync(2) = '0' then
                reset <= '1';
                freq_ref_sig <= (others => '0');
                voltage_ref_sig <= (others => '0');
            else
                reset <= '0';
                
                -- Control de Frecuencia (Referencia Maestra)
                if btn_1_sync(2) = '1' and btn_1_sync(1) = '0' then -- Presionar ACELERADOR
                    if freq_ref_sig < 900 then 
                        freq_ref_sig <= freq_ref_sig + 10;
                    end if;
                elsif btn_2_sync(2) = '1' and btn_2_sync(1) = '0' then -- Presionar DESACELERADOR
                    if freq_ref_sig > 0 then
                        freq_ref_sig <= freq_ref_sig - 10;
                    end if;
                end if;

                -- AUTOMATIZACIÓN V/f: El voltaje persigue a la frecuencia
                -- Fórmula: V = (F * Pendiente) + Offset
                if freq_ref_sig = 0 then
                    voltage_ref_sig <= (others => '0');
                else
                    target_volt := (to_integer(freq_ref_sig) * VF_SLOPE) + VF_OFFSET;
                    if target_volt > 4095 then target_volt := 4095; end if; -- Límite 100%
                    voltage_ref_sig <= to_unsigned(target_volt, 12);
                end if;
            end if;
        end if;
    end process;

    -- Indicadores de Estado
    led_green(0) <= not reset;
    led_green(1) <= pwm_freq_out;
    led_green(6 downto 2) <= std_logic_vector(freq_ref_sig(9 downto 5));

    led_rgb_r <= reset;
    led_rgb_g <= not reset and not btn_1; -- Verde al acelerar
    led_rgb_b <= not reset and not btn_2; -- Azul al desacelerar

    -- Displays (Frecuencia en Hz y Voltaje en %)
    process(freq_ref_sig, voltage_ref_sig)
        variable f_hz, v_pct : integer;
        function to_7seg(n : integer) return std_logic_vector is
        begin
            case n is
                when 0 => return "0111111"; when 1 => return "0000110";
                when 2 => return "1011011"; when 3 => return "1001111";
                when 4 => return "1100110"; when 5 => return "1101101";
                when 6 => return "1111101"; when 7 => return "0000111";
                when 8 => return "1111111"; when 9 => return "1101111";
                when others => return "1000000";
            end case;
        end function;
    begin
        f_hz := to_integer(freq_ref_sig) * 100 / 1024;
        v_pct := to_integer(voltage_ref_sig) * 100 / 4096;
        
        seg_display(6 downto 0)   <= to_7seg(f_hz mod 10);      -- Freq Unidades
        seg_display(13 downto 7)  <= to_7seg((f_hz / 10) mod 10); -- Freq Decenas
        seg_display(20 downto 14) <= to_7seg((v_pct / 10) mod 10); -- Volt Decenas (%)
    end process;

    io_ext <= (others => 'Z');

end architecture rtl;

# =============================================================================
# Restricciones de tiempo - VVVF CycloFlex
# =============================================================================

# Oscilador de 50 MHz
create_clock -name clk_50 -period 20.000 [get_ports clk_50]
derive_clock_uncertainty

# Botones: asíncronos, pasan por un sincronizador de 3 flip-flops
set_false_path -from [get_ports {btn_1 btn_2}]

# FT1248: SCLK lo genera la lógica a 1 MHz (500 ns por medio periodo) y las
# entradas pasan por sincronizadores, así que no hay relación de tiempo con
# clk_50 que analizar.
set_false_path -from [get_ports {ft_miso ft_miosio}]
set_false_path -to   [get_ports {ft_ss_n ft_sclk ft_miosio}]

# Indicadores: sin requisito de tiempo
set_false_path -to [get_ports {led_green[*] led_rgb_r led_rgb_g led_rgb_b seg_display[*] seg_dp[*]}]

# Compuertas IGBT: registros en el IOE; la resolución útil es de microsegundos
set_false_path -to [get_ports {pwm_u_high pwm_u_low pwm_v_high pwm_v_low pwm_w_high pwm_w_low}]

# =============================================================================
# Asignación de pines - VVVF CycloFlex (Cyclone 10 LP 10CL016YE144C8G)
# Fuente: CycloFlex FPGA Development System Data Sheet V6 (Earth People Technology)
#
# Uso:
#   * Automático: quartus_sh -t quartus/create_project.tcl  (lo incluye)
#   * Manual: con el proyecto abierto, Tools > Tcl Scripts... > cycloflex_pins.tcl
# =============================================================================

package require ::quartus::project

# ==================== RELOJ Y BOTONES ====================
# Reloj nativo de 50 MHz
set_location_assignment PIN_22  -to clk_50

# Botones SW1/SW2 (activos en bajo; la placa ya tiene condensador antirrebote)
set_location_assignment PIN_126 -to btn_1
set_location_assignment PIN_91  -to btn_2
set_instance_assignment -name WEAK_PULL_UP_RESISTOR ON -to btn_1
set_instance_assignment -name WEAK_PULL_UP_RESISTOR ON -to btn_2

# ==================== LEDS VERDES (USER_LEDS[7:0]) ====================
set_location_assignment PIN_10  -to led_green[0]
set_location_assignment PIN_32  -to led_green[1]
set_location_assignment PIN_33  -to led_green[2]
set_location_assignment PIN_42  -to led_green[3]
set_location_assignment PIN_114 -to led_green[4]
set_location_assignment PIN_112 -to led_green[5]
set_location_assignment PIN_113 -to led_green[6]
set_location_assignment PIN_106 -to led_green[7]

# ==================== LED RGB (SML-LX0404, activo en bajo) ====================
set_location_assignment PIN_43  -to led_rgb_r
set_location_assignment PIN_49  -to led_rgb_g
set_location_assignment PIN_44  -to led_rgb_b

# ==================== DISPLAYS 7 SEGMENTOS (ánodo común, activos en bajo) ====
# Orden de bits por display: [0]=a [1]=b [2]=c [3]=d [4]=e [5]=f [6]=g
# Display 1 (unidades de Hz)
set_location_assignment PIN_142 -to seg_display[0]
set_location_assignment PIN_141 -to seg_display[1]
set_location_assignment PIN_135 -to seg_display[2]
set_location_assignment PIN_137 -to seg_display[3]
set_location_assignment PIN_136 -to seg_display[4]
set_location_assignment PIN_143 -to seg_display[5]
set_location_assignment PIN_144 -to seg_display[6]
set_location_assignment PIN_133 -to seg_dp[0]

# Display 2 (decenas de Hz)
# Nota: los pines 66, 67, 68 y 71 se comparten con la flash serie (U10), que
# este diseño no usa.
set_location_assignment PIN_72  -to seg_display[7]
set_location_assignment PIN_71  -to seg_display[8]
set_location_assignment PIN_69  -to seg_display[9]
set_location_assignment PIN_68  -to seg_display[10]
set_location_assignment PIN_67  -to seg_display[11]
set_location_assignment PIN_132 -to seg_display[12]
set_location_assignment PIN_66  -to seg_display[13]
set_location_assignment PIN_65  -to seg_dp[1]

# Display 3 (estado: P / b / C / - / E; punto = control USB)
set_location_assignment PIN_105 -to seg_display[14]
set_location_assignment PIN_100 -to seg_display[15]
set_location_assignment PIN_99  -to seg_display[16]
set_location_assignment PIN_101 -to seg_display[17]
set_location_assignment PIN_103 -to seg_display[18]
set_location_assignment PIN_111 -to seg_display[19]
set_location_assignment PIN_119 -to seg_display[20]
set_location_assignment PIN_98  -to seg_dp[2]

# ==================== USB-C: FT220X en modo FT1248 ====================
set_location_assignment PIN_121 -to ft_ss_n
set_location_assignment PIN_125 -to ft_sclk
set_location_assignment PIN_115 -to ft_miso
set_location_assignment PIN_120 -to ft_miosio
# El FT220X tiene pull-ups internos; éste evita una línea flotante si no hay USB
set_instance_assignment -name WEAK_PULL_UP_RESISTOR ON -to ft_miosio
set_instance_assignment -name WEAK_PULL_UP_RESISTOR ON -to ft_miso

# ==================== COMPUERTAS IGBT (PWM) ====================
# J8-5 (PIN_51), J13-1..4 (PIN_52..55), J8-4 (PIN_58)
# IMPORTANTE: durante la configuración de la FPGA los pines quedan en alta
# impedancia con pull-up débil. Ponga resistencias de pull-down (p. ej. 4.7 kΩ)
# en las entradas del driver de compuerta para que los IGBTs permanezcan
# apagados mientras la FPGA arranca.
set_location_assignment PIN_51  -to pwm_u_high
set_location_assignment PIN_52  -to pwm_u_low
set_location_assignment PIN_53  -to pwm_v_high
set_location_assignment PIN_54  -to pwm_v_low
set_location_assignment PIN_55  -to pwm_w_high
set_location_assignment PIN_58  -to pwm_w_low
foreach p {pwm_u_high pwm_u_low pwm_v_high pwm_v_low pwm_w_high pwm_w_low} {
    # Registro en el IOE: los 6 flancos salen alineados con el reloj
    set_instance_assignment -name FAST_OUTPUT_REGISTER ON -to $p
}

# ==================== ESTÁNDAR DE E/S ====================
set_global_assignment -name STRATIX_DEVICE_IO_STANDARD "3.3-V LVTTL"

# Guardar los cambios (si se ejecuta con el proyecto abierto)
export_assignments

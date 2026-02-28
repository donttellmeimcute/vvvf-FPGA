# TCL Script para asignación de pines - VVVF CycloFlex
# Basado en el manual de la CycloFlex para Cyclone 10 LP

# Cargar paquete de asignaciones
package require ::quartus::project

# ==================== RELOJ Y BOTONES ====================
# Reloj nativo de 50 MHz
set_location_assignment PIN_22 -to clk_50

# Botones (Pull-up interno activado para lógica activa en bajo)
set_location_assignment PIN_126 -to btn_1
set_instance_assignment -name WEAK_PULL_UP_RESISTOR ON -to btn_1

set_location_assignment PIN_91 -to btn_2
set_instance_assignment -name WEAK_PULL_UP_RESISTOR ON -to btn_2

# ==================== LEDS VERDES ====================
set_location_assignment PIN_10 -to led_green[0]
set_location_assignment PIN_32 -to led_green[1]
set_location_assignment PIN_33 -to led_green[2]
set_location_assignment PIN_42 -to led_green[3]
set_location_assignment PIN_114 -to led_green[4]
set_location_assignment PIN_112 -to led_green[5]
set_location_assignment PIN_113 -to led_green[6]

# ==================== LED RGB ====================
set_location_assignment PIN_43 -to led_rgb_r
set_location_assignment PIN_49 -to led_rgb_g
set_location_assignment PIN_44 -to led_rgb_b

# ==================== DISPLAYS 7-SEGMENTOS (21 PINES) ====================
# Display 1 (Unidades de Frecuencia)
set_location_assignment PIN_142 -to seg_display[0]
set_location_assignment PIN_141 -to seg_display[1]
set_location_assignment PIN_135 -to seg_display[2]
set_location_assignment PIN_137 -to seg_display[3]
set_location_assignment PIN_136 -to seg_display[4]
set_location_assignment PIN_143 -to seg_display[5]
set_location_assignment PIN_144 -to seg_display[6]

# Display 2 (Decenas de Frecuencia)
set_location_assignment PIN_72  -to seg_display[7]
set_location_assignment PIN_71  -to seg_display[8]
set_location_assignment PIN_69  -to seg_display[9]
set_location_assignment PIN_68  -to seg_display[10]
set_location_assignment PIN_67  -to seg_display[11]
set_location_assignment PIN_132 -to seg_display[12]
set_location_assignment PIN_66  -to seg_display[13]

# Display 3 (Voltaje/Estado)
set_location_assignment PIN_105 -to seg_display[14]
set_location_assignment PIN_100 -to seg_display[15]
set_location_assignment PIN_99  -to seg_display[16]
set_location_assignment PIN_101 -to seg_display[17]
set_location_assignment PIN_103 -to seg_display[18]
set_location_assignment PIN_111 -to seg_display[19]
set_location_assignment PIN_119 -to seg_display[20]

# ==================== MÓDULOS MITSUBISHI (PWM) ====================
# Asignados a los primeros pines del conector de expansión IO_EXT
set_location_assignment PIN_51 -to pwm_u_high
set_location_assignment PIN_52 -to pwm_u_low
set_location_assignment PIN_53 -to pwm_v_high
set_location_assignment PIN_54 -to pwm_v_low
set_location_assignment PIN_55 -to pwm_w_high
set_location_assignment PIN_58 -to pwm_w_low

# Guardar los cambios
export_assignments

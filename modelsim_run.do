# Script TCL para ModelSim
puts "=== DIRECTORIO ACTIVO: [pwd] ==="
puts "=== Verificando archivos VHDL... ==="
foreach f {vvvf_inverter_pkg.vhdl vvvf_inverter.vhdl cycloflex_ft1248_trx.vhdl vvvf_cycloflex_top.vhdl vvvf_cycloflex_tb.vhdl} {
    if {[file exists $f]} { puts "  OK: $f" } else { puts "  FALTA: $f  <-- ERROR DE RUTA" }
}

# Limpieza robusta: vdel libera locks del OS antes de borrar
quietly catch {quit -sim}
quietly catch {vdel -lib work -all}
vlib work
vmap work work

vcom -93 vvvf_inverter_pkg.vhdl
vcom -93 vvvf_inverter.vhdl
vcom -93 cycloflex_ft1248_trx.vhdl
vcom -93 vvvf_cycloflex_top.vhdl
vcom -93 vvvf_cycloflex_tb.vhdl

vsim -t 1ps work.vvvf_cycloflex_tb

add wave -noupdate -divider "Control"
add wave -noupdate /vvvf_cycloflex_tb/clk_50
add wave -noupdate /vvvf_cycloflex_tb/btn_1
add wave -noupdate /vvvf_cycloflex_tb/btn_2

add wave -noupdate -divider "USB FT1248"
add wave -noupdate /vvvf_cycloflex_tb/ft_ss_n
add wave -noupdate /vvvf_cycloflex_tb/ft_sclk
add wave -noupdate /vvvf_cycloflex_tb/ft_miso
add wave -noupdate /vvvf_cycloflex_tb/ft_miosio
add wave -noupdate -radix hexadecimal /vvvf_cycloflex_tb/dut/usb_trx_inst/rx_data
add wave -noupdate -radix hexadecimal /vvvf_cycloflex_tb/dut/usb_trx_inst/tx_data
add wave -noupdate /vvvf_cycloflex_tb/dut/usb_trx_inst/state

add wave -noupdate -divider "PWM Fase U"
add wave -noupdate /vvvf_cycloflex_tb/pwm_u_high
add wave -noupdate /vvvf_cycloflex_tb/pwm_u_low

add wave -noupdate -divider "PWM Fase V"
add wave -noupdate /vvvf_cycloflex_tb/pwm_v_high
add wave -noupdate /vvvf_cycloflex_tb/pwm_v_low

add wave -noupdate -divider "PWM Fase W"
add wave -noupdate /vvvf_cycloflex_tb/pwm_w_high
add wave -noupdate /vvvf_cycloflex_tb/pwm_w_low

add wave -noupdate -divider "Internals"
add wave -noupdate /vvvf_cycloflex_tb/dut/vvvf_inst/current_carrier_period
add wave -noupdate /vvvf_cycloflex_tb/dut/freq_ref_sig
add wave -noupdate /vvvf_cycloflex_tb/dut/voltage_ref_sig

run 500ms
wave zoom full

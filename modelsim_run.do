# Script TCL para ModelSim (Actualizado U,V,W)
set project_path [pwd]
if {[file exists work]} { file delete -force work }
vlib work
vmap work work

vcom -93 vvvf_inverter_pkg.vhdl
vcom -93 vvvf_inverter.vhdl
vcom -93 vvvf_cycloflex_top.vhdl
vcom -93 vvvf_cycloflex_tb.vhdl

vsim -t 1ps work.vvvf_cycloflex_tb

add wave -noupdate -divider "Control"
add wave -noupdate /vvvf_cycloflex_tb/clk_50
add wave -noupdate /vvvf_cycloflex_tb/btn_1
add wave -noupdate /vvvf_cycloflex_tb/btn_2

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

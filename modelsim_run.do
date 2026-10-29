# =============================================================================
# modelsim_run.do — compila y simula el sistema completo en ModelSim / Questa
#
#   vsim -do modelsim_run.do                    (GUI, con formas de onda)
#   vsim -c -do "do modelsim_run.do; quit -f"   (consola, sólo resultado)
#
# Para otro testbench:  do modelsim_run.do tb_vvvf_inverter
#   (tb_vvvf_inverter, tb_ft1248_trx, tb_vvvf_pattern, vvvf_cycloflex_tb)
# =============================================================================
quietly set tb vvvf_cycloflex_tb
if {$argc >= 1} { quietly set tb $1 }

if {[file exists work]} { vdel -lib work -all }
vlib work
vmap work work

# RTL (VHDL-93, igual que en Quartus)
vcom -93 -quiet vvvf_inverter_pkg.vhdl
vcom -93 -quiet vvvf_deadtime.vhdl
vcom -93 -quiet vvvf_pattern.vhdl
vcom -93 -quiet vvvf_inverter.vhdl
vcom -93 -quiet cycloflex_ft1248_trx.vhdl
vcom -93 -quiet cycloflex_button.vhdl
vcom -93 -quiet vvvf_cycloflex_top.vhdl

# Testbenches (VHDL-2008)
vcom -2008 -quiet tb/ft220x_model.vhdl
vcom -2008 -quiet tb/tb_vvvf_pattern.vhdl
vcom -2008 -quiet tb/tb_vvvf_inverter.vhdl
vcom -2008 -quiet tb/tb_ft1248_trx.vhdl
vcom -2008 -quiet vvvf_cycloflex_tb.vhdl

vsim -t 1ns -quiet work.$tb

if {![batch_mode]} {
    if {$tb eq "vvvf_cycloflex_tb"} {
        add wave -divider "Entradas"
        add wave clk_50 btn_1 btn_2
        add wave -divider "Consignas"
        add wave -radix unsigned /vvvf_cycloflex_tb/dut/freq_target
        add wave -radix unsigned -format analog-step -height 60 -max 900 /vvvf_cycloflex_tb/dut/freq_actual
        add wave -radix unsigned /vvvf_cycloflex_tb/dut/voltage_ref
        add wave /vvvf_cycloflex_tb/dut/drive_state /vvvf_cycloflex_tb/dut/usb_active
        add wave -radix unsigned /vvvf_cycloflex_tb/dut/sync_n /vvvf_cycloflex_tb/dut/carrier_hz
        add wave -divider "PWM"
        add wave pwm_u_high pwm_u_low pwm_v_high pwm_v_low pwm_w_high pwm_w_low
        add wave -divider "USB FT1248"
        add wave ft_ss_n ft_sclk ft_miso ft_miosio
        add wave -radix hex /vvvf_cycloflex_tb/dut/usb_rx_data /vvvf_cycloflex_tb/dut/usb_rx_valid
        add wave -radix hex dev_byte dev_strobe telem_freq
        add wave -divider "Indicadores"
        add wave led_green led_rgb_r led_rgb_g led_rgb_b seg_display seg_dp
    } elseif {$tb eq "tb_vvvf_inverter"} {
        add wave clk reset enable
        add wave -radix unsigned freq_ref voltage_ref sync_n carrier_hz
        add wave -radix unsigned -format analog-step -height 60 -max 65535 /tb_vvvf_inverter/dut/tri
        add wave -radix unsigned /tb_vvvf_inverter/dut/thr_u /tb_vvvf_inverter/dut/thr_v /tb_vvvf_inverter/dut/thr_w
        add wave uh ul vh vl wh wl phase_sync pwm_freq_out
    } else {
        add wave -r /*
    }
}

run -all

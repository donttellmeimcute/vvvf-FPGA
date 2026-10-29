# =============================================================================
# Crea (o recrea) el proyecto Quartus del inversor VVVF para la CycloFlex.
#
#   cd vvvf-FPGA
#   quartus_sh -t quartus/create_project.tcl          # crear proyecto
#   quartus_sh --flow compile quartus/vvvf_cycloflex  # sintetizar -> output_files/*.sof
#
# Probado con Quartus Prime Lite 18.1+ (familia Cyclone 10 LP).
# =============================================================================
package require ::quartus::project

set script_dir [file dirname [file normalize [info script]]]
set root_dir   [file dirname $script_dir]
set project    vvvf_cycloflex

cd $script_dir
if {[project_exists $project]} {
    project_open -revision $project $project
} else {
    project_new -revision $project $project
}

set_global_assignment -name FAMILY "Cyclone 10 LP"
set_global_assignment -name DEVICE 10CL016YE144C8G
set_global_assignment -name TOP_LEVEL_ENTITY vvvf_cycloflex_top
set_global_assignment -name VHDL_INPUT_VERSION VHDL_1993
set_global_assignment -name PROJECT_OUTPUT_DIRECTORY output_files
set_global_assignment -name MIN_CORE_JUNCTION_TEMP 0
set_global_assignment -name MAX_CORE_JUNCTION_TEMP 85
set_global_assignment -name ERROR_CHECK_FREQUENCY_DIVISOR 1
set_global_assignment -name RESERVE_ALL_UNUSED_PINS_WEAK_PULLUP "AS INPUT TRI-STATED"

# Fuentes en orden de dependencia
foreach f {
    vvvf_inverter_pkg.vhdl
    vvvf_deadtime.vhdl
    vvvf_pattern.vhdl
    vvvf_inverter.vhdl
    cycloflex_ft1248_trx.vhdl
    cycloflex_button.vhdl
    vvvf_cycloflex_top.vhdl
} {
    set_global_assignment -name VHDL_FILE [file join $root_dir $f]
}
set_global_assignment -name SDC_FILE [file join $root_dir vvvf_cycloflex.sdc]

source [file join $root_dir cycloflex_pins.tcl]

export_assignments
project_close
puts "Proyecto creado en [file join $script_dir $project.qpf]"

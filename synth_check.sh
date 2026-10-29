#!/usr/bin/env bash
# =============================================================================
# synth_check.sh — comprobación rápida de sintetizabilidad con Yosys + GHDL.
# No sustituye a Quartus: verifica que el RTL (VHDL-93) elabora para síntesis,
# que no se infieren latches y muestra un conteo genérico de LUT4/FF.
#   sudo apt install yosys yosys-plugin-ghdl ghdl
# =============================================================================
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

PREFIX=""
for d in /usr/lib/ghdl/mcode/vhdl /usr/lib/ghdl/llvm/vhdl /usr/lib/ghdl/gcc/vhdl /usr/local/lib/ghdl; do
    if [[ -d "$d/std" || -d "$d/ieee" ]]; then PREFIX="--PREFIX=$d"; break; fi
done

SRC="vvvf_inverter_pkg.vhdl vvvf_deadtime.vhdl vvvf_pattern.vhdl vvvf_inverter.vhdl \
     cycloflex_ft1248_trx.vhdl cycloflex_button.vhdl vvvf_cycloflex_top.vhdl"

mkdir -p sim/build
yosys -m ghdl -p "
    ghdl $PREFIX --std=93c $SRC -e vvvf_cycloflex_top;
    synth -top vvvf_cycloflex_top -flatten -run begin:fine;
    select -assert-none t:\$dlatch t:\$adlatch t:\$dlatchsr;
    memory -nomap; opt; techmap; opt -fast; abc -lut 4; opt_clean;
    select -assert-none t:\$_DLATCH*;
    tee -o sim/build/synth_stat.txt stat
" > sim/build/synth.log 2>&1 || { tail -n 30 sim/build/synth.log; echo "SYNTH CHECK FAILED"; exit 1; }

grep -E "Number of cells|\\\$lut|DFF" sim/build/synth_stat.txt
echo "SYNTH CHECK PASSED (sin latches)"

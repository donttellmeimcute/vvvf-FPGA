#!/usr/bin/env bash
# Compila y ejecuta en consola el testbench indicado con ModelSim / Questa.
#   ./compile_modelsim.sh                     # vvvf_cycloflex_tb
#   ./compile_modelsim.sh tb_vvvf_inverter
# Para ver las formas de onda use la GUI:  vsim -do modelsim_run.do
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
command -v vsim >/dev/null || { echo "ERROR: vsim no está en el PATH" >&2; exit 2; }
tb="${1:-vvvf_cycloflex_tb}"
vsim -c -do "do modelsim_run.do $tb; quit -f" | tee modelsim.log
grep -q "ALL TESTS PASSED" modelsim.log

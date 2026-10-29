#!/usr/bin/env bash
# =============================================================================
# run_tests.sh — compila el diseño y ejecuta todos los testbenches con GHDL.
#
#   ./run_tests.sh            # todas las pruebas
#   ./run_tests.sh inverter   # sólo las que contengan "inverter" en su nombre
#   WAVES=1 ./run_tests.sh    # además guarda sim/build/<tb>.ghw (abrir con GTKWave)
#
# Sale con código distinto de 0 si alguna prueba falla.
# Usa ghdl-llvm/ghdl-gcc si están disponibles (mucho más rápidos que mcode).
# =============================================================================
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD="$ROOT/sim/build"
FILTER="${1:-}"

# Elegir el backend más rápido que realmente funcione (algunos paquetes de
# ghdl-llvm se instalan sin su libLLVM y fallan al analizar)
ghdl_works() {
    local tmp
    tmp="$(mktemp -d)"
    printf 'entity probe is end;\narchitecture a of probe is begin end;\n' > "$tmp/probe.vhdl"
    (cd "$tmp" && "$1" -a "$tmp/probe.vhdl") >/dev/null 2>&1
    local rc=$?
    rm -rf "$tmp"
    return $rc
}
GHDL="${GHDL:-}"
if [[ -z "$GHDL" ]]; then
    for g in ghdl-llvm ghdl-gcc ghdl; do
        if command -v "$g" >/dev/null 2>&1 && ghdl_works "$g"; then
            GHDL="$g"
            break
        fi
    done
fi
[[ -n "$GHDL" ]] || { echo "ERROR: GHDL no encontrado (apt install ghdl)" >&2; exit 2; }

# Orden de compilación: dependencias primero
RTL=(
    vvvf_inverter_pkg.vhdl
    vvvf_deadtime.vhdl
    vvvf_pattern.vhdl
    vvvf_inverter.vhdl
    cycloflex_ft1248_trx.vhdl
    cycloflex_button.vhdl
    vvvf_cycloflex_top.vhdl
)
TB=(
    tb/ft220x_model.vhdl
    tb/tb_vvvf_pattern.vhdl
    tb/tb_vvvf_inverter.vhdl
    tb/tb_ft1248_trx.vhdl
    vvvf_cycloflex_tb.vhdl
)
TESTS=(tb_vvvf_pattern tb_ft1248_trx tb_vvvf_inverter vvvf_cycloflex_tb)

mkdir -p "$BUILD"
cd "$BUILD"
rm -f ./*.cf

echo "== $GHDL: comprobando el RTL en VHDL-93 (lo que acepta Quartus Lite)"
mkdir -p vhdl93
for f in "${RTL[@]}"; do
    "$GHDL" -a --std=93c --workdir=vhdl93 "$ROOT/$f"
done
"$GHDL" -e --std=93c --workdir=vhdl93 vvvf_cycloflex_top >/dev/null
rm -f vvvf_cycloflex_top    # el ejecutable del top no se usa

echo "== $GHDL: compilando RTL + testbenches (VHDL-2008)"
for f in "${RTL[@]}" "${TB[@]}"; do
    "$GHDL" -a --std=08 -O2 "$ROOT/$f"
done

pass=0
fail=0
failed=()
for t in "${TESTS[@]}"; do
    [[ -z "$FILTER" || "$t" == *"$FILTER"* ]] || continue
    echo
    echo "== $t"
    "$GHDL" -e --std=08 -O2 "$t"
    run_opts=(--ieee-asserts=disable-at-0)
    [[ -n "${WAVES:-}" ]] && run_opts+=("--wave=$BUILD/$t.ghw")
    start=$(date +%s)
    if "$GHDL" -r --std=08 "$t" "${run_opts[@]}" > "$t.log" 2>&1 && grep -q "ALL TESTS PASSED" "$t.log"; then
        echo "   PASS ($(( $(date +%s) - start )) s)"
        pass=$((pass + 1))
    else
        sed "s|$ROOT/||g" "$t.log" | tail -n 15
        echo "   FAIL (log completo: sim/build/$t.log)"
        fail=$((fail + 1))
        failed+=("$t")
    fi
done

echo
echo "== Resultado: $pass pasaron, $fail fallaron ${failed[*]:-}"
[[ $fail -eq 0 ]]

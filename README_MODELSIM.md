# Simulación con ModelSim / Questa

## Inicio rápido

Desde la carpeta del proyecto:

```bash
vsim -do modelsim_run.do                       # GUI: compila, carga ondas y corre
./compile_modelsim.sh                          # consola: sólo el resultado (PASS/FAIL)
./compile_modelsim.sh tb_vvvf_inverter         # otro testbench
```

En la consola de ModelSim (por ejemplo, en Windows: *File > Change Directory* a la carpeta del proyecto):

```tcl
do modelsim_run.do                     ;# sistema completo
do modelsim_run.do tb_vvvf_inverter    ;# núcleo del inversor
do modelsim_run.do tb_ft1248_trx       ;# USB
do modelsim_run.do tb_vvvf_pattern     ;# perfiles de modulación
```

El script compila el RTL en VHDL-93 (igual que Quartus) y los testbenches en VHDL-2008, y ejecuta `run -all`: cada testbench se detiene solo y escribe `ALL TESTS PASSED` en el *Transcript* (o un `Failure` con la causa).

## Orden de compilación (manual)

```tcl
vlib work
vcom -93   vvvf_inverter_pkg.vhdl vvvf_deadtime.vhdl vvvf_pattern.vhdl vvvf_inverter.vhdl
vcom -93   cycloflex_ft1248_trx.vhdl cycloflex_button.vhdl vvvf_cycloflex_top.vhdl
vcom -2008 tb/ft220x_model.vhdl tb/tb_vvvf_pattern.vhdl tb/tb_vvvf_inverter.vhdl tb/tb_ft1248_trx.vhdl
vcom -2008 vvvf_cycloflex_tb.vhdl
vsim work.vvvf_cycloflex_tb
run -all
```

## Qué hace `vvvf_cycloflex_tb` (~60 ms simulados)

Usa genéricos de tiempo reducidos (antirrebote de 1 µs, rampa de 10 µs por 0.1 Hz, telemetría cada 100 µs) y un modelo del FT220X que hace de PC:

| Prueba | Estímulo | Comprobación |
|---|---|---|
| 1 Arranque | — | IGBTs apagados, display ` 0-` |
| 2 USB | `AA 64` | Telemetría = 30.0 Hz, control USB, conmutación, display `30C` |
| 3 USB | `AB 02 BC` | Estado `P` durante la rampa, 70.0 Hz, display `70C` |
| 4 Perfiles | `AC 01`, `AC 00` | 3 pulsos/ciclo (GTO) vs ~30 pulsos/10 ms (asíncrono) |
| 5 Parar | `AD` | Estado `b`, rampa a 0, IGBTs apagados |
| 6 Botones | SW1 ×3, SW1 mantenido, SW2 | 3 Hz, auto-repetición a 9 Hz, 8 Hz |
| 7 Emergencia | SW1+SW2 | IGBTs apagados, LED rojo, display ` 0E` |

Un proceso vigila en todo momento que ninguna rama tenga ambos IGBTs encendidos.

## Señales útiles en la ventana *Wave*

| Señal | Qué mirar |
|---|---|
| `dut/freq_target`, `dut/freq_actual` | Consigna y rampa (mostrada en formato analógico) |
| `dut/sync_n`, `dut/carrier_hz` | Modo de modulación activo |
| `pwm_*_high/low` | Nunca '1' a la vez en la misma fase; 4 µs entre flancos opuestos |
| `ft_ss_n`, `ft_sclk`, `ft_miosio` | Transacciones FT1248 de 17 ciclos de SCLK |
| `dev_byte`, `telem_freq` | Telemetría recibida por el "PC" |

En `tb_vvvf_inverter` se añaden `dut/tri` (portadora, formato analógico) y los umbrales `dut/thr_u/v/w`: se ve cómo los umbrales cambian sólo en los picos y valles (muestreo regular).

## Alternativa libre: GHDL + GTKWave

```bash
WAVES=1 ./run_tests.sh vvvf_cycloflex_tb
gtkwave sim/build/vvvf_cycloflex_tb.ghw
```

## Problemas frecuentes

| Síntoma | Causa / solución |
|---|---|
| `Library work not found` | Ejecutar desde la carpeta del proyecto (donde está `modelsim_run.do`) |
| Error de VHDL-2008 en `tb/*.vhdl` | Usar ModelSim 10.5+ o Questa; el RTL en sí es VHDL-93 |
| La simulación parece colgada | Es normal que tarde: son millones de ciclos de 20 ns; el *Transcript* muestra el avance por prueba |

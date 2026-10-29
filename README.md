# VVVF FPGA — Inversor trifásico para la CycloFlex

[![Simulación VHDL](https://github.com/donttellmeimcute/vvvf-FPGA/actions/workflows/simulation.yml/badge.svg)](https://github.com/donttellmeimcute/vvvf-FPGA/actions/workflows/simulation.yml)

Implementación en VHDL de un inversor **VVVF** (*Variable Voltage Variable Frequency*) para motores de inducción trifásicos, diseñada para la placa **CycloFlex** (Intel/Altera Cyclone 10 LP **10CL016**, oscilador de 50 MHz).

Recrea el comportamiento —y el sonido característico— de los inversores de tren: genera las seis señales de compuerta de un puente trifásico de IGBTs, con portadora **asíncrona** o **síncrona de N pulsos** según la velocidad, igual que los trenes reales al acelerar.

---

## Características

| | |
|---|---|
| **Fundamental** | 0 – 90 Hz, resolución de consigna 0.1 Hz (DDS de 30 bits, error < 0.05 Hz) |
| **Fases** | U, V, W a 120° exactos (desplazamiento en el acumulador de fase, no en la tabla) |
| **Modulación** | SPWM con **inyección de secuencia cero (SVPWM)**: +15.5 % de tensión útil |
| **Muestreo** | Regular (picos y valles de la portadora), como un DSP de inversor real |
| **Portadora** | Asíncrona (1.5–3.5 kHz u otra) o **síncrona N pulsos** (27P, 15P, 9P, 5P, 3P…) enganchada en fase |
| **Perfiles de sonido** | 4 perfiles seleccionables por USB (lineal NM-02/TS, GTO clásico, IGBT con sincronización, IGBT silencioso) |
| **Protección** | Tiempo muerto de 4 µs, pulso mínimo de compuerta, sin *shoot-through* (verificado en simulación ciclo a ciclo) |
| **Control** | Botones con antirrebote y auto-repetición, **paro de emergencia**, rampa de aceleración limitada, curva V/f con refuerzo de arranque |
| **USB** | Maestro FT1248 para el FT220X (puerto serie virtual en el PC): comandos y telemetría a 1 kHz |
| **Indicadores** | 8 LEDs, LED RGB, 3 displays de 7 segmentos (frecuencia y estado) |
| **Verificación** | 4 testbenches auto-verificables + CI en GitHub Actions |

---

## Arquitectura

```
 Botones ──► cycloflex_button ─┐
                               ├─► consigna ─► rampa ─► f_real ──┬─► curva V/f ──► voltage_ref
 USB-C ◄──► cycloflex_ft1248 ──┘   (target)  (5 Hz/s)            │
 (FT220X)        ▲                                               ├─► vvvf_pattern ──► sync_n / carrier_hz
                 └── telemetría [FF, f, fase] a 1 kHz            │      (perfil 0..3)
                                                                 ▼
          ┌───────────────────────────── vvvf_inverter ─────────────────────────────┐
          │ DDS θ (30 bits) ──► θ, θ-120°, θ+120°                                     │
          │                         │  en cada pico/valle de la portadora:            │
          │                         ▼                                                 │
          │         ROM seno 1024×12 ─► × amplitud ─► inyección SVPWM ─► umbrales     │
          │                                                               │           │
          │ portadora triangular 16 bits ──────────────► comparador ◄─────┘           │
          │  (asíncrona: DDS propio | síncrona: N·θ)          │                       │
          │                                     3 × vvvf_deadtime (4 µs, pulso mín.)  │
          └────────────────────────────────────────────────────┼──────────────────────┘
                                                               ▼
                                            pwm_{u,v,w}_{high,low} ─► drivers ─► 6 IGBTs ─► motor
```

| Archivo | Descripción |
|---|---|
| `vvvf_inverter_pkg.vhdl` | Constantes, tabla seno generada en elaboración, escalas DDS |
| `vvvf_inverter.vhdl` | Núcleo: DDS, portadora asíncrona/síncrona, muestreo regular, SVPWM, comparador |
| `vvvf_deadtime.vhdl` | Tiempo muerto y pulso mínimo de una rama (instanciado 3 veces) |
| `vvvf_pattern.vhdl` | Perfiles de modulación (qué portadora usar a cada velocidad, con histéresis) |
| `cycloflex_ft1248_trx.vhdl` | Maestro FT1248 1-bit para el FT220X (USB) |
| `cycloflex_button.vhdl` | Sincronizador, antirrebote y auto-repetición de botón |
| `vvvf_cycloflex_top.vhdl` | Top-level: consignas, rampa, V/f, protocolo USB, LEDs y displays |
| `vvvf_cycloflex_tb.vhdl` | Testbench del sistema completo |
| `tb/` | Testbenches unitarios y modelo de comportamiento del FT220X |
| `cycloflex_pins.tcl` / `vvvf_cycloflex.sdc` | Pines (todos los periféricos) y restricciones de tiempo |
| `quartus/create_project.tcl` | Crea el proyecto Quartus listo para compilar |
| `tools/vvvf_control.py` | Control y telemetría desde el PC |
| `run_tests.sh` / `synth_check.sh` | Pruebas con GHDL / comprobación de síntesis con Yosys |
| `modelsim_run.do` / `compile_modelsim.sh` | Simulación con ModelSim / Questa |

---

## Uso en la placa

### Botones
| Acción | Efecto |
|---|---|
| **SW1** | +1 Hz (mantener: auto-repetición a 10 pasos/s tras 0.5 s) |
| **SW2** | −1 Hz (ídem) |
| **SW1 + SW2** | **Paro de emergencia**: IGBTs apagados y frecuencia a 0 al instante, mientras se mantengan presionados |

La frecuencia real sigue a la consigna con una rampa de **5 Hz/s** (`G_RAMP_HZ_PER_S`), así que cada pulsación produce el barrido de sonido típico de un tren acelerando. Con consigna y frecuencia en 0 los seis IGBTs se apagan (motor en rueda libre).

### Indicadores
| Indicador | Significado |
|---|---|
| `led_green[0]` | Inversor habilitado |
| `led_green[1]` | Semiciclo positivo de la fase U (parpadea a la frecuencia del motor) |
| `led_green[2]` | Transmisión USB en curso |
| `led_green[3]` | El PC tiene el control |
| `led_green[7:4]` | Barra de velocidad (>0, 22.5, 45, 67.5 Hz) |
| RGB rojo / verde / azul | Paro o reset / byte USB recibido / telemetría enviada |
| Display 2 · Display 1 | Frecuencia en Hz (decenas · unidades) |
| Display 3 | `P` acelera, `b` frena, `C` crucero, `-` parado, `E` emergencia; punto = control USB |

### USB (puerto serie virtual)
El FT220X aparece en el PC como `COMx` / `/dev/ttyUSBx` con el driver VCP de FTDI (la velocidad configurada en el PC es irrelevante).

| PC → FPGA | Significado |
|---|---|
| `AA nn` | Frecuencia = `nn` × 0.3 Hz (formato original, compatible) |
| `AB hh ll` | Frecuencia = `hhll` × 0.1 Hz (0–900) |
| `AC pp` | Perfil de modulación 0–3 |
| `AD` | Parar (rampa a 0 Hz) |

Mientras lleguen comandos válidos los botones se ignoran; tras **500 ms** sin comandos vuelven a mandar. Un comando incompleto se descarta a los 50 ms.

**Telemetría FPGA → PC** a 1 kHz: `FF ff pp`, con `ff` = f[0.1 Hz]·73/256 (0–254) y `pp` = fase de U (0–254).

```bash
pip install pyserial
python tools/vvvf_control.py --list                     # ver puertos y perfiles
python tools/vvvf_control.py -p COM5 profile 1          # perfil GTO
python tools/vvvf_control.py -p COM5 ramp 0 80 --rate 3 # rampa 0→80 Hz a 3 Hz/s
python tools/vvvf_control.py -p COM5 monitor            # telemetría en vivo
```

### Perfiles de modulación
| Perfil | Comportamiento |
|---|---|
| **0** Lineal NM-02/TS | Asíncrono, portadora 1.5 kHz → 3.5 kHz proporcional a la frecuencia (diseño original) |
| **1** GTO clásico | Async 400 Hz → 27P (10 Hz) → 15P (20 Hz) → 9P (30 Hz) → 5P (40 Hz) → 3P (55 Hz) |
| **2** IGBT con sincronización | Async 1 kHz → 9P (38 Hz) → 5P (50 Hz) → 3P (62 Hz) |
| **3** IGBT silencioso | Async fijo 2 kHz |

Los cambios de modo tienen 1 Hz de histéresis al desacelerar. Las tablas están en `vvvf_pattern.vhdl` y son fáciles de editar para imitar otro tren.

---

## Simulación

Todas las pruebas son auto-verificables (terminan con `ALL TESTS PASSED` o fallan):

| Testbench | Qué verifica |
|---|---|
| `tb_vvvf_inverter` | Sin *shoot-through* y tiempo muerto ≥ 4 µs en cada ciclo; periodo de la fundamental; amplitud de la fundamental de cada rama por análisis de Fourier; desfase de 120°; frecuencia de portadora; N pulsos por ciclo en modo síncrono; apagado por `enable` |
| `tb_ft1248_trx` | Contra un modelo del FT220X que comprueba el protocolo: lectura, escritura, tráfico simultáneo, buffer lleno, NAK con reintento, hold time |
| `tb_vvvf_pattern` | Fronteras de los perfiles e histéresis |
| `vvvf_cycloflex_tb` | Sistema completo: comandos USB, telemetría, displays, perfiles, botones, auto-repetición, paro de emergencia |

**GHDL** (Linux/macOS/WSL; ~1–3 min):
```bash
sudo apt install ghdl        # o ghdl-llvm, más rápido
./run_tests.sh               # todas
./run_tests.sh inverter      # sólo una
WAVES=1 ./run_tests.sh       # además guarda sim/build/*.ghw para GTKWave
```

**ModelSim / Questa**: `vsim -do modelsim_run.do` (con formas de onda) o `./compile_modelsim.sh`. Ver [README_MODELSIM.md](README_MODELSIM.md).

Cada *push* ejecuta las pruebas en GitHub Actions (`.github/workflows/simulation.yml`), junto con `./synth_check.sh`: una síntesis de comprobación con Yosys + GHDL que verifica que el RTL es sintetizable y no infiere latches.

---

## Síntesis (Quartus Prime Lite)

```bash
quartus_sh -t quartus/create_project.tcl            # crea quartus/vvvf_cycloflex.qpf
quartus_sh --flow compile quartus/vvvf_cycloflex    # genera quartus/output_files/vvvf_cycloflex.sof
```
O abre `quartus/vvvf_cycloflex.qpf` en la GUI después del primer comando. El proyecto ya incluye dispositivo (`10CL016YE144C8G`), fuentes, pines y restricciones de tiempo. La placa no trae programador: usa un USB-Blaster en el conector JTAG.

---

## ⚠️ Antes de conectar potencia

Este diseño genera señales de compuerta, pero la seguridad del puente depende también del hardware:

* **Resistencias de pull-down** (≈4.7 kΩ) en las seis entradas del driver: durante la configuración de la FPGA los pines quedan en alta impedancia con pull-up débil.
* Usa drivers de compuerta con **aislamiento** y, si es posible, con su propio interbloqueo y tiempo muerto.
* Ajusta `DEADTIME_NS` (`vvvf_inverter_pkg.vhdl`) al tiempo de conmutación de tus IGBTs/MOSFETs.
* Prueba primero con el bus de CD a baja tensión y limitación de corriente.
* El paro de emergencia por botones es una ayuda, **no** sustituye un paro de emergencia de hardware.

---

## Parámetros principales

| Parámetro | Dónde | Valor |
|---|---|---|
| Reloj | `CLK_FREQ` | 50 MHz |
| Frecuencia máxima | `MAX_FREQ_REF` | 900 (90.0 Hz) |
| Tiempo muerto | `DEADTIME_NS` | 4000 ns |
| Portadora perfil 0 | `PWM_FREQ_MIN` / `PWM_FREQ_MAX` | 1500 / 3500 Hz |
| Rampa | `G_RAMP_HZ_PER_S` | 5 Hz/s |
| Curva V/f | `G_VF_OFFSET` + `G_VF_SLOPE`·f | 400 + 4·f[0.1 Hz] (máx. 4095) |
| SVPWM | `G_SVPWM` | activado |
| Perfil inicial | `G_DEFAULT_PROFILE` | 0 |

Más detalles en **[TECHNICAL_SPECS.md](TECHNICAL_SPECS.md)**.

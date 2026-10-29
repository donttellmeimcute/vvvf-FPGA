# Especificaciones técnicas — VVVF CycloFlex

## 1. Referencias de entrada del núcleo (`vvvf_inverter`)

| Puerto | Bits | Unidad |
|---|---|---|
| `freq_ref` | 10 | 0.1 Hz por LSB (900 = 90.0 Hz) |
| `voltage_ref` | 12 | índice de modulación: 4095 = 1.0 (×1.1547 con SVPWM) |
| `sync_n` | 7 | 0 = portadora asíncrona; N = N pulsos por ciclo |
| `carrier_hz` | 13 | Hz de la portadora asíncrona |
| `enable` | 1 | '0' apaga los 6 IGBTs |

## 2. Síntesis digital directa (DDS)

Acumulador de fase de **30 bits** a 50 MHz:

```
inc   = round(freq_ref · 562950 / 2^18)          ( = f · 2^30 / 50 MHz )
θ    += inc                                       (mod 2^30, cada ciclo)
f_out = inc · 50 MHz / 2^30                       resolución 0.047 Hz
```

| freq_ref | f pedida | inc | f real |
|---|---|---|---|
| 50 | 5.0 Hz | 107 | 4.98 Hz |
| 500 | 50.0 Hz | 1074 | 50.01 Hz |
| 900 | 90.0 Hz | 1933 | 90.01 Hz |

*(La versión anterior usaba `freq_ref·537 >> 10` sobre 28 bits: 900 → 87.7 Hz.)*

Las fases V y W se obtienen sumando ∓round(2^30/3) al acumulador, por lo que el desfase es 120° con error < 10⁻⁶ grados (antes: desplazamientos de 85/170 sobre 256 puntos = 119.5°/239.1°).

La tabla seno tiene **1024 puntos × 12 bits con signo** (±2047), generada en elaboración con `math_real` y leída de forma síncrona (Quartus la coloca en bloques M9K).

## 3. Portadora

Triangular de 16 bits derivada de un acumulador de fase de portadora `φc`:

```
tri = φc[28:13]            si φc < 2^29   (subida)
tri = 65535 − φc[28:13]    si φc ≥ 2^29   (bajada)
```

* **Asíncrona**: `φc += round(carrier_hz · 87961 / 2^12)` (= f_c·2^30/50 MHz).
* **Síncrona N pulsos**: `φc = N·θ + 2^28`, mantenido exacto incrementándolo con `N·inc` en el mismo ciclo que θ y re-enganchado (una multiplicación) cuando cambia N. El desfase de ¼ de portadora alinea picos/valles con θ = 90°, dando simetría de cuarto de onda (sin armónicos pares). Con N múltiplo de 3, las tres fases ven el mismo patrón desplazado 120°.

`pwm_freq_out` es una onda cuadrada a la frecuencia de portadora.

> Corrección respecto a la versión anterior: el contador triangular contaba `33333` ciclos por **semiperiodo**, así que la portadora real era la mitad de la documentada (750–1730 Hz en lugar de 1.5–3.5 kHz). Ahora la frecuencia es la especificada.

## 4. Modulación

En cada **pico y valle** de la portadora (muestreo regular asimétrico) un secuenciador de 5 ciclos, con una ROM y un multiplicador compartidos, calcula:

```
d_x  = seno(θ_x) · A / 256                     A = voltage_ref · 4729/4096 (SVPWM) o voltage_ref
off  = (max(d_u,d_v,d_w) + min(d_u,d_v,d_w)) / 2       (inyección de secuencia cero, sólo SVPWM)
thr_x = 32768 + d_x − off                     saturado a 0 / 65536 cerca de los extremos
alto_x = '1' cuando tri < thr_x
```

* La modulación está **centrada** en 50 %: con tensión 0 las tres ramas conmutan al 50 % (tensión de línea nula), en vez de dejar todos los IGBTs bajos encendidos con un modo común variable.
* La inyección min-max equivale a SVPWM: con `voltage_ref` = 4095 la amplitud de la fundamental de fase es 0.577·Vdc (máximo lineal), un 15.5 % más que la SPWM senoidal.
* Amplitud de la fundamental de cada rama (verificada por Fourier en simulación): `m/2 · Vdc`, con `m = voltage_ref/4095 · 1.1547`.

## 5. Tiempo muerto y pulso mínimo (`vvvf_deadtime`)

Máquina de 3 estados por rama (`DEAD`, `HIGH`, `LOW`):

* Al apagar un IGBT, ambos permanecen apagados **DEADTIME_CLKS = 200 ciclos (4 µs)** antes de encender el complementario.
* Un IGBT encendido permanece así al menos **MIN_PULSE_CLKS (4 µs)**: los pulsos más cortos que el tiempo de conmutación se alargan en vez de generar una conmutación incompleta.
* `enable = '0'` apaga ambos de inmediato; al re-habilitar se espera de nuevo el tiempo muerto.

## 6. Perfiles de modulación (`vvvf_pattern`)

| Perfil | Tramos (frecuencia → modo) |
|---|---|
| 0 | 0–90 Hz: async, f_c = 1500 + 2000·f/90 Hz |
| 1 | <10 Hz async 400 Hz · 10–20 Hz 27P · 20–30 Hz 15P · 30–40 Hz 9P · 40–55 Hz 5P · ≥55 Hz 3P |
| 2 | <38 Hz async 1 kHz · 38–50 Hz 9P · 50–62 Hz 5P · ≥62 Hz 3P |
| 3 | async fijo 2 kHz |

Subir de tramo ocurre al cruzar la frontera; bajar requiere 1 Hz por debajo (histéresis).

**Sonido**: en modo asíncrono se escucha la portadora (tono fijo o que sube con la velocidad). En modo síncrono la portadora es N·f, así que el tono sube con la velocidad y "salta" hacia abajo en cada cambio de N — el característico escalonado de los trenes GTO.

## 7. Control (`vvvf_cycloflex_top`)

* **Rampa**: la frecuencia real avanza 0.1 Hz cada `50 MHz / (10·G_RAMP_HZ_PER_S)` ciclos (5 Hz/s por defecto).
* **Curva V/f**: `voltage_ref = min(4095, 400 + 4·freq_ref)`; 0 a 0 Hz. Con SVPWM la tensión máxima se alcanza a 92 Hz.
* **Habilitación**: el inversor conmuta mientras la frecuencia real o la consigna sean distintas de 0.
* **Paro de emergencia**: ambos botones → `enable = '0'`, frecuencia a 0 sin rampa.
* **Reset de encendido**: 65 536 ciclos (1.3 ms).

## 8. USB — FT1248 1-bit (`cycloflex_ft1248_trx`)

Según DS_FT232H §4.6.2 y DS_FT221X §5 (CPOL = 0, CPHA = 1, MSB primero), SCLK = 1 MHz:

```
SS_n inactivo:  MISO = RXF# (0 = hay datos)   MIOSIO = TXE# (0 = hay espacio)
SS_n activo:    7 ciclos de comando (CMD3 x x CMD2 x CMD1 CMD0; write = 0, read = 1)
                1 ciclo de turnaround
                8 ciclos de datos B7..B0; MISO = ACK (0) / NAK (1)
Datos: se ponen en el flanco de subida y se muestrean en el de bajada.
```

* Lecturas y escrituras se alternan si ambas están pendientes.
* Un NAK aborta la transacción; un byte de escritura con NAK se reintenta.
* El maestro suelta MIOSIO medio periodo después del último muestreo (respeta el *hold* del FT220X) y antes de subir SS_n.
* Supone el FT220X en modo FT1248 con el estado de buffers visible durante la inactividad (opción de la MTP, configurable con FT_PROG) y bit order MSB primero. Si la placa tuviera esa opción desactivada, RXF#/TXE# se leerían siempre en '1' y no habría transferencias.

Capacidad: ~17 µs por byte → ~55 kB/s en cada sentido; la telemetría usa 3 kB/s.

## 9. Recursos

Comprobación de síntesis con **Yosys + GHDL** (`synth`, mapeo genérico a LUT de 4 entradas, sin bloques DSP ni M9K): **3 575 LUT4 y 719 flip-flops**, sin latches, con la tabla seno inferida como ROM 1024×12 y MIOSIO como buffer triestado. Es una cota superior: Quartus coloca la tabla seno en 2 bloques M9K y los multiplicadores en bloques DSP, así que el uso real de elementos lógicos será menor (el 10CL016 tiene 15 408). Para las cifras exactas y el análisis de tiempos compila con `quartus/create_project.tcl`.

Los caminos más largos (sumas de 30 bits, el producto N·inc de la portadora síncrona y el multiplicador 12×13 del secuenciador) deberían cumplir 50 MHz con margen; confírmalo en el reporte de TimeQuest tras compilar.

## 10. Sonido resultante (perfil 0)

```
Frecuencia
 3.5 kHz ┤                        ×××××××   ← portadora a 90 Hz
         │               ×××××××××
 2.5 kHz ┤        ×××××××                    ← portadora a 45 Hz
         │ ×××××××
 1.5 kHz ┤×                                  ← portadora a 0 Hz
         │
   90 Hz ┤                        ▓▓▓▓▓▓▓   ← fundamental
         │        ▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓
    0    └──────────────────────────────────► tiempo (aceleración a 5 Hz/s)
```

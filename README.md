# VVVF FPGA — Inversor Trifásico para FPGA

Implementación en VHDL de un inversor **VVVF** (Variable Voltage Variable Frequency / Voltaje Variable Frecuencia Variable) para control de motores AC trifásicos, diseñado para la plataforma **CycloFlex FPGA** a 50 MHz.

El proyecto recrea el comportamiento y el sonido característico de los inversores IGBT utilizados en trenes metropolitanos (serie NM-02/TS), generando las seis señales PWM necesarias para manejar un puente trifásico completo.

---

## ¿Para qué sirve?

| Aplicación | Descripción |
|-----------|-------------|
| **Educación** | Aprender diseño digital con VHDL, modulación PWM sinusoidal y control de motores |
| **Simulación** | Reproducir el sonido de propulsión de trenes VVVF antes de construir hardware real |
| **Prototipado** | Base para un controlador de motor AC real con FPGA CycloFlex |
| **Investigación** | Estudiar el esquema V/f, DDS y generación de dead-time en lógica digital |

---

## ¿Qué hace?

- Genera **3 señales PWM sinusoidales** desfasadas 120° (fases U, V, W) con sus complementarias (6 señales en total) para controlar un puente inversor de 6 IGBTs.
- Implementa una **curva V/f** (Voltaje/Frecuencia): el voltaje se escala automáticamente con la frecuencia para un control realista del motor.
- La frecuencia fundamental va de **0 a ~90 Hz** y la portadora PWM varía de **1,5 kHz a 3,5 kHz** conforme el tren acelera.
- Incluye **dead-time de 4 µs** para evitar cortocircuitos en los IGBTs.
- Acepta control por **botones físicos** (acelerar / desacelerar) y por **USB** (protocolo FT1248).
- Expone **LEDs de estado** (7 verdes + RGB) para retroalimentación visual en tiempo real.

---

## Arquitectura

```
Botones / USB
     │
     ▼
┌─────────────┐     frecuencia_ref
│ Controlador │──────────────────────────────────┐
│   V / f     │     voltage_ref                  │
└─────────────┘──────────────────┐               │
                                 │               │
                                 ▼               ▼
                        ┌─────────────────────────────┐
                        │       vvvf_inverter          │
                        │                             │
                        │  DDS → Acumulador de fase   │
                        │         ↓                   │
                        │  LUT Seno (256 puntos)      │
                        │  Fases U, V, W (120°)       │
                        │         ↓                   │
                        │  Seno × Voltaje (pipeline)  │
                        │         ↓                   │
                        │  Generador de Portadora     │
                        │  Triangular (1,5–3,5 kHz)   │
                        │         ↓                   │
                        │  Comparador PWM             │
                        │         ↓                   │
                        │  Dead-time (4 µs)           │
                        └─────────────────────────────┘
                                 │
                    ┌────────────┼────────────┐
                    ▼            ▼            ▼
               pwm_u_h/l    pwm_v_h/l    pwm_w_h/l
               (Fase U)     (Fase V)     (Fase W)
                    └────────────┼────────────┘
                                 ▼
                       Puente Trifásico (6 IGBTs)
                                 ▼
                          Motor AC Trifásico
```

### Módulos principales

| Archivo | Módulo | Descripción |
|--------|--------|-------------|
| `vvvf_inverter_pkg.vhdl` | Paquete | Constantes globales y tabla seno de 256 puntos |
| `vvvf_inverter.vhdl` | Motor central | DDS, modulación PWM, portadora triangular, dead-time |
| `vvvf_cycloflex_top.vhdl` | Top-level | Controlador V/f, botones, USB FT1248, LEDs |
| `vvvf_cycloflex_tb.vhdl` | Testbench | Entorno de simulación con tests automáticos |
| `cycloflex_ft1248_trx.vhdl` | USB | Transceptor FT1248 para comunicación serie |

---

## ¿Cómo funciona?

### 1. Síntesis Digital Directa (DDS)

La frecuencia fundamental se genera con un **acumulador de fase** de 28 bits:

```
incremento = (freq_ref × 537) >> 10
acumulador += incremento  (en cada ciclo de 50 MHz)
índice_seno = acumulador[27:20]  (8 bits → 256 puntos)
f_fundamental = (incremento × 50 MHz) / 2²⁸
```

Los tres valores de seno se obtienen con desplazamientos de índice de **85** y **171** puntos (≈ 120° y 240°) sobre la misma tabla LUT.

### 2. Modulación PWM Sinusoidal

La portadora triangular se compara con la sinusoide modulada en amplitud:

```
umbral = (seno × voltage_ref) >> 16
pwm_alto  = '1' cuando portadora < umbral
pwm_bajo  = '1' cuando portadora > (periodo - umbral)
```

### 3. Curva V/f

El controlador de nivel superior mantiene la relación voltaje/frecuencia constante:

```
voltage_ref = (freq_ref × 4) + 400
```

### 4. Dead-time

Cada par de señales complementarias (HIGH/LOW) incluye un retardo de **4 µs** para evitar que ambos IGBTs de la misma rama conduzcan simultáneamente.

---

## Parámetros técnicos

| Parámetro | Valor |
|-----------|-------|
| Reloj FPGA | 50 MHz |
| Frecuencia fundamental | 0 – ~90 Hz |
| Portadora PWM | 1 500 – 3 500 Hz |
| Voltaje de bus (real) | 750 V CD |
| Dead-time IGBT | 4 µs |
| Tabla seno | 256 puntos, 12 bits |
| Pipeline | 2 etapas de registro |

---

## Simulación con ModelSim

### Inicio rápido

```bash
# 1. Ir a la carpeta del proyecto
cd /ruta/al/proyecto

# 2. Compilar
bash compile_modelsim.sh

# 3. Iniciar simulación
vsim -t 1ps work.vvvf_cycloflex_tb
```

En la consola de ModelSim ejecuta:

```tcl
do modelsim_run.do
```

Esto compila, carga las formas de onda y corre **500 ms de simulación** automáticamente.

### Señales principales a observar

| Señal | Descripción | Valor esperado |
|-------|-------------|----------------|
| `clk_50` | Reloj | 50 MHz, período 20 ns |
| `pwm_u_high` / `pwm_u_low` | PWM fase U | ~1 500 Hz al inicio |
| `pwm_v_high` / `pwm_v_low` | PWM fase V | Desfasada 120° |
| `pwm_w_high` / `pwm_w_low` | PWM fase W | Desfasada 240° |
| `led_rgb_r` | LED rojo | Activo en reset |
| `led_rgb_g` | LED verde | Activo en operación |
| `led_rgb_b` | LED azul | Activo en transmisión USB |

> ⚠️ `pwm_*_high` y `pwm_*_low` de la misma fase **nunca** deben estar en '1' al mismo tiempo (protección dead-time).

Para más detalles sobre la simulación consulta [README_MODELSIM.md](README_MODELSIM.md).

---

## Síntesis en hardware (Quartus)

1. Agrega todos los archivos `.vhdl` a un proyecto Quartus.
2. Establece `vvvf_cycloflex_top` como entidad top-level.
3. Importa la asignación de pines con:
   ```
   Assignments > Import Assignments > cycloflex_pins.tcl
   ```
4. Compila y programa la CycloFlex FPGA.
5. Usa los botones físicos para acelerar/desacelerar.

---

## Estructura del repositorio

```
vvvf-FPGA/
├── vvvf_inverter_pkg.vhdl     ← Paquete: constantes y tabla seno
├── vvvf_inverter.vhdl         ← Lógica principal del inversor
├── vvvf_cycloflex_top.vhdl    ← Top-level: botones, USB, LEDs
├── vvvf_cycloflex_tb.vhdl     ← Testbench de simulación
├── cycloflex_ft1248_trx.vhdl  ← Transceptor USB FT1248
├── compile_modelsim.sh        ← Script de compilación (Bash)
├── modelsim_run.do            ← Script TCL para ModelSim
├── cycloflex_pins.tcl         ← Asignación de pines Quartus
├── README.md                  ← Este archivo
├── README_MODELSIM.md         ← Guía detallada de simulación
└── TECHNICAL_SPECS.md         ← Especificaciones técnicas completas
```

---

## Documentación adicional

- **[README_MODELSIM.md](README_MODELSIM.md)** — Guía paso a paso para simular con ModelSim, interpretar formas de onda y depurar errores.
- **[TECHNICAL_SPECS.md](TECHNICAL_SPECS.md)** — Especificaciones técnicas detalladas: fórmulas DDS, espectrograma esperado, comparación con inversores reales.

---

## Requisitos

- **Simulación**: ModelSim SE 2020+ (o Questa)
- **Síntesis**: Intel Quartus Prime (Lite o superior)
- **Hardware**: CycloFlex FPGA (Altera/Intel, 50 MHz)
- **Idioma VHDL**: VHDL-93

---

*Diseño basado en los inversores IGBT de trenes metropolitanos NM-02/TS. Parámetros validados contra hardware real (1,5–3,5 kHz portadora, 0–90 Hz fundamental).*

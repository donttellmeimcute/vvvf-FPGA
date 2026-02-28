# Especificaciones Técnicas - Inversor VVVF

## Parámetros Reales de Trenes NM-02/TS

Este documento documenta los parámetros actualizados para coincidir con inversores VVVF reales usados en trenes metropolitanos.

### Rango de Frecuencias

| Parámetro | Valor | Descripción |
|-----------|-------|-------------|
| **Frecuencia Fundamental Min** | 0 Hz | Tren parado |
| **Frecuencia Fundamental Max** | ~90 Hz | Velocidad de sincronismo del motor |
| **Voltaje de Bus** | 750 V CD | Catenaria/Barra guía |

### Portadora PWM (IGBT)

| Parámetro | Valor | Descripción |
|-----------|-------|-------------|
| **Portadora Mínima** | 1500 Hz | Inicio, sonido más grave |
| **Portadora Máxima** | 3500 Hz | Crucero, menos pérdidas |
| **Tipo de Conmutación** | Rampa Triangular | Modulación PWM sinusoidal |
| **Dead-Time IGBT** | 4 µs | Protección anti-cortocircuito |

### Cálculo de Portadora

El diseño implementa escalado variable de la portadora según `freq_ref`:

```vhdl
carrier_period = 33333 - (freq_ref * 21)
f_carrier = 50MHz / carrier_period
```

**Ejemplos prácticos:**
- freq_ref = 0:   carrier_period = 33333 ns → f_carrier ≈ **1500 Hz**
- freq_ref = 900: carrier_period = 14433 ns → f_carrier ≈ **3463 Hz**

### Modulación Sinusoidal

El inversor genera 3 sinusoides desfasadas 120° que modulan la portadora PWM:

```
Phase U: sin(ωt)
Phase V: sin(ωt - 120°)
Phase W: sin(ωt - 240°)
```

Donde ω = 2π × f_fundamental

### DDS (Direct Digital Synthesis)

La frecuencia fundamental se genera mediante un acumulador de fase:

```vhdl
inc_temp = freq_ref * 537
increment = inc_temp >> 10  -- Upper 10 bits
f_fundamental = (increment * 50MHz) / 2^28
```

**Ejemplos:**
- freq_ref = 0:   f_fundamental = 0 Hz
- freq_ref = 50:  f_fundamental ≈ 4.8 Hz
- freq_ref = 200: f_fundamental ≈ 19.4 Hz
- freq_ref = 450: f_fundamental ≈ 43.6 Hz
- freq_ref = 900: f_fundamental ≈ 87.7 Hz

### Sonido Resultante

El inversor produce sonido mediante dos componentes principales:

1. **Portadora PWM** (1.5-3.5 kHz)
   - Genera el "chirrido" característico
   - Frecuencia alta y audible
   - Responsable del tono principal

2. **Modulación de Envolvente** (0-90 Hz)
   - Controla la amplitud del PWM
   - Baja frecuencia, audible como cambio de tono
   - Proporciona la cadencia del ascensor

### Espectrograma Esperado

```
Frecuencia
    |
3.5kHz ├─ ××××××××××××××××   ← Portadora máxima
    |  ×××××××××××××××
2.0kHz ├─ ×××××××××××         ← Rango típico
    |  ×××××××
1.5kHz ├─ ××××               ← Portadora mínima
    |
  90Hz ├─ ▓▓▓▓▓▓▓▓▓          ← Fundamental máxima
    |  ▓▓▓▓▓▓
    0  └─────────────────────► Tiempo
           Aceleración
```

### Comparación VHDL vs Python

Los cálculos están sincronizados entre VHDL y Python:

```
VHDL (vvvf_inverter.vhdl):
  carrier_period <= 33333 - (freq_ref * 21);

Python (vvvf_ramp.py, vvvf_audio_simulator.py, vvvf_interactive.py):
  carrier_period = 33333 - (freq_ref * 21)
  f_carrier = 50_000_000 / carrier_period
```

### Parámetros de Configuración

| Archivo | Constante | Valor | Propósito |
|---------|-----------|-------|----------|
| `vvvf_inverter_pkg.vhdl` | `CLK_FREQ` | 50 MHz | Reloj del FPGA |
| `vvvf_inverter_pkg.vhdl` | `PWM_FREQ_MIN` | 1500 Hz | Documentación |
| `vvvf_inverter_pkg.vhdl` | `PWM_FREQ_MAX` | 3500 Hz | Documentación |
| `vvvf_inverter_pkg.vhdl` | `MAX_VOLTAGE` | 4095 | Rango de voltage_ref (12 bits) |
| `vvvf_inverter_pkg.vhdl` | `MAX_FREQ_REF` | 900 | Máximo freq_ref |
| `vvvf_inverter_pkg.vhdl` | `DEADTIME_NS` | 4000 | Protección IGBT |

### Validación de Sonido

El audio generado debe cumplir:

✓ **Inicio**: Sonido grave y suave (1500 Hz, 5 Hz)
✓ **Aceleración**: Tono que sube progresivamente
✓ **Crucero**: Sonido agudo estable (3500 Hz, 90 Hz)
✓ **Timbre**: Chirrido característico de inversor IGBT

### Referencias Técnicas

- **Tipo de Inversor**: VVVF (Variable Voltage Variable Frequency)
- **Topología**: Puente Trifásico Completo (6 IGBTs)
- **Aplicación Real**: Trenes metropolitanos NM-02, TS serie
- **Modulación**: PWM Sinusoidal con Portadora Triangular

---

**Última actualización**: 2026-02-27
**Diseño**: CycloFlex FPGA (50 MHz native)
**Parámetros validados contra**: Inversores IGBT reales (1.5-3.5 kHz, 0-90 Hz)

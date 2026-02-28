================================
GUÍA MODELSIM - VVVF CYCLOFLEX
================================

## PASOS RÁPIDOS (5 minutos)

### Opción 1: Terminal (Recomendado para Linux/Mac)
```bash
cd /ruta/al/proyecto
bash compile_modelsim.sh
vsim -t 1ps work.vvvf_cycloflex_tb
```

Luego en ModelSim escribe:
```tcl
do modelsim_run.do
```

### Opción 2: ModelSim GUI (Windows/Linux/Mac)

1. Abre ModelSim
2. File > Change Directory → Navega a la carpeta del proyecto
3. File > Open > modelsim_run.do
4. Ejecuta el archivo
5. ¡Listo! La simulación se carga automáticamente

### Opción 3: Manual paso a paso (Si algo falla)

En la consola ModelSim (o Tcl Console):

```tcl
# Crear librería
vlib work
vmap work work

# Compilar en orden
vcom -93 vvvf_inverter_pkg.vhdl
vcom -93 vvvf_inverter.vhdl
vcom -93 vf_controller.vhdl
vcom -93 vvvf_cycloflex_top.vhdl
vcom -93 vvvf_cycloflex_tb.vhdl

# Iniciar simulación
vsim -t 1ps work.vvvf_cycloflex_tb

# Agregar ondas (en la GUI o escribe manualmente)
add wave -r *
run 500ms
```

---

## ESTRUCTURA DE ARCHIVOS

```
proyecto/
├── vvvf_inverter_pkg.vhdl         ← Dependencia 1
├── vvvf_inverter.vhdl             ← Dependencia 2
├── vf_controller.vhdl             ← Dependencia 3
├── vvvf_cycloflex_top.vhdl        ← Dependencia 4 (TOP LEVEL real)
├── vvvf_cycloflex_tb.vhdl         ← TESTBENCH (lo que simulas)
├── compile_modelsim.sh            ← Script de compilación bash
├── modelsim_run.do                ← Script TCL para ModelSim
└── README_MODELSIM.md             ← Esta guía
```

---

## ¿QUÉ HACE EL TESTBENCH?

El archivo `vvvf_cycloflex_tb.vhdl` simula:

### Entradas (las presionas virtualmente):
- **clk_50**: Oscilador a 50 MHz
- **btn_1**: Botón para incrementar frecuencia
- **btn_2**: Botón para incrementar voltaje

### Salidas (las observas):
- **pwm_a/b/c_high & low**: Señales PWM de 3 fases
- **led_green[0..6]**: 7 LEDs verdes
- **led_rgb_r/g/b**: LED RGB tricolor
- **seg_display[0..20]**: 3 pantallas 7-segmentos (21 bits)
- **seg_common[0..2]**: Selectores de pantalla

### Tests automáticos (duran ~500 ms total):

1. **Reset inicial** (0-100 ms)
   - Verifica LED RGB en rojo
   - Sistema quieto

2. **Incrementar frecuencia** (100-200 ms)
   - Presiona btn_1 diez veces
   - Cada 100 ms un incremento
   - Debe aumentar de 0 a ~10 Hz

3. **Incrementar voltaje** (200-350 ms)
   - Presiona btn_2 quince veces
   - Cada 100 ms un incremento
   - Debe aumentar de 0% a ~36% voltage

4. **Rampa continua de frecuencia** (350-400 ms)
   - 30 incrementos rápidos
   - Lleva a ~30 Hz

5. **Rampa continua de voltaje** (400-450 ms)
   - 30 incrementos rápidos
   - Lleva a ~73% voltage

6. **Reset en operación** (450-500+ ms)
   - Presiona ambos botones simultáneamente
   - Resetea el sistema
   - Verifica que vuelva al estado inicial

---

## QUÉ VER EN LA SIMULACIÓN

### Ventana Wave (Onda)

Deberías ver:

1. **Reloj (clk_50)**
   - Oscila regularmente
   - Período = 20 ns
   - Frecuencia = 50 MHz ✓

2. **Botones (btn_1, btn_2)**
   - Normalmente en '1'
   - Descienden a '0' cuando se presionan
   - Duran 100-1000 ms

3. **PWM (pwm_a_high, pwm_a_low, etc.)**
   - Oscilan a ~15 kHz
   - Período = 66.7 µs
   - Desfasados 120° entre fases
   - Transiciones limpias (sin spike)

4. **LEDs**
   - led_green[0] enciende cuando hay operación
   - led_green[1] parpadea con carrier (15 kHz)
   - led_green[2-6] indican nivel de voltaje
   - led_rgb: rojo→verde→azul según estado

5. **Displays**
   - Multiplexeados cada 5 ms
   - seg_common selecciona qué display (0-2)
   - seg_display codifica el número en 7-segmentos

---

## INTERPRETAR LOS MENSAJES

### En la consola Transcript:

```
✓ LED RGB correcto: ROJO (reset)
```
→ Estado inicial OK

```
✓ PWM fase A activo
```
→ Generador PWM funcionando

```
✓ LED RGB correcto: VERDE (normal)
```
→ Sistema en operación normal

```
✓ LED RGB parpadea AZUL (voltaje alto)
```
→ Voltaje >80%, LED RGB en azul

```
✓ Sistema reseteado correctamente
```
→ Reset en operación funcionó

---

## ZOOM Y NAVEGACIÓN EN WAVE

### En la ventana Wave:

```
Botón derecho → Zoom → Custom
Ingresa: 0 µs a 100 µs
Verás: ~1.5 ciclos de PWM (15 kHz)
```

Ejemplo de onda PWM esperada:
```
PWM_A_HIGH:  ┌──┐  ┌──┐  ┌──┐  ┌──┐
            ─┘  └──┘  └──┘  └──┘  └──
            
Dead-time → 100 ns gap entre HIGH y LOW

PWM_A_LOW :   └────┘  └────┘  └────┘
            ┌──┐  ┌──┐  ┌──┐
```

Nunca deben estar HIGH simultáneamente (error de dead-time)

---

## DEBUGGING SI ALGO FALLA

### Error: "vcom: Command not found"
**Solución:**
- Asegúrate que ModelSim está en tu PATH
- O usa la ruta completa: `/path/to/modelsi/vcom -93 archivo.vhdl`
- Windows: Usa Tcl Console en lugar de terminal

### Error: "Can't find package 'work'"
**Solución:**
```tcl
vlib work          # Crear librería
vmap work work     # Mapearla
```

### Archivos no compilan
**Solución:**
- Verifica el orden: pkg → inverter → top → testbench
- Abre la consola Transcript en ModelSim para más detalles
- Busca línea roja de error

### PWM no oscila
**Solución:**
- Verifica que btn_1 o btn_2 estén en '0' (presionados)
- Espera a que pasen los 100 ms iniciales
- El voltaje_ref y freq_ref deben ser > 0

### LEDs no cambian
**Solución:**
- Reset debe estar en '0' para operación normal
- Ambos botones a '1' = reset activo
- Los LEDs están en la entidad top, verifica instanciación

---

## EXPORTAR ONDAS

Para guardar los resultados:

### En ModelSim GUI:
1. File > Export > Waveform
2. Selecciona formato (VCD, EVCD, etc.)
3. Nombra archivo
4. Abre en GtkWave si quieres

### Con scripts:
```tcl
write_vcd output.vcd /vvvf_cycloflex_tb/*
```

---

## MODIFICAR LA SIMULACIÓN

### Cambiar duración:
En `modelsim_run.do`, busca:
```tcl
run 500ms
```
Cambia a:
```tcl
run 5s      # 5 segundos
run 1ms     # 1 milisegundo
```

### Agregar más tests:
Abre `vvvf_cycloflex_tb.vhdl` y agrega en el `process` principal:

```vhdl
-- ===== TEST 9: Nuevo test =====
report "TEST 9: Mi nuevo test";
press_btn(btn_1, 50);
wait_ms(100);
-- ... más código
```

### Cambiar velocidad de presión de botones:
En testbench:
```vhdl
press_btn(btn_1, 100);  -- 100 ms de presión
```
Cambia el valor a lo que quieras

---

## VERIFICAR RESULTADOS

### ✅ Checklist de éxito:

- [ ] Compilación sin errores (solo warnings)
- [ ] Simulación corre 500 ms completos
- [ ] PWM oscila a ~15 kHz
- [ ] LED RGB cambia: rojo → verde → azul
- [ ] LEDs verdes muestran patrón ascendente
- [ ] Displays muestran incrementos de frecuencia/voltaje
- [ ] Botones presionan correctamente en la onda
- [ ] Transcript muestra "✓" checks
- [ ] No hay violaciones de timing
- [ ] PWM nunca tiene HIGH y LOW simultáneamente

---

## PRÓXIMOS PASOS

### 1. Sintetizar en Quartus
```
Copia los archivos VHDL a Quartus
Asigna los pines con pinout_cycloflex.tcl
Compila para FPGA
Programa la CycloFlex
```

### 2. Verificar hardware
```
- Enciende CycloFlex
- Presiona botones físicos
- Observa LEDs reales
- Mide PWM con osciloscopio
```

### 3. Conectar inversor real
```
- Conecta drivers IGBT a pwm_*
- Conecta a puente trifásico
- Prueba con motor AC
```

---

## CONTACTO & AYUDA

**Si la simulación no corre:**

1. Verifica que todos los archivos están en la misma carpeta
2. Revisa que no hay espacios en rutas de carpetas
3. Usa paths absolutos si es necesario
4. En Windows usa comandos en Tcl, no Bash

**Si PWM no funciona:**

1. Busca "reset" en el código
2. Verifica que reset = '0' durante operación
3. Mira que freq_ref y voltage_ref no sean cero
4. Chequea las instancias de componentes

---

Creado: 2026-02-26
Plataforma: ModelSim (Altera/Intel)
Probado con: ModelSim SE 2020+
Simulación: 500 ms en ~10 segundos reales

**¡A simular!** 🚀

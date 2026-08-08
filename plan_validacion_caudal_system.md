# Plan Maestro de Verificación y Validación (V&V Plan)
## Sistema Inteligente de Medición y Control de Caudal — Fuzzy-FOPID Embebido en FPGA

**Proyecto:** `caudal_system`  
**Autor:** Berante Mirabeau — UNSAAC, Ingeniería Electrónica  
**Estado:** Basado en Análisis de Código RTL + Banco de Pruebas Real v2.0  
**Target:** Manuscrito Científico para Revista Indexada (Q2+)

---

## 1. Análisis del Sistema Basado en el Código RTL

A partir de la inspección directa del código SystemVerilog (`rtl/`), se ha extraído la arquitectura de hardware y procesamiento real:

### 1.1 Entradas/Salidas del Módulo Top (`caudal_system_top.sv`)
* **`i_clk_50mhz` (PIN_26)**: Oscilador principal de 50 MHz de la FPGA MAX 10.
* **`i_rst_n` (PIN_120)**: Reset global activo en bajo.
* **`i_sensor` (PIN_119)**: Captura de pulsos del sensor de caudal tipo turbina YF-S201 (post-level shifter).
* **`i_sw[3:0]` (PIN_74..77)**: Switches para selección de setpoint local y multiplexor de visualización en displays de 7 segmentos.
* **`o_uart_tx` (PIN_118) / `i_uart_rx` (PIN_121)**: Enlace serie full-duplex (115200 8N1) con verificación CRC8 Maxim para telemetría y control de setpoint desde la nube vía ESP32.
* **`o_valve_pwm` (PIN_114)**: Salida PWM (originalmente diseñada para electroválvula, reasignada al **driver de la Bomba Hidráulica real**).
* **I2C Bus (`i2c_master.sv` / `ads1115_ctrl.sv`)**: Interfaz con ADC ADS1115 para lectura de la resistencia del sensor PT100 acondicionado.

### 1.2 Flujo de Procesamiento y Control
1. **Cadena de Caudal**: `pulse_detector` (filtro anti-rebote 100 µs) ➔ `freq_counter` (conteo periódico en Q8.8) ➔ `ema_filter` (suavizado exponencial IIR) ➔ `auto_calibrator` (factor K dinámico y supervisión de fallas).
2. **Cadena de Temperatura**: `ads1115_ctrl` ➔ `pt100_linearizer` (ecuación Callendar-Van Dusen en tramos) ➔ `kalman_temp` (filtro estocástico de Kalman para supresión de ruido térmico).
3. **Núcleo de Control Adaptativo**: `fuzzy_supervisor` (evalúa error de caudal y variación de temperatura para calcular $\Delta K_p, \Delta K_i, \Delta K_d$) ➔ `fuzzy_controller` / `fopid_core` (FOPID de orden fraccionario aproximado mediante cascada Biquad Oustaloup en punto fijo Q8.8 / Q16.16) ➔ `pwm_generator` (escalado dinámico derivado de `CLK_FREQ`).

---

## 2. Configuración del Banco de Pruebas Físico y Estrategia HIL

### 2.1 Disponibilidad Real de Hardware

| Componente Físico | Estado Real | Rol en la Validación |
|---|---|---|
| FPGA Intel MAX 10 | **Disponible** | Ejecución del RTL completo (`caudal_system_top`). |
| ESP32 Microcontroller | **Disponible** | Gateway UART + Coordinador de pruebas HIL + Inyector de Fallas. |
| Sensor YF-S201 (Turbina) | **Disponible** | Medición de caudal real en lazo cerrado físico. |
| Sensor PT100 + Acondicionamiento | **Disponible** | Lectura de temperatura del fluido real vía I2C. |
| Bomba de Caudal | **Disponible** | Actuador hidráulico principal controlado por PWM directo (`o_valve_pwm`). |
| Electroválvula Proporcional | **No disponible** | Reemplazada en dinámica por el control directo de la bomba. |
| Válvulas Manuales de Fuga | **No disponible** | Sustituidas por **Inyección de Perturbaciones RTL/Firmware**. |

### 2.2 Estrategia de Inyección de Pérdidas/Perturbaciones (Sin Válvula Manual)

Para validar la capacidad de auto-ajuste y rechazo a perturbaciones del controlador Fuzzy-FOPID sin requerir modificar físicamente las tuberías:

1. **Inyección por Atenuación de PWM en RTL (Test Mode)**:
   Se incluye una bandera de control por UART (`i_uart_rx`). Al recibir el comando `"LEAK_ON"`, la FPGA aplica una atenuación configurable (ej. $\alpha = 0.70$) a la salida `w_pwm_input` antes del `pwm_generator`. La bomba reduce su fuerza real un 30%, simulando una caída severa de presión o fuga masiva en la línea.
2. **Respuesta del Controlador**:
   El controlador FOPID dentro de la FPGA no conoce esta atenuación externa; percibe una caída drástica en los pulsos del YF-S201. El `fuzzy_supervisor` detecta el error creciente y recalcula las ganancias para aumentar el ciclo de trabajo PWM y restaurar el caudal objetivo.

---

## 3. Plan de Verificación y Validación en 3 Niveles Adaptados

### Nivel 0: Validación Unitaria y Reparación RTL (Simulación 100% SW)
* **Objetivo**: Garantizar compilación e integridad modular.
* **Acciones**:
  1. Corregir parches de sintaxis SystemVerilog (`caudal_system_top.sv` e inclusión de `uart_rx.sv`).
  2. Ajustar `pwm_generator.sv` derivando `MIN_DUTY` y `MAX_DUTY` directamente de `CLK_FREQ`.
  3. Ejecutar suite unitaria cocotb para `i2c_master`, `ads1115_ctrl` y `pt100_linearizer`.

### Nivel 1: Integración SW en Lazo Cerrado (cocotb + Modelo FOPDT)
* **Objetivo**: Caracterizar el algoritmo ante perturbaciones simuladas y generar líneas base.
* **Acciones**:
  1. Integrar `ControlScoreboard` en `sim/test_caudal_system.py` exportando métricas cuantitativas: $T_s$ (establecimiento 2%), $M_p\%$ (sobreimpulso), $e_{ss}$ (error estacionario), IAE, ITAE.
  2. Ejecutar pruebas de ablación comparando: **Fuzzy-FOPID** vs. **FOPID Estático** vs. **PID Clásico**.
  3. Correr campañas estadísticas con $N \ge 30$ semillas aleatorias.

### Nivel 2: Validacion HIL Real con Banco Hidráulico y Inyección de Fallas
* **Objetivo**: Demostrar desempeño en el hardware físico disponible.
* **Acciones**:
  1. Montar el lazo cerrado físico: FPGA (`o_valve_pwm`) ➔ Driver MOSFET ➔ Bomba Real ➔ Tubería ➔ YF-S201 ➔ FPGA (`i_sensor`).
  2. Conectar el ESP32 para telemetría UART y activación de comandos HIL.
  3. **Prueba HIL-01 (Respuesta al Escalón)**: Cambios de setpoint $0 \rightarrow 4 \rightarrow 8 \rightarrow 12$ L/min.
  4. **Prueba HIL-02 (Rechazo a Pérdidas Inyectadas)**: En régimen permanente (8 L/min), emitir comando `"LEAK_ON"` desde el ESP32. Registrar el tiempo de recuperación $T_{rec}$ y la máxima desviación de caudal.
  5. **Prueba HIL-03 (Deriva Térmica)**: Monitorear el filtrado de Kalman ante variaciones de temperatura de la PT100 real.

---

## 4. Análisis Estadístico y Entrega Científica (Publicación Q2+)

1. **Pruebas de Hipótesis**: Aplicación de la prueba no paramétrica de **Mann-Whitney U** (o Wilcoxon pareada) en Python (`analysis/`) para demostrar significancia estadística ($p < 0.05$) del Fuzzy-FOPID sobre las líneas base.
2. **Cálculo de Incertidumbre GUM + Monte Carlo**: Combinar incertidumbre Tipo A (variabilidad experimental en banco HIL) con Tipo B (resolución del ADC ADS1115 y tolerancia de la turbina) con $k=2$ (95% de confianza).
3. **Visualización**: Generación automática de Boxplots comparativos y curvas de respuesta temporal en formato EPS/PDF a 300 DPI para su inclusión directa en LaTeX.

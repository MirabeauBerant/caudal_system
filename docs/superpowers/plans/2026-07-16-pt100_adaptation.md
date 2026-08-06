# Adaptación de Transmisor Industrial PT100 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Migrar el sistema de acondicionamiento de temperatura PT100 industrial basado en microcontrolador (Arduino) a un sistema híbrido FPGA (Intel MAX 10) + pasarela IoT (ESP32), garantizando transmisión binaria con CRC-8 y modelado de incertidumbre GUM.

**Architecture:** La FPGA adquiere y filtra (EMA) los datos del ADC para calcular la temperatura en punto fijo (Q16.16), empaquetando el resultado con CRC-8 Dallas para su transmisión UART. El ESP32 recibe los datos, valida el CRC, decodifica el punto fijo y los retransmite.

**Tech Stack:** SystemVerilog, C++ (ESP32/Arduino HAL), Python (NumPy/GUM).

---

### Task 1: Acondicionamiento de Señal y Linealización RTL
**Files:**
* Create: `hardware/src/pt100_conditioner.sv`

- [x] **Step 1: Diseñar datapath en SystemVerilog**
  Implementar la ecuación lineal de la PT100 corregida ($T = ADC \cdot 0.19167 - 26.8235$) utilizando multiplicaciones enteras en formato Q16.16 para latencia ultrabaja.
- [x] **Step 2: Filtro EMA (Exponential Moving Average)**
  Implementar la constante de atenuación equivalente a la dinámica del filtro Kalman original mediante desplazamientos aritméticos de bits (`>>> 4`).

---

### Task 2: UART Transmitter y Packetizer
**Files:**
* Create: `hardware/src/uart_tx.sv`
* Create: `hardware/src/tx_packetizer.sv`
* Create: `hardware/src/pt100_system_top.sv`

- [x] **Step 1: Diseñar módulo transmisor UART**
  Controlador serial paramétrico de velocidad de baudios (19200 bps estándar).
- [x] **Step 2: Diseñar máquina de estados del Packetizer**
  FSM con estados `SEND_HEADER`, `SEND_D0` a `SEND_D3`, y `SEND_CRC`. Cálculo en tiempo real de CRC-8 Dallas con polinomio $x^8 + x^5 + x^4 + 1$ (0x31).
- [x] **Step 3: Conectar el Top Level**
  Interconectar los módulos en `pt100_system_top.sv` y sincronizar señales de habilitación.

---

### Task 3: Verificación por Simulación Functional (Testbench)
**Files:**
* Create: `hardware/tb/tb_pt100_system.sv`

- [x] **Step 1: Crear Testbench en SystemVerilog**
  Alimentar valores ADC límite ($800$ y $150$), estimar el comportamiento de linealidad y verificar que el stream serie de salida UART genere la cabecera `0xAA`, los 4 bytes de datos de temperatura correctos en Little Endian y el CRC-8 Dallas correspondiente.

---

### Task 4: Receptor y Parser Embebido ESP32
**Files:**
* Create: `firmware/src/main.cpp`

- [x] **Step 1: Diseñar máquina de estados en el ESP32**
  Parser serie no bloqueante en C++ que detecte la cabecera `0xAA`, cargue los datos en un buffer y compute el CRC-8 localmente.
- [x] **Step 2: Conversión a Flotante**
  Reconstrucción del entero con signo de 32 bits a partir de los bytes recibidos y escalamiento inverso para obtener la temperatura en grados Celsius reales.

---

### Task 5: Análisis de Incertidumbre de Medición (GUM)
**Files:**
* Create: `analysis/src/pt100_uncertainty.py`

- [x] **Step 1: Modelado matemático de incertidumbre**
  Script en Python para estimar las incertidumbres Tipo B asociadas a la resolución del ADC, tolerancia de offset e incertidumbre del propio sensor PT100 bajo la Guía GUM, determinando la incertidumbre expandida expandida con un factor de cobertura $k=2$.

---

### Task 6: Pruebas Físicas e Integración Hardware (Próximo Paso)
**Files:**
* Modify: `firmware/src/main.cpp` (Para integrar conexión WiFi y MQTT/TLS)

- [ ] **Step 1: Síntesis del RTL en Quartus Prime**
  Asignar pines de la FPGA MAX 10 correspondientes al ADC y al pin de salida serial UART. Compilar y verificar el análisis de tiempos (timing analysis).
- [ ] **Step 2: Conexión Eléctrica**
  Cablear la salida UART de la FPGA (3.3V) al puerto RX2 (Pin 16) del ESP32. Unificar tierras comunes (GND).
- [ ] **Step 3: Integración de Middleware IoT**
  Implementar el cliente MQTT seguro (TLS) en el ESP32 para publicar la temperatura en un broker.

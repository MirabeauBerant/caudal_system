# Guía de Implementación Física y Cableado

## 1. Alimentación y Tierras (GND)
- **Topología:** Conectar **TODAS** las tierras (GND) en estrella a un punto común.
- **Fuentes:**
  - FPGA (MAX 10), ESP32, ADS1115: 3.3V.
  - Sensor YF-S201: 5V.
  - Electroválvula: Fuente de potencia separada (ej. 12V/24V) para evitar ruido inductivo. Condensadores bypass (100nF + 10µF) en la entrada de potencia.

## 2. Sensor de Caudal (YF-S201)
- **VCC:** 5V (No usar pin 3.3V de la FPGA, no da corriente/tensión suficiente).
- **GND:** GND común.
- **Señal:** Divisor de tensión pasivo o *level shifter* bidireccional (5V → 3.3V).
  - *Resistencias:* 2.2 kΩ (serie) y 3.3 kΩ (GND).
  - Salida (3.3V max) al pin asignado para `i_sensor` en FPGA.

## 3. Transmisor de Temperatura (PT100 + Acondicionamiento)
- **Puente de Wheatstone:** Rama activa con PT100.
- **Amplificador (INA):** Conectar salidas del puente a entradas + y - del amplificador de instrumentación (ej. INA122, AD620). Ajustar ganancia mediante $R_G$.
- **Filtro RC Antialiasing (Hardware):**
  - Salida del INA pasa por filtro paso-bajo pasivo ($R$ y $C$).
  - Frecuencia de corte $f_c$ menor a la frecuencia de Nyquist ($F_s/2$). (Ej. $f_c = 2$ Hz).
- **ADC (ADS1115):**
  - VDD: 3.3V. GND: GND común.
  - A0: Salida del filtro RC.
  - ADDR: Conectado a GND (Dirección I2C `0x48`).
  - SCL / SDA: Pines I2C de FPGA. Requieren resistencias *pull-up* (4.7 kΩ) a 3.3V físicos.

## 4. Actuador (Electroválvula / Servomotor)
- **No conectar directo a FPGA:** Los pines de la FPGA entregan ~16 mA máximo a 3.3V.
- **Driver / Aislamiento:**
  - FPGA `o_valve_pwm` → Optoacoplador (ej. PC817) → MOSFET N-Channel (Nivel lógico, ej. IRLZ44N).
  - Diodo *flyback* (ej. 1N4007) en antiparalelo con la bobina de la electroválvula para absorber picos inductivos.

## 5. Pasarela IoT (ESP32)
- **Comunicación UART:**
  - FPGA `o_uart_tx` (3.3V) → ESP32 `RX` (GPIO 3 o el pin configurado en UART2).
  - No requiere adaptación de voltaje (ambos son lógica de 3.3V).
  - GND común estricto.

## 6. Módulo FPGA (MAX 10)
- Configurar pines en Quartus (`Pin Planner`) según diseño de PCB/placa de desarrollo.
- Respetar I/O Standard `3.3-V LVTTL`.
- Pulsador de Reset (`i_rst_n`) con resistencia pull-up (usualmente ya en placa).
- Display 7-segmentos y SW conectados según manual de la placa.

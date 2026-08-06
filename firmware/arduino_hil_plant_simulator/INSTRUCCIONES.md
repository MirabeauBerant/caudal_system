# Guía de Conexión del Simulador HIL Físico de Planta (Arduino)

Esta guía describe cómo utilizar un **Arduino** (Uno, Nano, Mega, etc.) como **simulador HIL físico** que reemplaza a los componentes hidráulicos (válvula y sensor de caudal), interactuando en tiempo real con la **FPGA (MAX 10)** y la pasarela **ESP32**.

## 1. Diagrama de Cableado Físico (Lazo Cerrado HIL)

Realiza las siguientes interconexiones entre las 3 placas utilizando cables de prototipado rápido:

```
┌────────────────────────┐         ┌────────────────────────┐
│  Arduino (Sim Planta)  │         │   FPGA MAX 10 (Core)   │
│                        │         │                        │
│             Pin 2 (In) ◄─────────┼─ Pin 114 (o_valve_pwm) │
│             Pin 9 (Out)──────────┼─ Pin 119 (i_sensor)    │
│             GND        ├────┐    │                        │
└────────────────────────┘    │    └───────────┬────────────┘
                              │                │
                              │    ┌───────────▼────────────┐
                              │    │   ESP32 (Pasarela IoT) │
                              │    │                        │
                              │    │   GPIO 16 (RX2) ◄──────┼─ Pin 118 (o_uart_tx)
                              └────┼── GND                  │
                                   └────────────────────────┘
```

> [!CAUTION]
> **Tierra Común Obligatoria:** Debes unir el pin **GND** del Arduino, el **GND** de la FPGA y el **GND** de la ESP32. Sin una tierra común de referencia, las señales de alta frecuencia (PWM de 50 Hz, UART de 115200 baudios y pulsos del sensor) presentarán ruido extremo y lecturas erróneas.

## 2. Instrucciones de Carga de Firmwares

### Bloque A: Arduino (Simulador de Planta)
1. Conecta el Arduino a la PC.
2. Abre [arduino_hil_plant_simulator.ino](file:///c:/Users/MirabeauProBook/Documents/Quartus/SystemVerilog/caudal_system_mirabeau/firmware/arduino_hil_plant_simulator/arduino_hil_plant_simulator.ino) en el IDE de Arduino.
3. Sube el código a tu Arduino.
4. Si dejas el cable USB conectado al Arduino, puedes abrir su monitor serial a **115200** baudios para ver en tiempo real el ancho de pulso capturado de la FPGA, el porcentaje de apertura calculado y el caudal simulado de la planta.

### Bloque B: FPGA MAX 10 (Controlador Fuzzy-FOPID)
1. Compila y programa tu FPGA Intel MAX 10 con el bitstream final de Quartus (`caudal_system_top.sof`).

### Bloque C: ESP32 (Pasarela IoT para la Web)
1. Abre [esp32_gateway.ino](file:///c:/Users/MirabeauProBook/Documents/Quartus/SystemVerilog/caudal_system_mirabeau/firmware/esp32_gateway/esp32_gateway.ino).
2. Configura tu SSID y clave de red Wi-Fi:
   ```cpp
   const char* STA_SSID = "Tu_Nombre_De_Red";
   const char* STA_PASS = "Tu_Clave_De_Red";
   ```
3. Programa la ESP32.

## 3. Ejecución del Lazo Cerrado y Monitoreo Web

1. Energiza todo el sistema conectado.
2. Abre la URL del dashboard de tu tesis en el navegador:
   👉 **[caudalimetro-tesis-553d4.web.app](https://caudalimetro-tesis-553d4.web.app/)**
3. Mueve los interruptores físicos de la FPGA (`i_sw` de 4 posiciones) para definir un Setpoint (ej. SW=1010 para un setpoint de 10 L/min).
4. **Respuesta automática:**
   - La FPGA detectará la diferencia (error) entre el setpoint y el caudal simulado actual (inicialmente 0 L/min).
   - El controlador Fuzzy-FOPID aumentará el ciclo de trabajo del PWM (`o_valve_pwm`) enviado al Arduino.
   - El Arduino medirá un aumento de ancho de pulso en el Pin 2, abrirá la válvula simulada progresivamente y comenzará a generar pulsos de alta frecuencia en el Pin 9.
   - La FPGA leerá estos pulsos en el Pin 119, y el caudal convergerá dinámicamente al setpoint de 10 L/min.
   - La ESP32 capturará esta convergencia, las variaciones de las ganancias Kp, Ki, Kd y la enviará a Firebase, actualizando el Dashboard de tu página web en tiempo real.

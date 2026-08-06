# Guía de Pruebas Web/IoT utilizando Arduino Emulador

Esta guía describe cómo utilizar un **Arduino** (Uno, Nano, Mega, etc.) para emular la FPGA y alimentar la pasarela **ESP32** para probar el flujo de datos completo hacia Firebase y la plataforma web.

## 1. Conexiones de Hardware

Conecta los dos microcontroladores según el siguiente esquema (asegúrate de que estén apagados al hacer las conexiones):

| Arduino Pin | ESP32 GPIO | Descripción |
| :--- | :--- | :--- |
| **TX (Pin 1)** | **RX2 (GPIO 16)** | Transmisión de datos emulados |
| **GND** | **GND** | Masa de referencia común (Obligatorio) |

> [!WARNING]
> En placas Arduino Uno/Nano, la línea serial de hardware (Pines 0 y 1) se comparte con el puerto USB.
> **Desconecta el pin TX del Arduino mientras subes el código** para evitar errores de programación. Conéctalo después de programar la placa.

## 2. Programación del Arduino (Emulador de FPGA)

1. Abre el archivo [arduino_fpga_emulator.ino](file:///c:/Users/MirabeauProBook/Documents/Quartus/SystemVerilog/caudal_system_mirabeau/firmware/arduino_fpga_emulator/arduino_fpga_emulator.ino) en el IDE de Arduino.
2. Selecciona la placa correspondiente (Uno, Nano, etc.) e introduce el puerto COM correcto.
3. Sube el código a tu Arduino.

*Este programa simulará un lazo de control dinámico. Cambiará de setpoint cada 30 segundos automáticamente (`5 -> 12 -> 25 -> 0 -> 8` L/min) calculando la ganancia difusa sintonizada y empaquetando todo en tramas UART de 13 bytes válidas con CRC8.*

## 3. Programación de la ESP32 (Pasarela IoT)

1. Abre el archivo [esp32_gateway.ino](file:///c:/Users/MirabeauProBook/Documents/Quartus/SystemVerilog/caudal_system_mirabeau/firmware/esp32_gateway/esp32_gateway.ino) en tu editor (Arduino IDE, VS Code + PlatformIO, etc.).
2. Modifica las credenciales de tu red Wi-Fi local:
   ```cpp
   const char* STA_SSID = "Tu_Nombre_De_Red";
   const char* STA_PASS = "Tu_Clave_De_Red";
   ```
3. Verifica que la URL del Host de Firebase sea la correcta (por defecto apunta al servicio desplegado de tu tesis):
   ```cpp
   const char* FIREBASE_HOST = "https://caudalimetro-tesis-553d4-default-rtdb.firebaseio.com/";
   ```
4. Programa la ESP32.

## 4. Visualización en la Web

Una vez que ambos sistemas estén encendidos y conectados:

1. El Arduino transmitirá tramas de telemetría UART cada segundo.
2. La ESP32 recibirá las tramas, validará el CRC, medirá la temperatura ambiental simulada o real, calculará los parámetros avanzados de fluidos (Reynolds, pérdida de carga, factor de fricción) y actualizará la base de datos de Firebase.
3. Abre tu Dashboard Web en la siguiente URL pública:
   👉 **[caudalimetro-tesis-553d4.web.app](https://caudalimetro-tesis-553d4.web.app/)**
4. Verás las curvas y gauges actualizándose en tiempo real conforme el emulador cambie los caudales dinámicamente.

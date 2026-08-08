# Contexto Firmware ESP32

## Estado
- Emulador HIL fugas integrado en ESP32 (`hil_leak_emulator.h`).
- Intercepción PWM FPGA (GPIO 34) -> Bomba (GPIO 13).
- Cero consumo LUTs FPGA.

## Conexiones HIL
- `PIN_114` FPGA -> `GPIO 34` ESP32 (PWM entrada).
- `GPIO 13` ESP32 -> Driver MOSFET Bomba (PWM salida).
- `PIN_118` FPGA -> `GPIO 16` ESP32 (UART RX).
- `PIN_121` FPGA -> `GPIO 17` ESP32 (UART TX).

## Calibración
- Creado firmware `esp32_calibrator.ino`.
- Adquisición por UART, CRC8, mínimos cuadrados en caliente y transmisión de coeficientes.
- Integrado flush de buffer y formato Q4.12. Validación HIL 100% exitosa.

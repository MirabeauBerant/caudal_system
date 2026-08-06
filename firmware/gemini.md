# Reglas Modulo Firmware (Caveman Style)

* Target: ESP32 (FreeRTOS)
* Comunicacion: UART2 115200 8N1, RX=GPIO16, TX=GPIO17. Lectura continua DMA/Cola.
* Temperatura: DS18B20 OneWire GPIO4.
* Calculo: Punto flotante. Derivados termodinamicos e hidrodinamicos a 1Hz.
* Web: WebServer + WebSockets real-time.

# Informe Especializado: Firmware ESP32, Protocolos IoT y Dashboard Web

## 1. Firmware ESP32 (Pasarela IoT)

### 1.1 Arquitectura Multitarea en FreeRTOS
El firmware corre en un ESP32 Dual-Core con asignación explícita de núcleos:
- **Core 0 (Comunicación en Red):** Tarea MQTT/TLS que sostiene la pila TCP/IP, gestiona reconexiones Wi-Fi y mantiene la sesión TLS activa.
- **Core 1 (Adquisición de Alta Prioridad):** Tarea `uart_task` dedicada a leer el puerto serie UART2 en tiempo real mediante interrupciones / DMA.

### 1.2 Formato de Trama UART y Validación CRC-8
La trama recibida desde la FPGA contiene 15 bytes:
1. `HEADER` (`0xAA`, `0x55`) - 2 bytes
2. `FLOW_Q88` - 2 bytes
3. `TEMP_Q88` - 2 bytes
4. `PWM_DUTY` - 2 bytes
5. `STATUS_FLAGS` - 1 byte
6. `SP_TARGET` - 2 bytes
7. `RESERVED` - 3 bytes
8. `CRC8_MAXIM` - 1 byte

La función CRC-8 (polinomio $x^8 + x^5 + x^4 + 1$) descarta tramas corruptas por ruido EMI antes de empaquetar los datos en JSON.

---

## 2. Protocolo de Comunicación Nube (MQTT sobre TLS)
- **Broker:** HiveMQ Cloud / AWS IoT Core.
- **Puerto Seguro:** 8883 (MQTTS con certificados X.509 / TLS v1.2).
- **QoS:** QoS 1 (At least once) para garantizar la entrega de métricas metrológicas.
- **Payload:** Trama JSON serializada:
  ```json
  {
    "flow": 10.25,
    "temp": 21.40,
    "pwm": 44.2,
    "status": "OK",
    "crc_pass": true
  }
  ```

---

## 3. Arquitectura del Dashboard Web (`web/`)

### 3.1 Estructura del Proyecto
- **`index.html`:** Layout responsivo construido con HTML5 semántico, adaptado para pantallas móviles y desktop.
- **`style.css`:** Sistema de diseño moderno con variables CSS, dark mode, glassmorphism y animación de estado.
- **`app.js`:** Lógica de cliente en JavaScript nativo que se conecta vía WebSockets / Firebase Realtime Database.

### 3.2 Componentes e Interacción
- **Indicadores Numéricos (Cards):** Despliegan caudal instantáneo ($\text{L/min}$), temperatura ($^\circ\text{C}$) y apertura de válvula ($\%$).
- **Gráficos Dinámicos:** Gráficos temporales interactivos alimentados en tiempo real.
- **Alertas de Fallas:** Renderizado dinámico de tarjetas de advertencia cuando el flag de diagnóstico `auto_calibrator` indica `WARN` o `ALERT`.

# Resumen Ejecutivo Visual: Sistema Inteligente de Medición y Control de Agua

## 🎯 ¿Qué hace el sistema?
Es un **medidor y regulador inteligente de caudal residencial** embebido en FPGA. Su función es medir con precisión de laboratorio la cantidad de agua que pasa y regular una electroválvula automáticamente para mantener un flujo constante, sin importar variaciones de temperatura ni cambios bruscos de presión en la red pública.

---

## 💡 Las 3 Ideas Clave del Funcionamiento

### 1. Adquisición Multisensorial Inmune al Ruido
- **Caudal (Sensor Hall YF-S201):** Convierte el paso del agua en pulsos eléctricos. La FPGA cuenta los pulsos y los filtra digitalmente (EMA) para eliminar turbulencias.
- **Temperatura (PT100 + ADS1115):** Mide la temperatura del agua a 16 bits vía I2C. Aplica un **Filtro de Kalman 1D** en la FPGA para cancelar ruido eléctrico y térmico.

```
[Agua Fluyendo] ───> [ Sensor Hall ] ───────> [ Filtro EMA ] ─────────> Caudal Limpio
[Temp. Agua]   ───> [ PT100 + ADC I2C ] ───> [ Filtro Kalman 1D ] ───> Temp. Limpia
```

---

### 2. Cerebro Embebido en FPGA (Control Híbrido)
- **Supervisor Difuso (Takagi-Sugeno):** Analiza en tiempo real el error de flujo. Si hay perturbaciones bruscas, recalcula dinámicamente los parámetros del controlador.
- **Controlador FOPID (PID Fraccionario):** Modula la apertura de la electroválvula por **PWM (1ms a 2ms)**. Al ser fraccionario, responde sin sobreimpulsos destructivos (evita el *golpe de ariete* en tuberías).

```
   ┌─────────────────────────────────────────────────────────────────┐
   │                        SUPERVISOR DIFUSO                        │
   │            (Evalúa perturbaciones y ajusta ganancias)           │
   └────────────────────────────────┬────────────────────────────────┘
                                    │ ΔKp, ΔKi, ΔKd
                                    ↓
CaudalDeseado ──(+)─> Error ──> [ FOPID Core ] ──> [ PWM ] ──> [ Electroválvula ]
                 ▲                                                    │
                 └────────────────── [ Feedback Caudal ] ─────────────┘
```

---

### 3. Telemetría y Monitoreo IoT en Tiempo Real
- **FPGA a ESP32 (Local):** La FPGA empaqueta el caudal, temperatura y estado de diagnóstico en tramas UART a 115200 baudios con validación de errores **CRC-8**.
- **ESP32 a la Nube (Cloud):** El ESP32 publica los datos vía **MQTT sobre TLS (Puerto 8883)** hacia un **Dashboard Web interactivo**, permitiendo al usuario observar gráficos y alertas en tiempo real.

```
[ FPGA (MAX 10) ] ──(UART + CRC8)──> [ ESP32 Gateway ] ──(MQTT / TLS)──> [ Dashboard Web / Nube ]
```

---

## 📊 Métricas Clave de Desempeño
- **Tiempo de Respuesta:** Estabilización en **15.0 ms** frente a cambios drásticos de caudal.
- **Seguridad e Integridad:** Cero sobreimpulso peligroso (Overshoot < 25% acotado), evitando fallas mecánicas.
- **Precisión:** Inmunidad térmica continua entre $0^\circ\text{C}$ y $100^\circ\text{C}$ mediante compensación física en hardware.

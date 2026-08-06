# Análisis Crítico Especializado: Arquitectura del Sistema de Control de Caudal con FOPID Difuso

Como diseñador de sistemas embebidos, he revisado exhaustivamente los cinco informes técnicos. A continuación presento una crítica estructurada identificando vulnerabilidades, ineficiencias y oportunidades de optimización en cada capa del sistema.

---

## 1. Capa de Sensado y Acondicionamiento Analógico

### 1.1 Puente de Wheatstone: Problema de Autocalentamiento

**Crítica:** El informe de potencia menciona una fuente regulada de 3.3 V para el puente, pero **no especifica la corriente de excitación del PT100**.

- A 0 °C: $I_{PT100} = \frac{3.3\text{V}}{100\,\Omega + R_{\text{puente}}} \approx 16.5\text{ mA}$ (si el brazo de referencia es 100 Ω).
- **Potencia disipada:** $P = I^2 R = (16.5\text{ mA})^2 \cdot 100\,\Omega \approx 27\text{ mW}$.

La norma IEC 60751 establece que la corriente máxima recomendada para PT100 clase A es **1 mA** (típicamente 0.3–1 mA) para evitar autocalentamiento superior a 0.1 °C. Con 16.5 mA, el error por autocalentamiento puede superar **1–3 °C** dependiendo del medio (aire vs. agua), invalidando la incertidumbre expandida declarada de ±0.184 °C.

**Recomendación:**
- Implementar fuente de corriente constante de **250–500 µA** (ej. REF200 o LM334) en lugar de excitación por voltaje directo.
- O usar excitación pulsada (ratiométrica) sincronizada con el muestreo del ADC para reducir la potencia promedio.

### 1.2 Filtro Anti-Aliasing: Margen Insuficiente

**Crítica:** El filtro RC de primer orden con $f_c = 1.59$ Hz para una tasa de muestreo de 10 Hz cumple Nyquist ($f_s/2 = 5$ Hz), pero:

- Un filtro de **primer orden** tiene una pendiente de atenuación de solo **−20 dB/década**.
- A 5 Hz (frecuencia de Nyquist), la atenuación es: $A = \frac{1}{\sqrt{1+(5/1.59)^2}} \approx -10.4\text{ dB}$ (solo atenúa al 30%).
- A 50 Hz (interferencia de red), la atenuación es: $\approx -30\text{ dB}$ (3.1% de amplitud residual).

Esto significa que **ruido de línea de 50/60 Hz puede plegarse** como alias dentro de la banda de interés, corrompiendo la lectura del ADC.

**Recomendación:**
- Implementar un filtro **Sallen-Key de segundo orden** (Butterworth, $f_c = 2$ Hz) con pendiente de −40 dB/década.
- O sobremuestrear a 80–160 Hz y aplicar diezmado digital en la FPGA, relajando el requisito analógico.

### 1.3 ADC ADS1115: Resolución Efectiva vs. Declarada

**Crítica:** Se declara cuantización de 16 bits con $u_{B2} = 125\,\mu\text{V}/\sqrt{12}$. Sin embargo:

- El ADS1115 a 10 Hz (SPS mínimo) tiene **ENOB ≈ 15 bits** típicos, pero a tasas mayores cae a 13–14 bits.
- La ganancia del INA122 mapea 0–100 °C a 0–3.3 V. Con $R_G$ calculada: $G = 5 + 200k/R_G$. Para un span de $\Delta V_{PT100} \approx 39\text{ mV}$ (0→100 °C con 1 mA), se necesita $G \approx 85$, lo que implica $R_G \approx 2.5\text{ k}\Omega$.
- El ruido del INA122 a $G=85$ es $\approx 0.8\,\mu\text{V}/\sqrt{\text{Hz}} \cdot \sqrt{5\text{ Hz}} \approx 1.8\,\mu\text{V}$, equivalente a $\approx 0.005\text{ °C}$. Aceptable, pero **no se menciona el ruido térmico de Johnson-Nyquist** de las resistencias del puente ($\sqrt{4kTRB} \approx 40\text{ nV}/\sqrt{\text{Hz}}$ para 100 Ω), que es despreciable. El problema real es el **ruido 1/f del amplificador** a bajas frecuencias.

**Recomendación:**
- Especificar el **ENOB real medido** con entradas cortocircuitadas.
- Considerar un ADC sigma-delta de mayor resolución (ADS1256, 24 bits) si se requiere resolver <0.01 °C.

---

## 2. Capa de Procesamiento Digital (FPGA)

### 2.1 Linealización PT100: Aproximación Lineal por Tramos

**Crítica:** Se usa una única aproximación lineal:
$$T_{Q8.8} = \frac{(ADC_{raw} - ADC_{offset}) \cdot 1882}{2^{10}}$$

Esto implica un **único segmento lineal** para todo el rango 0–100 °C. El error declarado es <0.05%, pero:

- La no-linealidad real del PT100 en 0–100 °C produce una desviación máxima de $\approx 0.3\text{ °C}$ respecto a una línea recta.
- Con un solo tramo, el error máximo es $\approx 0.3\text{ °C}$, **no 0.05 °C**.
- Para lograr 0.05% (≈0.05 °C a 100 °C), se necesitarían **mínimo 4–8 tramos** con interpolación lineal entre ellos.

**Recomendación:**
- Implementar una **LUT de 16–32 puntos** con interpolación lineal entre segmentos (costo: ~50 LUTs adicionales).
- O usar la fórmula cuadrática completa con una aproximación de Taylor de $\sqrt{}$ (método Newton-Raphson, 3 iteraciones en Q16.16, ~200 ciclos de latencia).

### 2.2 Filtro de Kalman: Parámetros Fijos y Modelo Simplificado

**Crítica:** El filtro asume:
- Modelo de estado: $\hat{x}_{k|k-1} = \hat{x}_{k-1|k-1}$ (random walk, sin dinámica).
- $Q = 0.05$ y $R = 0.40$ **constantes**.

Problemas:
1. **Q fijo:** Si la temperatura cambia rápidamente (ej. apertura de válvula con agua caliente), $Q=0.05$ es demasiado bajo → el filtro **no sigue la dinámica real** (lag excesivo).
2. **R fijo:** Si el ruido del ADC varía con la temperatura (ruido térmico proporcional a $\sqrt{T}$), R debería adaptarse.
3. **Ausencia de detección de outliers:** Un pico EMI puede corromper $z_k$ y el filtro lo integrará lentamente.

**Recomendación:**
- Implementar **Adaptive Kalman Filter (AKF)** con estimación en línea de R mediante ventana deslizante de innovaciones: $\hat{R}_k = \frac{1}{W}\sum_{i=k-W}^{k}(z_i - \hat{x}_{i|i-1})^2$.
- Añadir **gate de innovación**: si $|z_k - \hat{x}_{k|k-1}| > 3\sqrt{P_{k|k-1}+R}$, descartar la medición.
- Costo adicional: ~30 LUTs y 2 DSPs.

### 2.3 Formato Q8.8 para Temperatura: Resolución Insuficiente

**Crítica:** Q8.8 tiene resolución de $1/256 \approx 0.0039\text{ °C}$. Aunque parece suficiente para ±0.184 °C de incertidumbre:

- El **rango útil** es [-128, +127.996]. Para temperaturas industriales (ej. -40 a +150 °C), Q8.8 **se desborda**.
- La multiplicación en la linealización: $(ADC_{raw} - offset) \cdot 1882$ puede exceder 16 bits si $ADC_{raw}$ es de 16 bits. Se necesita **acumulador de 32 bits mínimo**.

**Recomendación:**
- Migrar temperatura a **Q12.12 o Q16.16** (ya usado en Kalman, unificar formato).
- Verificar que todas las multiplicaciones usen los bloques DSP de 18×18 bits del MAX 10, no lógica discreta.

### 2.4 Control FOPID: Aproximación de Oustaloup y Estabilidad

**Crítica:** Se usa Oustaloup con $\lambda = \mu = 0.5$ y filtros Biquad en Q2.14.

- **Q2.14** tiene rango [-2, +1.9999] y resolución $2^{-14} \approx 6.1 \times 10^{-5}$.
- Los coeficientes de Oustaloup para $\alpha = 0.5$ en el rango de frecuencias $[\omega_b, \omega_h]$ pueden tener **polos y ceros muy separados** (condicionamiento numérico pobre).
- En Q2.14, un coeficiente como $a_1 = -1.9998$ está al borde del rango → **riesgo de overflow y ciclos límite**.
- No se especifica el **orden N** de la aproximación. Para $N=3$ (7 polos/ceros), se necesitan 3 biquads en cascada. Cada uno introduce retardo de grupo y posible **inestabilidad si la fase excede -180°** en la frecuencia de cruce.

**Recomendación:**
- Validar la estabilidad con **análisis de margen de fase/ganancia** en lazo cerrado con la planta FOPDT discretizada.
- Usar **Q4.12 o Q6.10** para coeficientes IIR (mayor rango dinámico).
- Implementar **saturación y anti-windup** en la salida del FOPID antes del PWM.
- Considerar la aproximación de **Carlson** o **CRONE** como alternativa con mejor condicionamiento numérico.

### 2.5 Supervisor Difuso: Latencia y Granularidad

**Crítica:** 9 reglas con 3 MFs triangulares. Latencia de 3 ciclos (60 ns).

- **3 MFs es muy grueso:** Solo N/Z/P. Para un sistema con no-linealidades fuertes (válvula con histéresis, golpe de ariete), se necesitan **mínimo 5 MFs** (NB/NS/Z/PS/PB) → 25 reglas.
- **Defuzzificación por promedio ponderado (orden 0):** Los consecuentes $c_i$ son constantes. Esto no permite **adaptación fina** del ajuste de ganancias.
- **No se menciona normalización:** ¿Cómo se mapean $e(k)$ y $\Delta e(k)$ al universo de discurso [-1, +1]? Si el error es 5 L/min y el universo es [-1,1], se necesita un **factor de escala adaptativo**.

**Recomendación:**
- Expandir a **5×5 = 25 reglas** con consecuentes de orden 1 (Takagi-Sugeno lineal): $c_i = a_i \cdot e + b_i \cdot \Delta e + c_i$.
- Implementar **factores de escala auto-ajustables** basados en el error máximo histórico.
- Costo: ~100 LUTs adicionales, latencia ~8 ciclos (160 ns), aún aceptable.

---

## 3. Capa de Comunicación y Firmware IoT

### 3.1 Trama UART: Overhead y Robustez

**Crítica:** Trama de 15 bytes con 3 bytes reservados (20% de overhead inútil).

- **CRC-8 MAXIM** detecta errores de 1 bit y ráfagas cortas, pero **no protege contra reordenamiento de bytes** o pérdida de sincronismo.
- Si se pierde un byte, el parser puede **desincronizarse** y leer el CRC en la posición incorrecta, aceptando tramas corruptas.
- **No hay número de secuencia** (sequence number) para detectar tramas perdidas o duplicadas.

**Recomendación:**
- Añadir **byte de longitud** y **número de secuencia** (1 byte).
- Implementar **máquina de estados de sincronización** en el firmware ESP32: buscar HEADER → validar longitud → verificar CRC → si falla, re-sincronizar.
- Reducir RESERVED a 1 byte y usar los 2 bytes liberados para **timestamp o checksum adicional**.

### 3.2 MQTT sobre TLS: Consumo y Latencia

**Crítica:** QoS 1 (at least once) con TLS 1.2 en ESP32.

- **TLS 1.2** requiere handshake de ~2–3 KB de RAM y ~50 ms de latencia en reconexión.
- **QoS 1** implica almacenamiento de mensajes pendientes en RAM. Si el ESP32 se reinicia, se pierden.
- **No se menciona MQTT-SN o CoAP** como alternativas para redes inestables.
- El payload JSON es **ineficiente**: `{"flow":10.25,"temp":21.40,...}` ocupa ~80 bytes. Con CBOR o MessagePack se reduciría a ~30 bytes.

**Recomendación:**
- Migrar a **TLS 1.3** (0-RTT en reconexión, menor overhead).
- Usar **QoS 0** para telemetría periódica (la pérdida de una muestra cada 1 s es aceptable) y QoS 1 solo para alertas.
- Serializar en **CBOR** (RFC 8949) para reducir ancho de banda y parsing en el broker.
- Implementar **buffer circular en flash** para almacenar métricas durante caídas de red (store-and-forward).

### 3.3 FreeRTOS: Asignación de Núcleos y Prioridades

**Crítica:** Core 0 para red, Core 1 para UART.

- El **stack TCP/IP de lwIP** en ESP-IDF corre por defecto en Core 0, pero las interrupciones Wi-Fi también. Si hay tráfico intenso (ej. OTA update), la tarea MQTT puede **bloquear el procesamiento de red**.
- La tarea UART en Core 1 con DMA es correcta, pero **no se menciona el uso de colas (queues) entre tareas**. Si la cola se llena, se pierden tramas.
- **No hay watchdog por tarea** (Task Watchdog Timer). Si la tarea MQTT se bloquea en un `select()` infinito, el sistema no se recupera.

**Recomendación:**
- Configurar **Task WDT** con timeout de 5 s por tarea crítica.
- Usar **colas con prioridad** y política de descarte de tramas antiguas (head-drop) si la cola supera 80%.
- Aislar la tarea MQTT en una **máquina de estados finita** con timeouts explícitos en cada transición (CONNECT → SUBSCRIBE → PUBLISH → IDLE).

---

## 4. Capa de Potencia y Protección

### 4.1 Optoacoplador PC817: Velocidad y CTR

**Crítica:** El PC817 tiene un **Current Transfer Ratio (CTR) de 50–600%** y tiempo de conmutación $t_{on}/t_{off} \approx 18\,\mu\text{s}$.

- Para PWM a **1 kHz** (período 1 ms), 18 µs de retardo implica **1.8% de error en el duty cycle**.
- El CTR degrada con la temperatura y la edad. Tras 5 años, el CTR puede caer un 30%, provocando **conmutación incompleta del MOSFET** (zona lineal → sobrecalentamiento).

**Recomendación:**
- Reemplazar por **optoacoplador de puerta rápida** (HCPL-0314, $t_{pd} < 100\text{ ns}$) o **driver de puerta aislado** (Si8233).
- O usar **acoplamiento magnético** (transformador de puerta) para eliminar degradación por envejecimiento del LED.

### 4.2 MOSFET IRLZ44N: Selección Subóptima para 12 V

**Crítica:** El IRLZ44N es un MOSFET de **nivel lógico** ($V_{GS(th)} \le 2.0\text{ V}$), pero:

- $R_{DS(on)} = 22\text{ m}\Omega$ está especificado a $V_{GS} = 5.0\text{ V}$.
- Con salida de optoacoplador a 12 V y $R_{GS}$ de pull-down, el MOSFET se satura correctamente. **Pero** la carga inductiva de 1.5 A genera $V_{DS} = I \cdot R_{DS(on)} = 33\text{ mV}$, despreciable.
- El problema real es la **carga de puerta** ($Q_g \approx 36\text{ nC}$). Con $R_{gate} = 220\,\Omega$, el tiempo de subida es $t_r \approx R_g \cdot C_{iss} \approx 220 \cdot 1.5\text{ nF} = 330\text{ ns}$, aceptable para 1 kHz.

**Recomendación:**
- Añadir **resistencia de puerta de 10–47 Ω** (no 220 Ω) para reducir tiempos de conmutación y pérdidas por transición.
- Incluir **diodo TVS bidireccional** (SMBJ16A) en paralelo con la bobina para limitar picos a <16 V, complementando el 1N4007.

### 4.3 Tierra en Estrella: Implementación Física

**Crítica:** Se menciona topología de tierra en estrella (Agnd, Dgnd, Pgnd), pero:

- En una PCB de **2 capas**, la tierra en estrella es casi imposible de rutear sin crear **bucles de tierra** que actúen como antenas de EMI.
- La separación Agnd/Dgnd debe unirse en **un solo punto bajo el ADC** (ADS1115), no en el conector de alimentación.

**Recomendación:**
- Diseñar PCB de **4 capas** con plano de tierra sólido (no estrella) y separación analógica/digital por **partición del plano**, no por trazos.
- Usar **ferritas** (BLM18AG) en las líneas de alimentación analógica, no solo condensadores.

---

## 5. Capa Metrológica y Validación

### 5.1 Incertidumbre Tipo B: Tolerancia PT100 Clase A

**Crítica:** Se calcula $u_{B1} = \frac{0.15 + 0.002|T|}{\sqrt{3}} \approx 0.09\text{ °C}$.

- Esto asume distribución **rectangular** (factor $\sqrt{3}$), correcto para tolerancia de fabricación.
- **Pero** no se incluye la **deriva a largo plazo** del PT100 (típicamente 0.05 °C/año a 100 °C).
- Tampoco se incluye el **error por autocalentamiento** (crítico, ver sección 1.1).
- La incertidumbre del **puente de Wheatstone** (tolerancia de resistencias de referencia, 0.1% típico) contribuye $\approx 0.1\text{ °C}$ adicionales.

**Recomendación:**
- Recalcular $u_c$ incluyendo:
  - $u_{B3}$: Deriva anual del PT100 (0.05 °C / $\sqrt{3}$).
  - $u_{B4}$: Tolerancia de resistencias del puente (0.1% → 0.1 °C / $\sqrt{3}$).
  - $u_{B5}$: Autocalentamiento (estimado 0.3 °C / $\sqrt{3}$ si no se corrige).
- La incertidumbre real probablemente sea **$U \approx \pm 0.4\text{ °C}$**, no ±0.184 °C.

### 5.2 Validación del Filtro de Kalman

**Crítica:** Se declara $s(\bar{T}) < 0.02\text{ °C}$ como incertidumbre Tipo A.

- Esto es la **desviación estándar de la media** de la salida del Kalman, pero **no valida la exactitud** (bias).
- Un filtro de Kalman puede converger a un valor **sesgado** si el modelo es incorrecto (ej. Q demasiado bajo).

**Recomendación:**
- Realizar **ensayo de trazabilidad metrológica** con patrón de temperatura (baño termostático, incertidumbre 0.01 °C) en 5 puntos (0, 25, 50, 75, 100 °C).
- Calcular **error máximo permitido (MPE)** y verificar que $|T_{medida} - T_{patrón}| < U$ en todos los puntos.

---

## 6. Arquitectura Global y Optimizaciones Transversales

### 6.1 Diagrama de Flujo de Datos Crítico

```
PT100 → Puente → INA122 → RC Filter → ADS1115 → I2C → FPGA
                                                      ↓
                                              Kalman + Linealización
                                                      ↓
                                              FOPID + Fuzzy Supervisor
                                                      ↓
                                              PWM → Opto → MOSFET → Válvula
                                                      ↓
                                              UART → ESP32 → MQTT → Cloud → Web
```

**Cuello de botella identificado:** El bus I2C a 100 kHz limita la tasa de muestreo. Una lectura de 16 bits del ADS1115 requiere ~9 bytes (dirección + comando + datos) × 9 bits/byte × 10 µs/bit ≈ **810 µs por muestra** → máximo 1.2 kHz. A 10 Hz es holgado, pero si se desea sobremuestrear a 160 Hz (ver sección 1.2), I2C se satura.

**Recomendación:**
- Migrar a **SPI** (ADS1115 no tiene SPI, usar ADS1118 o ADS1256) para tasas >100 Hz.
- O mantener I2C a **400 kHz** (Fast-mode) si el layout lo permite (trazos <10 cm, pull-ups de 2.2 kΩ).

### 6.2 Consumo Energético Global

**Crítica:** No se analiza el consumo total del sistema.

- FPGA MAX 10: ~200 mW (típico con 1,600 LUTs activas).
- ESP32 con Wi-Fi + TLS: ~240 mW (transmisión continua).
- Electroválvula: $12\text{ V} \times 1.5\text{ A} = 18\text{ W}$ (dominante).
- Acondicionamiento: ~50 mW.

**Recomendación:**
- Implementar **modo de bajo consumo** en la FPGA: apagar bloques DSP no usados mediante clock gating.
- En el ESP32, usar **modem-sleep** de Wi-Fi (DTIM=3) para reducir consumo promedio a ~15 mW durante idle.
- Para la válvula, considerar **PWM a 20 kHz** (inaudible) en lugar de 1 kHz para reducir ruido acústico y ripple de corriente.

### 6.3 Seguridad Funcional y Ciberseguridad

**Crítica:** No se menciona:

- **Protección contra escritura no autorizada** de parámetros del FOPID vía MQTT.
- **Firmware signing** (Secure Boot) en el ESP32.
- **Encriptación de la UART** entre FPGA y ESP32 (un atacante con acceso físico puede inyectar tramas).
- **Límites de seguridad hardware** (ej. temperatura máxima de 60 °C para agua sanitaria, anti-escaldado).

**Recomendación:**
- Implementar **Secure Boot + Flash Encryption** en ESP32.
- Añadir **autenticación por token HMAC** en comandos MQTT de escritura.
- En la FPGA, incluir **límites duros no configurables** (hardware watchdog) que cierren la válvula si $T > 60\text{ °C}$ o $P > 10\text{ bar}$, independientemente del software.

---

## 7. Resumen de Prioridades de Mejora

| # | Mejora | Impacto | Costo | Prioridad |
|---|--------|---------|-------|-----------|
| 1 | Corriente de excitación PT100 <1 mA | Elimina error de 1–3 °C | Bajo (LM334) | **CRÍTICA** |
| 2 | Filtro anti-aliasing de 2º orden | Reduce ruido 50 Hz en 20 dB | Bajo (RC+opamp) | **CRÍTICA** |
| 3 | Linealización multi-tramo (LUT) | Reduce error de 0.3 °C a <0.05 °C | Medio (50 LUTs) | **ALTA** |
| 4 | Kalman adaptativo + gate de outliers | Robustez ante EMI y dinámica rápida | Medio (30 LUTs) | **ALTA** |
| 5 | Recalcular incertidumbre GUM real | Evita declarar ±0.184 °C incorrecto | Bajo (análisis) | **ALTA** |
| 6 | Optoacoplador rápido (HCPL-0314) | Reduce error de PWM en 1.8% | Bajo | **MEDIA** |
| 7 | CBOR + TLS 1.3 + QoS 0 | Reduce latencia y ancho de banda 60% | Medio (firmware) | **MEDIA** |
| 8 | Supervisor difuso 5×5 (25 reglas) | Mejor adaptación no-lineal | Medio (100 LUTs) | **MEDIA** |
| 9 | PCB 4 capas con plano de tierra | Reduce EMI y ruido analógico | Alto (rediseño) | **MEDIA** |
| 10 | Secure Boot + HMAC + límites HW | Ciberseguridad y seguridad funcional | Alto | **ALTA** |

---

## 8. Conclusión

El sistema presenta una arquitectura **ambiciosa y técnicamente sólida en su concepción**: la combinación de FOPID con supervisor difuso, Kalman en FPGA y trazabilidad metrológica GUM es poco común en sistemas embebidos de esta escala. Sin embargo, existen **inconsistencias críticas entre las especificaciones declaradas y la implementación física**:

1. **El autocalentamiento del PT100 invalida la incertidumbre metrológica declarada.**
2. **La linealización de un solo tramo no cumple el error del 0.05% anunciado.**
3. **El filtro anti-aliasing de primer orden es insuficiente para rechazo de 50 Hz.**
4. **La aproximación de Oustaloup en Q2.14 está al borde de la inestabilidad numérica.**

Corrigiendo estos cuatro puntos, el sistema pasaría de ser un **prototipo de laboratorio** a un **producto industrializable con certificación metrológica y de seguridad funcional**.

¿Deseas que profundice en alguno de estos puntos con ecuaciones de diseño, código RTL de ejemplo o diagramas esquemáticos?

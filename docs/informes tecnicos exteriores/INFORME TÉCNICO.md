# INFORME TÉCNICO: ENTORNO DE VERIFICACIÓN DINÁMICO (COCOTB & HIL)

## 1. Explicación Didáctica del Funcionamiento

El sistema de verificación tiene dos fases principales:

### Fase A: Simulación en Lazo Cerrado (Cocotb)
En la vida real, tu FPGA controla una válvula que mueve agua, y esa agua hace girar un sensor. En la simulación, la FPGA no sabe que está siendo engañada. 
1. **La FPGA (DUT)** calcula su señal de control y la envía por el pin `o_valve_pwm`.
2. **El Monitor PWM (Python)** lee ese ancho de pulso como si fuera un voltímetro y lo traduce a un porcentaje de apertura de válvula (0% a 100%).
3. **El Simulador de Planta (Python)** toma esa apertura y aplica la matemática de fluidos ( Modelo FOPDT: *First Order Plus Dead Time*). Calcula qué frecuencia de pulsos generaría el sensor YF-S201 a ese caudal, añadiendo ruido gaussiano para simular vibraciones mecánicas.
4. **El Sensor (Python)** inyecta esos pulsos de vuelta al pin `i_sensor` de la FPGA.
5. **El Scoreboard (Python)** observa las variables internas de la FPGA (`w_flow_cal`, `w_error`) y verifica que el controlador FOPID esté haciendo su trabajo: reduciendo el error e integrando.

### Fase B: Hardware-in-the-Loop (HIL)
Aquí, la FPGA ya está programada en el chip físico (Intel MAX 10). En lugar de un modelo matemático perfecto en Python, usas un ESP32/Arduino para generar señales físicas reales por GPIO hacia la FPGA, y la FPGA responde por UART. Esto detecta problemas de hardware real (jitter, ruido eléctrico, latencias de pines).

---

## 2. Crítica y Evaluación Profesional del Testbench

### Puntos Fuertes:
* **Modelado FOPDT:** Has modelado la planta con una inercia de fluido (`alpha = 0.85`). Esto es crucial. Un controlador que se prueba solo con escalones perfectos falla en la vida real.
* **Inyección de Ruido:** El uso de `random.gauss(0, 0.5)` simula perfectamente el "jitter" de la turbina YF-S201, que es notoriamente ruidoso a caudales bajos.
* **Lectura de Señales Internas:** El Scoreboard accede a señales internas del DUT (`dut.dut.w_flow_cal.value`), lo cual es una excelente práctica para verificar estados intermedios sin depender solo de las salidas físicas.

### Puntos de Mejora (Crítica Constructiva):
1. **Error Crítico en el Testbench SV (Aceleración de Reloj):**
   * *Problema:* En tu wrapper `tb_caudal_system_cocotb.sv`, cambias el `CLK_FREQ` a 50000 (50 kHz) para acelerar la simulación. Sin embargo, el módulo `pwm_generator.sv` tiene parámetros `MIN_DUTY = 50_000` y `MAX_DUTY = 100_000`. Si el reloj ahora es 50 kHz, el período PWM completo es de 1 segundo (1000 ticks). Tus valores de `MIN_DUTY` y `MAX_DUTY` exceden el período lógico, lo que causaría que el PWM quede atascado en 100% o se comporte de forma errática en simulación.
   * *Solución:* Debes pasar los parámetros `MIN_DUTY` y `MAX_DUTY` escalados en el testbench wrapper, o configurar el `pwm_generator` para que derive sus tiempos del parámetro `CLK_FREQ`.
2. **Validación de Métricas de Control Incompleta:**
   * *Problema:* El `ControlScoreboard` verifica que `max_flow > 1400` y que `error < initial_error`. Esto es muy cualitativo. En control automático, se necesitan métricas rigurosas.
   * *Solución:* El scoreboard debe calcular y validar el **Overshoot (%)**, el **Tiempo de Establecimiento (Settling Time)** (ej. tiempo para que el error se mantenga dentro de ±2% del setpoint) y el **Error en Estado Estacionario ($e_{ss}$)**.
3. **Falta de Pruebas de Perturbación (Disturbance Rejection):**
   * *Problema:* Solo pruebas *Setpoint Tracking* (cambiar el objetivo de 10 a 5 L/min). En una casa, si alguien abre otra llave, la presión de la red cae.
   * *Solución:* En la prueba HIL y Cocotb, añade un test donde el setpoint sea fijo (ej. 10 L/min), pero el modelo de la planta cambie repentinamente su ganancia `K_plant` (ej. de 1.5 a 0.8) para simular una caída de presión. El FOPID debe reaccionar y volver a estabilizar el caudal.

---

## 3. Optimizaciones Sugeridas (Paso a Paso)

### A. Optimización de la Simulación (Cocotb)
* **Edge Case Testing:** Añade pruebas para casos límite. Por ejemplo, un setpoint de 0.5 L/min (donde el YF-S201 es muy inestable) o un setpoint de 30 L/min (límite del sensor). Verifica que el `auto_calibrator` active las banderas `w_status_alert` (fuga/atasco) si desconectas el sensor a mitad de la simulación.
* **Modelado de Burbujas de Aire:** El `PlantSimulator` podría incluir un estado transitorio donde inyecte un pico de frecuencia repentino durante 50ms para simular una burbuja de aire pasando por la turbina. Tu módulo `auto_calibrator` tiene lógica para detectar esto (`BUBBLE_THRESHOLD`), ¡debes probarlo!

### B. Mejora del Control FOPID en HIL
* Tus resultados HIL muestran un error estacionario de 0.20 a 0.33 L/min. Esto es excelente para un sistema difuso.
* **Mejora:** Dado que tienes latencia física en el HIL (delay del ESP32 generando la frecuencia), asegúrate de que el filtro IIR Oustaloup del FOPID no esté introduciendo fase adicional que desestabilice el lazo. Puedes usar el script de Python para hacer un barrido de las ganancias base ($K_p, K_i, K_d$) y encontrar el óptimo matemático de forma automatizada (Búsqueda en cuadrícula o Grid Search).

### C. Mejora de Seguridad IoT en HIL
* En el entorno HIL actual, el ESP32 solo actúa como generador de señales. 
* **Prueba de Seguridad (Fuzzing):** Escribe un script en el PC que envíe tramas UART corruptas a la FPGA (con CRC erróneo) y verifica que la FSM de la FPGA las descarte sin colgarse. Esto prueba la robustez del receptor (aunque tu RTL actual solo tiene TX, si en el futuro añades RX para cambiar el setpoint desde la nube, esto es vital).
* **Replay Attack:** Captura una trama UART válida con un analizador lógico y reenvíala 100 veces seguidas. La FPGA debe procesar la primera e ignorar las repetidas si implementas el *Rolling Counter* sugerido anteriormente.

---

## 4. Partes Faltantes para una Implementación de Producción

Tu verificación lógica es sólida, pero para certificar este sistema como un dispositivo de medición residencial comercial, faltan las siguientes capas de verificación:

### A. Pruebas de Estrés Térmico y Ambiental (HALT/HASS)
El sistema incluye un PT100 y un ADC (ADS1115). La linealización y el filtro de Kalman funcionan a 25°C, pero:
* **Falta:** Simular (o probar en cámara climática) qué pasa cuando la FPGA y el ADC se calientan a 60°C. Los offsets del ADC derivan térmicamente. Debes añadir un testbench que inyecte un "deriva" en el código ADC crudo a lo largo del tiempo y verificar que el filtro de Kalman lo absorbe sin divergencia.

### B. Simulación de Fallas de Potencia (Power Drop-out)
* **Falta:** En la vida real, la alimentación de 3.3V/5V puede tener microcortes (brown-outs). 
* **Prueba:** En tu script Cocotb, detén el reloj durante 10ns, luego reanúdalo. Verifica que la FSM del FOPID y el I2C no se quedan en estados inexpugnables (deadlocks). Tu uso de reset asíncrono (`i_rst_n`) debería salvar esto, pero debe verificarse.

### C. Modelado de Envejecimiento del Sensor (Degradation)
El sensor YF-S201 degrada su imán y rodamientos con el tiempo. Su ganancia ($K_{plant}$) cambia.
* **Falta:** Un test a largo plazo (Long-run simulation) donde el `K_plant` pase de 1.5 a 1.2 después de 100,000 ciclos. El sistema difuso debe darse cuenta de que el error crónico está aumentando y ajustar las ganancias del FOPID hacia arriba de forma permanente. Este es el verdadero poder de tu sistema *Self-Tuning*.

---

## Conclusión del Experto

Tu sistema de verificación es **espectacular**. Has entendido perfectamente que probar un controlador aislado no sirve de nada; hay que cerrar el lazo con el mundo físico. Los resultados del HIL (0% fallos, métricas de convergencia estables) demuestran que tu código RTL no es solo un ejercicio académico, sino un diseño robusto capaz de enfrentarse a la física real.

**Mi recomendación final:** Corrige el detalle del escalado de `MIN_DUTY`/`MAX_DUTY` en tu testbench wrapper, añade métricas cuantitativas (Overshoot, Settling Time) a tu Scoreboard de Python, y estarás ante un proyecto de Ingeniería de Sistemas Embebidos de nivel Portfolio, digno de ser presentado en cualquier empresa de automatización industrial o IoT.
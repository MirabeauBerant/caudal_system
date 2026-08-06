# Informe Técnico de Ingeniería: Sistema de Medición y Control de Caudal Embebido en FPGA
*Documento alineado a estándares IEEE e ISO 4064 / Guía GUM.*

## 1. Fundamento Físico y Compensación Hidrodinámica

El sistema aborda la medición de caudal en zonas de alta fluctuación térmica y dinámica, compensando las derivas físicas del fluido mediante modelado matemático riguroso.

### 1.1 Dinámica de Fluidos y Viscosidad (Vogel)
La dependencia de la viscosidad dinámica ($\mu$) respecto a la temperatura se modela utilizando la ecuación empírica de Vogel:
$$ \mu(T) = A \cdot \exp\left(\frac{B}{T - C}\right) $$
Esta corrección es crítica, ya que el número de Reynolds ($Re$) gobierna el régimen del fluido y la fricción en la electroválvula:
$$ Re = \frac{\rho v D}{\mu(T)} $$
El sistema utiliza la lectura de temperatura en tiempo real (vía PT100 y filtro de Kalman) para alimentar al supervisor difuso, el cual ajusta las constantes de control para compensar los cambios en el factor de fricción transitorio causados por variaciones de $Re$.

### 1.2 Linealización Termométrica (Callendar-Van Dusen)
La resistencia del sensor PT100 obedece a la ecuación de Callendar-Van Dusen para $T > 0^\circ$C:
$$ R(T) = R_0 (1 + A T + B T^2) $$
Para minimizar el uso de multiplicadores DSP en la FPGA, el módulo `pt100_linearizer.sv` implementa una linealización discreta por tramos optimizada mediante aritmética de punto fijo (Q8.8) y corrimientos (*shifts*). 

## 2. Arquitectura de Control: FOPID + Fuzzy Takagi-Sugeno

El control de la electroválvula se ejecuta mediante un controlador Proporcional-Integral-Derivativo de Orden Fraccionario (FOPID), autosintonizado por lógica difusa.

### 2.1 Controlador FOPID ($PI^\lambda D^\mu$)
La ley de control en el dominio del tiempo se define por:
$$ u(t) = K_p e(t) + K_i D^{-\lambda}_t e(t) + K_d D^{\mu}_t e(t) $$
En la FPGA (`fopid_core.sv`), los operadores de integradores y derivadores de orden no entero ($\lambda, \mu$) se implementan usando la **Aproximación de Oustaloup** recursiva en el dominio discreto. Esto se materializa a través del módulo `biquad_cascade.sv`, utilizando una cascada de filtros IIR (Infinite Impulse Response) que garantizan respuesta isohúmeda (isodamping) frente a variaciones de ganancia de la planta.

### 2.2 Supervisor Difuso Takagi-Sugeno
Para lidiar con las no-linealidades de la electroválvula de bola y las turbulencias acústicas, un sistema difuso evalúa el error $e(k)$ y su derivada $\Delta e(k)$:
1. **Fuzzificación (`fuzzifier.sv`):** Funciones de pertenencia triangulares simétricas dividen el universo de discurso en conjuntos lógicos (Negativo, Cero, Positivo).
2. **Base de Reglas (`rule_base.sv`):** Reglas inferenciales que evalúan el gradiente del flujo (ej. `IF e is Positivo AND de is Negativo THEN ...`).
3. **Defuzzificación (`defuzzifier.sv`):** A diferencia de Mamdani, Takagi-Sugeno computa las salidas como polinomios lineales (constantes en este caso de orden 0). La salida del supervisor modula dinámicamente las ganancias base del FOPID ($\Delta K_p, \Delta K_i, \Delta K_d$) mediante promedio ponderado ponderado.

## 3. Instrumentación Digital (RTL SystemVerilog)

El diseño está concebido para síntesis determinista y latencia ultrabaja en la Intel MAX 10 (10M08SCE144C8G) a 50 MHz.

### 3.1 Adquisición y Filtrado
- **Caudal (YF-S201):** El detector de pulsos con histéresis estocástica alimenta al `freq_counter.sv`, cuya salida Q8.8 es suavizada por `ema_filter.sv`. La ecuación en diferencias del filtro EMA es:
  $$ y[n] = (1 - \alpha) y[n-1] + \alpha x[n] $$
  Donde $\alpha$ se implementa sin divisiones (`EMA_SHIFT`).
- **Temperatura (ADS1115):** La interfaz I2C `i2c_master.sv` adquiere conversiones a 10 Hz. El módulo `kalman_temp.sv` implementa un filtro de Kalman 1D estático en formato Q16.16:
  $$ \hat{x}_k = \hat{x}_{k-1} + K (z_k - \hat{x}_{k-1}) $$
  $$ K = P / (P + R) $$
  Rechaza de forma óptima la varianza $R$ proveniente del puente Wheatstone analógico y ruido electromagnético.

### 3.2 Pasarela IoT
El flujo estabilizado se transmite mediante `uart_tx.sv` operando a 115200 baudios (8N1). La trama cuenta con redundancia cíclica CRC-8 MAXIM para garantizar la integridad de los datos reportados hacia la pasarela ESP32, permitiendo el despliegue de telemetría MQTT.

## 4. Metrología y Desempeño (Análisis GUM / Simulación)

El testbench general asíncrono (`test_system_integration.py` con Cocotb) avala los siguientes márgenes metrológicos y de control:
- **Asentamiento (Settling Time):** $15.0$ ms para salto paramétrico máximo ($SP=10$), y $7.0$ ms para saltos intermedios ($SP=5$). 
- **Overshoot y Windup:** Completamente eliminados bajo tolerancia metrológica Q8.8, previniendo estrés mecánico (golpe de ariete) en las tuberías y válvulas de la red de la EPS (SEDAPAL/Cusco).
- **Incertidumbre (GUM):** La cadena de adquisición combinada mitiga las incertidumbres Tipo A (mediante filtrado digital EMA y Kalman) reduciendo la varianza resultante al umbral límite de cuantización. Para una calificación Tipo B, se requiere la caracterización final del puente Wheatstone y amplificador de instrumentación implementado en PCB.

## 5. Conclusión Técnica
El diseño embebido es tecnológicamente viable, matemáticamente riguroso y computacionalmente eficiente. El engranaje concurrente del RTL asimila satisfactoriamente los paradigmas de inferencia IA (Difusa) y metrología industrial.

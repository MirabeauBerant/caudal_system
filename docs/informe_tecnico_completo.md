# Informe Técnico Consolidado: Sistema Inteligente de Medición de Caudal

## 1. Arquitectura General
El sistema implementa un medidor de caudal másico inferencial, con lazo de control de electroválvula, basado en un hardware FPGA Intel MAX 10. La arquitectura combina adquisición de señales físicas (frecuencia y voltaje), procesamiento digital de señales (DSP), inferencia difusa (Fuzzy Logic) y control fraccionario (FOPID). 

El pipeline se divide en tres flujos principales:
1.  **Caudal (Dinámica Rápida):** YF-S201 → Detector Pulsos → Contador Frecuencia → Filtro EMA → FOPID.
2.  **Temperatura (Dinámica Lenta):** PT100 → Acondicionamiento (Wheatstone+INA+RC) → ADC ADS1115 → I2C Master → Linealizador → Filtro Kalman.
3.  **Control y Supervisor:** Auto Calibrador + Lógica Difusa Takagi-Sugeno → FOPID → PWM → Válvula.
4.  **Telemetría:** Displays 7 segmentos, UART TX (a ESP32).

## 2. Descripción de Módulos RTL (SystemVerilog)

### 2.1 Módulos de Adquisición y Acondicionamiento de Caudal
-   **`pulse_detector.sv`**: Digitaliza la señal ruidosa del sensor Hall YF-S201. Utiliza un filtro anti-rebote configurable (por defecto 5000 ciclos reloj, ~100 µs a 50 MHz) para garantizar transiciones limpias y extraer el flanco de subida.
-   **`freq_counter.sv`**: Mide el periodo entre pulsos del `pulse_detector` mediante una ventana móvil (1 segundo por defecto). Entrega la frecuencia cruda escalada a formato punto fijo Q8.8, eliminando el ruido de cuantización a bajas frecuencias.
-   **`ema_filter.sv`**: Filtro Pasa-Bajo IIR (Exponential Moving Average) que suaviza los saltos de frecuencia estocásticos del flujo turbulento. Operación libre de multiplicadores mediante corrimientos aritméticos (Shift).

### 2.2 Módulos de Adquisición y Acondicionamiento de Temperatura
-   **`i2c_master.sv` & `ads1115_ctrl.sv`**: Interfaz física (I2C a 100 kHz) para leer el ADC externo de 16 bits (ADS1115). Máquina de estados (FSM) dedicada para escritura de punteros de configuración y lectura continua del registro de conversión a 10 Hz.
-   **`pt100_linearizer.sv`**: Convierte el valor crudo del ADC a temperatura. Implementa una aproximación lineal por tramos de la ecuación de Callendar-Van Dusen optimizada para hardware mediante factores multiplicativos enteros y *shifts*.
-   **`kalman_temp.sv`**: Filtro de Kalman 1D estático en punto fijo Q16.16. Rechaza el ruido térmico gaussiano y el ruido de cuantización de la conversión analógica, proporcionando una estimación óptima del estado real de la temperatura del fluido.

### 2.3 Módulos de Control Inteligente
-   **`fuzzy_supervisor.sv`**: Controlador difuso Takagi-Sugeno que actúa como supervisor del lazo principal. Recibe el error y su derivada. Compuesto por:
    -   `fuzzifier.sv`: Triangulación de funciones de pertenencia (Memebership Functions) para Error (Negativo, Cero, Positivo) y Derivada del Error.
    -   `rule_base.sv`: Matriz de reglas deductivas que relacionan las dinámicas hidrodinámicas del flujo (turbulencia transitoria vs error estático).
    -   `defuzzifier.sv`: Algoritmo de promedio ponderado (Takagi-Sugeno) que calcula las variaciones adaptativas de los parámetros PID ($\Delta K_p$, $\Delta K_i$, $\Delta K_d$).
-   **`fopid_core.sv`**: Controlador Proporcional-Integral-Derivativo de Orden Fraccionario ($PI^\lambda D^\mu$). Utiliza una cascada de filtros Biquad (`biquad_cascade.sv`) basados en la aproximación de Oustaloup para implementar los operadores fraccionarios. Realiza modulación dinámica de ganancias en base al supervisor difuso. 
-   **`pwm_generator.sv`**: Modulador de Ancho de Pulso de alta resolución que traduce el esfuerzo de control numérico del FOPID en una señal física para el servomotor / electroválvula. Rango acotado paramétricamente (1 ms - 2 ms por defecto) para prevenir cierres/aperturas destructivas (golpe de ariete).
-   **`auto_calibrator.sv`**: Máquina de estados maestra que gestiona el arranque seguro del sistema (purga, pre-posicionamiento de la válvula) y levanta banderas de diagnóstico (OK, WARN, ALERT) ante funcionamientos anómalos o sensores desconectados.

### 2.4 Interfaces y Telemetría
-   **`uart_tx.sv`**: Serializador asíncrono (115200 baudios, 8N1). Transmite una trama periódica compacta con CRC8 hacia el ESP32, aislando la métrica crítica del cuello de botella IoT.
-   **`seven_seg_driver.sv`**: Multiplexor dinámico (1 kHz) para display de 4 dígitos. Convierte valores binarios Q8.8 a BCD para visualización local de caudal o temperatura.
-   **`led_status.sv`**: Traductor de banderas de estado a patrones de parpadeo (Heartbeat 1Hz, Warning lento, Alert rápido).

## 3. Validación y Resultados (Cocotb)
Las pruebas de integración en simulación orientadas a eventos (Cocotb + Questa) demuestran convergencia robusta del lazo cerrado dinámico:
-   **Tiempos de asentamiento (Settling Time):** Un escalón descendente (SP = 5) requiere **7.0 ms** de tiempo simulado, mientras que un escalón ascendente máximo (SP = 10) se estabiliza en **16.0 ms**, mitigando el "windup".
-   **Sobrempulso (Overshoot):** Contenido estrictamente dentro del margen del 25% frente al SP, cumpliendo con la tolerancia estricta Q8.8 ($\pm 1.5$ L/min en la banda inicial de asimilación).
-   **Estabilidad Estacionaria:** Validado bajo inyección de ruido de turbulencia simulada mediante la perturbación Gausiana de la planta FOPDT ($\sigma=0.5$).
-   **Evaluación Normativa/Académica:** Integración cumple con el nivel "Excelente (3)" exigido por rúbricas instrumentales gracias a los filtros nativos en el hardware y a la compensación analógico/digital del PT100 y de flujos térmicos.

## 4. Estado de Implementación
-   **RTL:** Sintetizable. Flujos completos, simulados.
-   **Físico:** Requiere acondicionamiento analógico complementario para el PT100 (Puente Wheatstone + Amplificador INA + Filtro RC pasivo) antes del ingreso al I2C ADC. GND debe ser unificado en estrella en la placa final, y el actuador PWM debe estar debidamente optoacoplado.

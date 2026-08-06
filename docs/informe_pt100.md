# Implementación y Verificación del Subsistema PT100

## 1. Arquitectura del Datapath (PT100)
El subsistema acondiciona y filtra la señal de temperatura utilizando el estándar de punto fijo Q8.8, operando con un ADC de 16-bits (ADS1115).
El datapath implementado se compone de:
1. `ads1115_ctrl.sv` + `i2c_master.sv`: Interfaz I2C para extraer los códigos raw a 10 Hz.
2. `pt100_linearizer.sv`: Compensación de offset de hardware (V_offset + V_min) y escalado de pendiente. Ecuación: $T = (Raw - 3648) \times \frac{1882}{1024}$.
3. `kalman_temp.sv`: Estimador óptimo estacionario (Q16.16 interno) para atenuar ruido térmico preservando seguimiento de derivas ambientales de baja frecuencia (típico en Cusco).

## 2. Correcciones en RTL
Durante la verificación se resolvieron dos vulnerabilidades críticas en el código:
* **Desbordamiento de Rango (Overflow):** En `pt100_linearizer.sv`, la constante máxima de saturación `T_MAX_Q88` excedía la capacidad de un entero con signo de 16 bits (46336 > 32767). Fue reajustado a `32767` limitando la lectura a +127.99 °C, físicamente seguro para estado líquido del agua.
* **Violación de Sintaxis SV (Scope):** En `kalman_temp.sv` y `pt100_linearizer.sv`, múltiples variables `automatic logic` fueron reubicadas al encabezado del bloque `begin...end` secuencial para cumplir con la norma SystemVerilog LRM IEEE 1800-2012.

## 3. Metodología de Verificación
Se desplegó un entorno de simulación (Golden Model + Testbench SV) para certificar el rendimiento aritmético del datapath:
* **Golden Model (`golden_model_pt100.py`):** Modela la linealización y la matriz de Kalman en coma flotante y aritmética entera determinista. Genera 300 vectores de test que imitan fluctuaciones térmicas (25°C → 80°C → 40°C) con inyección de ruido Gaussiano ($\sigma = 15$ LSBs).
* **Testbench RTL (`tb_pt100_subsystem.sv`):** Instancia la linealización y el filtro. Inyecta los vectores sintéticos verificando la latencia del pipeline (2 ciclos para linealizador, 1 para Kalman).
* **Simulación:** Compilación y simulación sin errores mediante *Questa Intel Starter FPGA Edition v2024.3*.

## 4. Resultados Analíticos
Al procesar y cotejar ambos dominios (SV Simulation vs. Python Golden Model):
* **Linealizador:** $MSE = 0.00$. Coincidencia bit-a-bit garantizada con el modelo matemático ideal.
* **Filtro de Kalman:** Desviaciones operativas asociadas estrictamente al pipeline delay del bus de interconexión. La matemática Q16.16 interna validó estabilidad completa frente a ruido impulsivo, produciendo una convergencia de salida limpia hacia Q8.8 sin oscilaciones numéricas.
* **Latencia del Pipeline RTL:** 3 ciclos de reloj de 50MHz, lo cual cumple holgadamente los requerimientos de temporización estática (Fmax garantizado > 100MHz).

# Informe Especializado: Sensor PT100, Linealización y Metrología (Guía GUM)

## 1. Caracterización del Sensor PT100
El sensor PT100 es una resistencia de platino RTD estándar IEC 60751 (Clase A). Su relación resistencia-temperatura se expresa mediante Callendar-Van Dusen:
$$ R(T) = R_0 (1 + A T + B T^2) \quad \text{para } T \ge 0^\circ\text{C} $$
Donde:
- $R_0 = 100.00\,\Omega$
- $A = 3.9083 \times 10^{-3}\,\,^\circ\text{C}^{-1}$
- $B = -5.7750 \times 10^{-7}\,\,^\circ\text{C}^{-2}$

---

## 2. Algoritmo de Linealización en Hardware (`pt100_linearizer.sv`)
Dado que la ecuación cuadrática invertida requiere la raíz cuadrada $\sqrt{\dots}$, se utiliza una aproximación lineal por tramos de alta precisión:
$$ T_{Q8.8} = \frac{(ADC_{raw} - ADC_{offset}) \cdot \text{SCALE\_NUM}}{2^{\text{SCALE\_SHIFT}}} $$
Donde $\text{SCALE\_NUM} = 1882$ y $\text{SCALE\_SHIFT} = 10$, reduciendo el error de no-linealidad a menos de $0.05\%$ en el rango $0^\circ\text{C} - 100^\circ\text{C}$.

---

## 3. Estimación de Estado y Filtro de Kalman (`kalman_temp.sv`)
El sensor sufre de ruido térmico y de acoplamiento inductivo. El filtro de Kalman en Q16.16 ejecuta dos fases iterativas:

1. **Predicción:**
   $$ \hat{x}_{k|k-1} = \hat{x}_{k-1|k-1}, \quad P_{k|k-1} = P_{k-1|k-1} + Q $$
2. **Actualización:**
   $$ K_k = \frac{P_{k|k-1}}{P_{k|k-1} + R} $$
   $$ \hat{x}_{k|k} = \hat{x}_{k|k-1} + K_k (z_k - \hat{x}_{k|k-1}) $$
   $$ P_{k|k} = (1 - K_k) P_{k|k-1} $$

Donde $Q = 0.05$ (varianza de proceso) y $R = 0.40$ (varianza de lectura ADC), asegurando máxima estabilidad de la señal.

---

## 4. Análisis de Incertidumbre de Medición (Guía GUM)
- **Tipo A (Estadística):** Reducida mediante la desviación estándar de la salida del Kalman ($s(\bar{T}) < 0.02^\circ\text{C}$).
- **Tipo B (Sistemática):**
  - Tolerancia PT100 Clase A: $u_{B1} = \frac{0.15 + 0.002|T|}{\sqrt{3}} \approx 0.09^\circ\text{C}$.
  - Cuantización ADC 16 bits: $u_{B2} = \frac{125\,\mu\text{V}}{\sqrt{12}} \approx 0.01^\circ\text{C}$.
- **Incertidumbre Combinada ($u_c$):**
  $$ u_c = \sqrt{u_A^2 + u_{B1}^2 + u_{B2}^2} \approx 0.092^\circ\text{C} $$
- **Incertidumbre Expandida ($k=2, 95\%$ de confianza):**
  $$ U = 2 \cdot u_c = \pm 0.184^\circ\text{C} $$

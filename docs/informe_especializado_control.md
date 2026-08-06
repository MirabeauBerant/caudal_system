# Informe Especializado: Sistemas de Control Fraccionario y Lógica Difusa

## 1. Fundamentos del Control Fraccionario ($PI^\lambda D^\mu$)
El controlador principal responde a la ecuación diferencial de orden no entero:
$$ u(t) = K_p e(t) + K_i D^{-\lambda}_t e(t) + K_d D^{\mu}_t e(t) $$
Donde $\lambda = 0.5$ y $\mu = 0.5$. La integración y derivación de orden fraccionario provee **isodamping** (respuesta ante cambios de ganancia con sobreimpulso idéntico).

### 1.1 Aproximación Discreta de Oustaloup
Para su implementación digital a frecuencia de muestreo $T_s = 1.0\,\text{s}$, se utiliza la aproximación recursiva de Oustaloup para representar $s^\alpha$:
$$ s^\alpha \approx C \prod_{k=-N}^{N} \frac{s + \omega'_k}{s + \omega_k} $$
La representación en tiempo discreto resulta en una cascada de filtros **IIR Biquad** (`biquad_cascade.sv`):
$$ H(z) = \frac{b_0 + b_1 z^{-1} + b_2 z^{-2}}{1 + a_1 z^{-1} + a_2 z^{-2}} $$
Los coeficientes están cuantizados a punto fijo Q2.14 para evitar inestabilidad por ciclos límite.

---

## 2. Supervisor Difuso Takagi-Sugeno
El módulo `fuzzy_supervisor.sv` adapta dinámicamente las ganancias del FOPID ($\Delta K_p, \Delta K_i, \Delta K_d$) evaluando el error $e(k)$ y su variación $\Delta e(k)$.

### 2.1 Fuzzificación (`fuzzifier.sv`)
Utiliza 3 Funciones de Pertenencia (MF) triangulares para $e(k)$ y $\Delta e(k)$:
- **Negativo (N):** $\mu_N(x)$
- **Cero (Z):** $\mu_Z(x)$
- **Positivo (P):** $\mu_P(x)$

### 2.2 Inferencia y Defuzzificación (`defuzzifier.sv`)
Evaluación de 9 reglas mediante el operador **Mínimo (AND)**. La defuzzificación por promedio ponderado Takagi-Sugeno (orden 0) calcula:
$$ \Delta K = \frac{\sum_{i=1}^9 w_i \cdot c_i}{\sum_{i=1}^9 w_i} $$
Donde $w_i$ es la fuerza de disparo de la regla $i$ y $c_i$ es el consecuente constante. Esto garantiza una latencia de cálculo de solo **3 ciclos de reloj (60 ns)**.

---

## 3. Dinámica de la Planta e Inmunidad al Golpe de Ariete
La planta electroválvula-fluido se modela como un sistema con retardo de transporte (FOPDT):
$$ G(s) = \frac{K_p e^{-L s}}{\tau s + 1} $$
Al acotar la salida PWM entre $1.0\,\text{ms}$ y $2.0\,\text{ms}$, el FOPID evita cierres abruptos, eliminando sobrepresiones hidráulicas (golpe de ariete) que degradarían las tuberías residenciales.

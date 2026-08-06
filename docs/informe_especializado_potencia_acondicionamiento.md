# Informe Especializado: Electrónica de Potencia y Acondicionamiento Analógico

## 1. Acondicionamiento de Señal PT100 (Front-End Analógico)

### 1.1 Puente de Wheatstone y Amplificador de Instrumentación
El puente de Wheatstone mide cambios sutiles de resistencia en la RTD PT100 ($R_{PT100} = 100(1 + 3.9083\times 10^{-3} T)$).
- **Alimentación:** Fuente regulada de $3.3\,\text{V}$ de ultra-bajo ruido.
- **Amplificación:** Amplificador de Instrumentación INA122 con ganancia ajustada por $R_G$:
  $$ G = 5 + \frac{200\,\text{k}\Omega}{R_G} $$
  Ajustado para escalar el diferencial de voltaje de $0^\circ\text{C}-100^\circ\text{C}$ a la escala del ADC ($0\,\text{V} - 3.3\,\text{V}$).

### 1.2 Filtro Anti-Aliasing Hardware
Filtro pasivo RC de primer orden ubicado justo antes de la entrada A0 del ADS1115:
$$ f_c = \frac{1}{2\pi R C} = \frac{1}{2\pi (10\,\text{k}\Omega) (10\,\mu\text{F})} \approx 1.59\,\text{Hz} $$
Cumple el criterio de Nyquist para la tasa de muestreo de $10\,\text{Hz}$ del ADC, eliminando alias de alta frecuencia.

---

## 2. Etapa de Potencia y Conmutación de la Electroválvula

### 2.1 Aislamiento Galvanico (PC817)
Aísla la masa lógica de la FPGA ($3.3\,\text{V}$) de la masa de potencia ($12\,\text{V}$):
- **Resistencia de Entrada:** $R_{in} = \frac{3.3\,\text{V} - 1.2\,\text{V}}{10\,\text{mA}} = 220\,\Omega$.

### 2.2 Conmutador MOSFET N-Channel (IRLZ44N)
MOSFET de nivel lógico accionado por el optoacoplador:
- $V_{GS(th)} \le 2.0\,\text{V}$, $R_{DS(on)} < 22\,\text{m}\Omega$.
- Conmuta corrientes inductivas de hasta $1.5\,\text{A}$ con disipación de potencia despreciable ($P = I^2 R_{DS(on)} \approx 0.05\,\text{W}$).

### 2.3 Protección Inductiva (Diodo Flyback)
Diodo ultrafasto/estándar 1N4007 conectado en antiparalelo con la electroválvula:
- Absorbe los picos de fuerza electromotriz inversa ($V = -L \frac{di}{dt}$) generados durante la apertura del MOSFET, evitando la destrucción del semiconductor.

---

## 3. Gestión de Alimentación y Desacoplo
- **Topología de Tierra:** Tierra en estrella (Single-Point Grounding) separando Agnd (Analógico), Dgnd (Digital) y Pgnd (Potencia).
- **Desacoplo:** Condensadores cerámicos de $100\,\text{nF}$ en paralelo con electrolíticos de $10\,\mu\text{F}$ en cada pin de alimentación de la FPGA, ADS1115 y Optoacoplador.

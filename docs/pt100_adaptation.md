# Adaptación de Transmisor Industrial PT100 a FPGA/ESP32

## 1. Modelo Físico y Linealización
La placa de acondicionamiento del PT100 presenta un desfase (offset) de 0.144 V.
La calibración original del sensor define:
* $0\text{ }^\circ\text{C} = 0.54\text{ V}$
* $100\text{ }^\circ\text{C} = 3.09\text{ V}$ (Rango total de $2.55\text{ V}$)

La ecuación de la recta de temperatura es:
$$T = \frac{V_c - 0.54}{2.55} \cdot 100$$
Donde $V_c = V_{read} - 0.144$.

Sustituyendo $V_{read} = ADC \cdot \frac{5.0}{1023}$:
$$T = ADC \cdot 0.19167 - 26.8235$$

## 2. Acondicionamiento Digital en Hardware (Q16.16)
Para evitar punto flotante en la FPGA Intel MAX 10, escalamos a Q16.16:
* $\text{MULT} = 0.19167 \times 2^{16} = 12561$
* $\text{OFFSET} = 26.8235 \times 2^{16} = 1757917$

Lógica de saturación a $0\text{ }^\circ\text{C}$ si $ADC \cdot 12561 < 1757917$.

## 3. Filtrado Exponencial (EMA)
Se implementa un filtro EMA en reemplazo del filtro Kalman del Arduino original, mapeando la constante de suavizado a desplazamientos de bits (`>>> 4`) para optimizar recursos:
$$y[n] = y[n-1] + \frac{x[n] - y[n-1]}{16}$$

## 4. Trama de Comunicación Inter-chip
Formato binario de transmisión UART de la FPGA hacia el ESP32:
* **Cabecera**: `0xAA` (1 byte)
* **Datos**: Temperatura en Q16.16 (4 bytes, Little Endian)
* **CRC**: CRC-8 Dallas/Maxim (1 byte)
* **Total**: 6 bytes

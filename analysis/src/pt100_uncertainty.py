import numpy as np

# Analisis metrologico de incertidumbre del transmisor PT100 (Guia GUM)
# Ecuacion: T = (V_c - 0.54) * (100 / 2.55)
# V_c = V_read - V_offset

# 1. Incertidumbres de Entrada (Tipo B)
# Incertidumbre de resolucion del ADC (10-bit, 5V ref)
delta_adc = 5.0 / 1023.0
u_adc = delta_adc / np.sqrt(12)  # Distribucion rectangular

# Incertidumbre del offset calibrado (+/- 5mV de tolerancia)
delta_offset = 0.005
u_offset = delta_offset / np.sqrt(3)  # Distribucion rectangular

# Incertidumbre del sensor PT100 (Clase A: +/- (0.15 + 0.002*|T|))
# Evaluado a T = 100 °C
delta_pt100 = 0.15 + 0.002 * 100.0
u_pt100 = delta_pt100 / np.sqrt(3)

# 2. Incertidumbre Combinada del Voltaje Corregido
u_V_c = np.sqrt(u_adc**2 + u_offset**2)

# Coeficiente de Sensibilidad (dT/dV_c)
c_v = 100.0 / 2.55

# 3. Incertidumbre Combinada de la Medición de Temperatura
u_T_comb = np.sqrt((c_v * u_V_c)**2 + u_pt100**2)

# Incertidumbre Expandida (k = 2 para 95% de confianza)
U_T = u_T_comb * 2

print(f"--- ANALISIS METROLOGICO PT100 (GUM) ---")
print(f"Incertidumbre ADC (u_adc): {u_adc*1000:.4f} mV")
print(f"Incertidumbre Offset (u_offset): {u_offset*1000:.4f} mV")
print(f"Incertidumbre PT100 a 100C (u_pt100): {u_pt100:.4f} C")
print(f"Incertidumbre Combinada de Temperatura (u_T): {u_T_comb:.4f} C")
print(f"Incertidumbre Expandida (U_T, k=2): {U_T:.4f} C")

import pandas as pd
import matplotlib.pyplot as plt
import numpy as np

# Configuración IEEE
plt.rcParams['font.family'] = 'serif'
plt.rcParams['font.serif'] = ['Times New Roman']
plt.rcParams['font.size'] = 10
plt.rcParams['axes.labelsize'] = 10
plt.rcParams['axes.titlesize'] = 10
plt.rcParams['xtick.labelsize'] = 8
plt.rcParams['ytick.labelsize'] = 8
plt.rcParams['legend.fontsize'] = 8
plt.rcParams['figure.dpi'] = 300

# Cargar datos
df = pd.read_csv('real_hardware_telemetry.csv')

fig, ax1 = plt.subplots(figsize=(3.5, 2.5)) # Ancho típico de 1 columna IEEE es 3.5 pulgadas

color = 'tab:blue'
ax1.set_xlabel('Time (s)')
ax1.set_ylabel('Flow Rate (L/min)', color=color)
# Plot flow
line1 = ax1.plot(df['timestamp_sec'], df['flow_lmin'], color=color, label='Flow PV', linewidth=1)
ax1.tick_params(axis='y', labelcolor=color)
ax1.grid(True, linestyle='--', alpha=0.5)

# Setpoint estático asumido por el rizo (2.25 L/min aprox)
line2 = ax1.axhline(y=2.25, color='black', linestyle='--', label='Setpoint', linewidth=1)

ax2 = ax1.twinx()  
color = 'tab:red'
ax2.set_ylabel('Control Effort (%)', color=color)  
line3 = ax2.plot(df['timestamp_sec'], df['u_control'], color=color, label='PWM Output', linewidth=1, alpha=0.7)
ax2.tick_params(axis='y', labelcolor=color)

# Leyendas
lines = line1 + [line2] + line3
labels = [l.get_label() for l in lines]
ax1.legend(lines, labels, loc='upper right')

plt.title('HIL Simulation: Closed-Loop Flow Response')
fig.tight_layout()  

plt.savefig('analysis/fig_telemetry_response.png', bbox_inches='tight')
print("Gráfico generado en analysis/fig_telemetry_response.png")

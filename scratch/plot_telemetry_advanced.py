import pandas as pd
import matplotlib.pyplot as plt
import numpy as np

# Configuración IEEE
plt.rcParams['font.family'] = 'serif'
plt.rcParams['font.serif'] = ['Times New Roman']
plt.rcParams['font.size'] = 10
plt.rcParams['axes.labelsize'] = 10
plt.rcParams['axes.titlesize'] = 10
plt.rcParams['figure.dpi'] = 300

# 1. Cargar Datos
df = pd.read_csv('real_hardware_telemetry.csv')

# 2. Análisis del Error (Setpoint = 2.25)
setpoint = 2.25
df['error'] = setpoint - df['flow_lmin']

# --- FIG 1: HISTOGRAMA DEL ERROR ---
fig1, ax1 = plt.subplots(figsize=(3.5, 2.5))
ax1.hist(df['error'], bins=15, color='tab:blue', alpha=0.7, edgecolor='black', density=True)
ax1.set_xlabel('Error e(t) [L/min]')
ax1.set_ylabel('Densidad de Probabilidad')
ax1.set_title('Distribución del Error de Control (Rechazo de Ruido)')
ax1.grid(True, linestyle='--', alpha=0.5)

# Ajuste gaussiano
mu, std = df['error'].mean(), df['error'].std()
x = np.linspace(df['error'].min(), df['error'].max(), 100)
p = (1/(std * np.sqrt(2 * np.pi))) * np.exp(-0.5 * ((x - mu)/std)**2)
ax1.plot(x, p, 'r--', linewidth=1.5, label=f'Fit ($\mu$={mu:.2f}, $\sigma$={std:.2f})')
ax1.legend()
fig1.tight_layout()
plt.savefig('analysis/fig_pid_error_histogram.png', bbox_inches='tight')
plt.close(fig1)

# --- FIG 2: DINÁMICA DE LA SEÑAL DE CONTROL PWM ---
fig2, ax2 = plt.subplots(figsize=(3.5, 2.5))
ax2.plot(df['timestamp_sec'], df['u_control'], color='tab:red', linewidth=1)
ax2.set_xlabel('Time (s)')
ax2.set_ylabel('Esfuerzo de Control PWM (%)')
ax2.grid(True, linestyle='--', alpha=0.5)
fig2.tight_layout()
plt.savefig('analysis/fig_pwm_effort.png', bbox_inches='tight')
plt.close(fig2)

# --- FIG 3: DIAGRAMA DE DISPERSIÓN CAUDAL VS PWM ---
fig3, ax3 = plt.subplots(figsize=(3.5, 2.5))
ax3.scatter(df['u_control'], df['flow_lmin'], alpha=0.6, s=15, color='tab:green')
ax3.set_xlabel('Esfuerzo de Control PWM (%)')
ax3.set_ylabel('Caudal (L/min)')
# Regresión lineal simple para ver linealidad de la planta
z = np.polyfit(df['u_control'], df['flow_lmin'], 1)
p_func = np.poly1d(z)
ax3.plot(df['u_control'], p_func(df['u_control']), "k--", linewidth=1, label=f'Tendencia lineal')
ax3.legend()
fig3.tight_layout()
plt.savefig('analysis/fig_plant_linearity.png', bbox_inches='tight')
plt.close(fig3)

# Escribir métricas GUM y KPI a texto
rmse = np.sqrt(np.mean(df['error']**2))
mae = np.mean(np.abs(df['error']))
with open('analysis/kpi_metrics.txt', 'w') as f:
    f.write(f"RMSE: {rmse:.4f}\n")
    f.write(f"MAE: {mae:.4f}\n")
    f.write(f"STD Error: {std:.4f}\n")
    f.write(f"Mean Error: {mu:.4f}\n")

print("Validación gráfica y analítica generada con éxito.")

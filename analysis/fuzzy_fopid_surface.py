import serial
import time
import numpy as np
import matplotlib.pyplot as plt
from mpl_toolkits.mplot3d import Axes3D
import re

# ==============================================================================
# CONFIGURACIÓN DEL ENSAYO DE SUPERFICIE DE CONTROL
# ==============================================================================
PORT = 'COM3'
BAUD_RATE = 115200

# Definimos las mallas de Error y Derivada del Error
# Rango del Error: -2.5 a +2.5 L/min
error_vals = np.linspace(-2.5, 2.5, 11)
# Rango de la Derivada: -1.0 a +1.0 L/min/s
deriv_vals = np.linspace(-1.0, 1.0, 9)

# Matrices para almacenar los resultados
E_grid, dE_grid = np.meshgrid(error_vals, deriv_vals)
dKp_surface = np.zeros_like(E_grid)
pwm_surface = np.zeros_like(E_grid)

# ==============================================================================
# EJECUCIÓN DEL BARRIDO
# ==============================================================================
print(f"Abriendo {PORT} para validación HIL Fuzzy-FOPID...")
try:
    ser = serial.Serial(PORT, BAUD_RATE, timeout=1.0)
except Exception as e:
    print(f"Error abriendo puerto: {e}")
    exit(1)

time.sleep(2) # Esperar a que el ESP32 se estabilice tras conectar
ser.read_all() # Limpiar buffer

print("Iniciando barrido de la matriz difusa en Hardware...")

pattern = re.compile(r'PWM Out: ([\d\.]+)% \| Fuzzy dKp: ([\+\-\d\.]+)')

for i in range(len(deriv_vals)):
    for j in range(len(error_vals)):
        e = error_vals[j]
        de = deriv_vals[i]
        
        # Enviar comando al ESP32
        cmd = f"E {e:.2f} {de:.2f}\n"
        ser.write(cmd.encode('utf-8'))
        
        # Esperar y parsear la respuesta
        timeout_t = time.time() + 1.0
        dkp = 0.0
        pwm = 0.0
        valid = False
        
        while time.time() < timeout_t:
            line = ser.readline().decode('utf-8', errors='ignore').strip()
            if "Fuzzy dKp:" in line:
                match = pattern.search(line)
                if match:
                    pwm = float(match.group(1))
                    dkp = float(match.group(2))
                    valid = True
                    break
        
        if valid:
            dKp_surface[i, j] = dkp
            pwm_surface[i, j] = pwm
            print(f"E={e:+.2f}, dE={de:+.2f}  =>  dKp={dkp:+.3f} | PWM={pwm:5.1f}%")
        else:
            print(f"E={e:+.2f}, dE={de:+.2f}  =>  [TIMEOUT O ERROR]")

ser.close()

# ==============================================================================
# PLOTEO DE LA SUPERFICIE (Ideal para paper / tesis IEEE)
# ==============================================================================
print("\nGenerando superficie de inferencia Takagi-Sugeno...")

fig = plt.figure(figsize=(12, 5))

# 1. Superficie de Delta Kp
ax1 = fig.add_subplot(1, 2, 1, projection='3d')
surf1 = ax1.plot_surface(E_grid, dE_grid, dKp_surface, cmap='viridis', edgecolor='none')
ax1.set_xlabel('Error (L/min)')
ax1.set_ylabel('Derivada (L/min/s)')
ax1.set_zlabel(r'$\Delta K_p$ (Salida Difusa)')
ax1.set_title('Superficie de Control Fuzzy: Adaptación de $K_p$')
fig.colorbar(surf1, ax=ax1, shrink=0.5, aspect=10)

# 2. Superficie de PWM Generado
ax2 = fig.add_subplot(1, 2, 2, projection='3d')
surf2 = ax2.plot_surface(E_grid, dE_grid, pwm_surface, cmap='plasma', edgecolor='none')
ax2.set_xlabel('Error (L/min)')
ax2.set_ylabel('Derivada (L/min/s)')
ax2.set_zlabel('PWM (%)')
ax2.set_title('Superficie FOPID Total: Acción de Válvula')
fig.colorbar(surf2, ax=ax2, shrink=0.5, aspect=10)

plt.tight_layout()
plt.savefig("superficie_fuzzy_fopid.png", dpi=300)
print("\nValidación HIL Completada. Gráfico guardado como 'superficie_fuzzy_fopid.png'.")
plt.show()

import serial
import time
import numpy as np
import matplotlib.pyplot as plt
from scipy.optimize import minimize
import threading

# ==============================================================================
# CONFIGURACIÓN DEL PUERTO SERIE
# ==============================================================================
PORT = 'COM3'         # ¡Cambiar por tu puerto COM!
BAUD_RATE = 115200

# ==============================================================================
# CONFIGURACIÓN DEL ENSAYO (Pasos de la escalera)
# Lista de tuplas: (PWM_pct, Duracion_segundos)
# ==============================================================================
TEST_SEQUENCE = [
    (0.0,  5.0),  # Estabilizar en 0
    (30.0, 15.0), # Primer escalón al 30%
    (50.0, 15.0), # Segundo escalón al 50%
    (70.0, 15.0), # Tercer escalón al 70%
    (100.0,15.0), # Cuarto escalón al 100%
    (0.0,  5.0)   # Apagar al final
]

# Variables globales para almacenar los datos
t_data = []
u_data = []  # PWM (%)
y_data = []  # Caudal (L/min)
stop_reading = False

# ==============================================================================
# FUNCIÓN DE LECTURA SERIE (Hilo Secundario)
# ==============================================================================
def read_serial_data(ser):
    global stop_reading, t_data, u_data, y_data
    while not stop_reading:
        try:
            line = ser.readline().decode('utf-8', errors='ignore').strip()
            # El ESP32 envía: Time_ms,PWM_pct,Flow_Lmin
            if line and ',' in line:
                parts = line.split(',')
                if len(parts) == 3 and parts[0] != "Time_ms":
                    try:
                        t = float(parts[0]) / 1000.0  # Convertir a segundos
                        u = float(parts[1])
                        y = float(parts[2])
                        t_data.append(t)
                        u_data.append(u)
                        y_data.append(y)
                    except ValueError:
                        pass # Ignorar líneas mal formadas o encabezados
        except Exception as e:
            pass

# ==============================================================================
# EJECUCIÓN DEL EXPERIMENTO Y RECOLECCIÓN DE DATOS
# ==============================================================================
def run_experiment():
    global stop_reading
    print(f"Abriendo {PORT}...")
    try:
        ser = serial.Serial(PORT, BAUD_RATE, timeout=0.1)
    except Exception as e:
        print(f"Error abriendo puerto: {e}")
        return False
    
    time.sleep(2) # Esperar a que el ESP32 se reinicie al abrir el serial (auto-reset)
    
    # Iniciar hilo de lectura
    stop_reading = False
    t_rx = threading.Thread(target=read_serial_data, args=(ser,))
    t_rx.start()
    
    # Preparar ESP32
    ser.write(b'P 0\n')
    time.sleep(1)
    ser.write(b'C\n') # Iniciar modo CSV (reinicia el timer del ESP32 a 0)
    print("Modo CSV iniciado. Ejecutando secuencia de identificación...")
    
    # Ejecutar secuencia de escalones
    for (pwm, duration) in TEST_SEQUENCE:
        print(f" >> Enviando PWM: {pwm}% durante {duration}s")
        cmd = f"P {pwm}\n"
        ser.write(cmd.encode('utf-8'))
        time.sleep(duration)
        
    print("Fin del ensayo. Apagando bomba.")
    ser.write(b'X\n') # Parada de emergencia
    ser.write(b'C\n') # Salir de modo CSV
    
    stop_reading = True
    t_rx.join()
    ser.close()
    return True

# ==============================================================================
# SIMULACIÓN Y OPTIMIZACIÓN (FOPDT)
# G(s) = K / (tau*s + 1) * e^(-theta*s)
# ==============================================================================
def fopdt_sim(t_arr, u_arr, K, tau, theta):
    """
    Simula la respuesta del sistema FOPDT a una entrada discreta arbitraria u_arr
    usando integración numérica de Euler.
    """
    dt = np.mean(np.diff(t_arr))
    if dt <= 0 or np.isnan(dt):
        dt = 1.0 # Fallback
        
    n = len(t_arr)
    y_sim = np.zeros(n)
    
    # Retardo (theta) en índices
    delay_idx = int(max(0, theta / dt))
    
    for i in range(1, n):
        # Aplicar el retardo a la entrada
        u_delayed = u_arr[i - delay_idx] if (i - delay_idx) >= 0 else u_arr[0]
        
        # EDO discreta: dy/dt = (K*u - y) / tau
        # y[k] = y[k-1] + dt * (K*u_delayed - y[k-1]) / tau
        dy = (K * u_delayed - y_sim[i-1]) / tau if tau > 0 else 0
        y_sim[i] = y_sim[i-1] + dy * dt
        
    return y_sim

def objective_function(params, t_arr, u_arr, y_real):
    K, tau, theta = params
    # Penalizaciones fuertes para parámetros sin sentido físico
    if K <= 0 or tau <= 0 or theta < 0:
        return 1e9 
    
    y_sim = fopdt_sim(t_arr, u_arr, K, tau, theta)
    
    # Error Cuadrático Medio (MSE)
    mse = np.mean((y_real - y_sim)**2)
    return mse

# ==============================================================================
# RUTINA PRINCIPAL
# ==============================================================================
if __name__ == "__main__":
    success = run_experiment()
    if not success or len(t_data) < 10:
        print("Fallo en la recolección de datos o datos insuficientes.")
        exit(1)
        
    # Convertir a numpy arrays
    t_arr = np.array(t_data)
    u_arr = np.array(u_data)
    y_arr = np.array(y_data)
    
    # Alinear tiempo para empezar exactamente en t=0
    t_arr = t_arr - t_arr[0]
    
    print(f"\nDatos recolectados: {len(t_arr)} muestras.")
    print("Optimizando parámetros de la planta (FOPDT)...")
    
    # Valores iniciales (Guess): K=0.06 (aprox 6L/m a 100%), tau=2.0s, theta=0.5s
    p0 = [0.06, 2.0, 0.5]
    bounds = ((0.01, 1.0), (0.1, 20.0), (0.0, 5.0)) # (K_min, K_max), (tau_min, tau_max), (theta_min, theta_max)
    
    res = minimize(objective_function, p0, args=(t_arr, u_arr, y_arr), bounds=bounds, method='L-BFGS-B')
    
    if res.success:
        K_opt, tau_opt, theta_opt = res.x
        print("\n===========================================")
        print("IDENTIFICACIÓN EXITOSA (MODELO FOPDT)")
        print("===========================================")
        print(f"Ganancia Estática (K) : {K_opt:.4f} (L/min por %PWM)")
        print(f"Constante Tiempo (Tau): {tau_opt:.4f} s")
        print(f"Tiempo Muerto (Theta) : {theta_opt:.4f} s")
        print("===========================================")
        
        # Calcular respuesta del modelo identificado
        y_sim = fopdt_sim(t_arr, u_arr, K_opt, tau_opt, theta_opt)
        
        # Guardar CSV de los resultados crudos por si acaso
        np.savetxt("planta_caracterizacion.csv", np.column_stack((t_arr, u_arr, y_arr)), delimiter=",", header="Time_s,PWM_pct,Flow_Lmin", comments="")
        
        # Graficar
        plt.figure(figsize=(10, 6))
        
        ax1 = plt.subplot(2, 1, 1)
        ax1.plot(t_arr, y_arr, 'b.', alpha=0.5, label='Datos Reales (FPGA)')
        ax1.plot(t_arr, y_sim, 'r-', linewidth=2, label=f'Modelo FOPDT\nK={K_opt:.3f}, Tau={tau_opt:.2f}, Theta={theta_opt:.2f}')
        ax1.set_ylabel('Caudal (L/min)')
        ax1.set_title('Identificación de la Planta de Bombeo PWM')
        ax1.legend()
        ax1.grid(True)
        
        ax2 = plt.subplot(2, 1, 2, sharex=ax1)
        ax2.step(t_arr, u_arr, 'g-', where='post', linewidth=2, label='Señal de Control (PWM %)')
        ax2.set_xlabel('Tiempo (s)')
        ax2.set_ylabel('Ciclo de Trabajo (%)')
        ax2.legend()
        ax2.grid(True)
        
        plt.tight_layout()
        plt.savefig("respuesta_planta.png")
        print("\nGráfico guardado como 'respuesta_planta.png'. Abriendo gráfico...")
        plt.show()
        
    else:
        print("Falló el algoritmo de optimización.")

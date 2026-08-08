"""
hil_runner.py — Capturador y Analizador en Tiempo Real del Banco Hidráulico Físico (Nivel 3)
Proyecto: Caudalímetro Inteligente Fuzzy-FOPID
Autor: Berante Mirabeau

Uso: python hil_runner.py [COM_PORT] [DURACION_SEG]
Ejemplo: python hil_runner.py COM3 60
"""

import sys
import time
import re
import csv
import io

try:
    import serial
    import serial.tools.list_ports
    HAS_SERIAL = True
except ImportError:
    HAS_SERIAL = False

PORT = sys.argv[1] if len(sys.argv) > 1 else "COM3"
DURATION = int(sys.argv[2]) if len(sys.argv) > 2 else 60
OUTPUT_CSV = "real_hardware_telemetry.csv"

# Forzar consola UTF-8
sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding='utf-8', errors='replace')

def list_available_ports():
    if not HAS_SERIAL:
        print("[WARN] pyserial no instalado.")
        return []
    ports = list(serial.tools.list_ports.comports())
    print("\n--- Puertos COM Disponibles en el Sistema ---")
    for p in ports:
        print(f"  {p.device}: {p.description}")
    return [p.device for p in ports]

def run_real_hardware_test():
    print("=========================================================================")
    print("  CAPTURA EN TIEMPO REAL — BANCO FÍSICO Y FPGA (NIVEL 3)")
    print("=========================================================================")

    available = list_available_ports()
    
    if not HAS_SERIAL:
        print("[ERROR] Por favor instala pyserial (`pip install pyserial`) para ejecutar la prueba en tiempo real.")
        return

    target_port = PORT
    if available and target_port not in available:
        print(f"[WARN] El puerto {target_port} no fue detectado explícitamente.")
        if available:
            print(f"-> Usando puerto detectado por defecto: {available[0]}")
            target_port = available[0]

    print(f"\nConectando a {target_port} @ 115200 baudios...")
    try:
        ser = serial.Serial(target_port, 115200, timeout=1)
    except Exception as e:
        print(f"[ERROR] No se pudo abrir {target_port}: {e}")
        print("Sugerencia: Revisa que el cable micro-USB del ESP32 esté conectado y que el puerto no esté en uso por la consola de Arduino.")
        return

    time.sleep(2)  # Esperar estabilización del ESP32

    print(f"\n[OK] Conexión establecida. Capturando telemetría real por {DURATION} segundos...")
    print("Leyendo datos del sensor YF-S201, PT100 y control Fuzzy-FOPID desde la FPGA...\n")

    headers = ["timestamp_sec", "flow_lmin", "temp_c", "kp", "ki", "kd", "u_control", "status"]
    rows = []

    # Regex para extraer datos de la telemetría enviada por el ESP32
    # Formato esperado: [FPGA UART] Caudal: 10.250 L/min | Temp: 22.50 °C | Kp: 3.43 | Ki: 1.16 | Kd: 0.15 | U: 45.20 | Status: 0x01
    pattern = re.compile(
        r"Caudal:\s*([\d.]+)\s*L/min\s*\|\s*Temp:\s*([\d.]+)\s*°C\s*\|\s*Kp:\s*([\d.]+)\s*\|\s*Ki:\s*([\d.]+)\s*\|\s*Kd:\s*([\d.]+)\s*\|\s*U:\s*([\d.]+)\s*\|\s*Status:\s*(0x[0-9A-Fa-f]+)"
    )

    start_time = time.time()
    last_print = time.time()

    while (time.time() - start_time) < DURATION:
        if ser.in_waiting:
            line = ser.readline().decode('utf-8', errors='replace').strip()
            if "Caudal:" in line:
                match = pattern.search(line)
                if match:
                    t_rel = round(time.time() - start_time, 3)
                    flow = float(match.group(1))
                    temp = float(match.group(2))
                    kp   = float(match.group(3))
                    ki   = float(match.group(4))
                    kd   = float(match.group(5))
                    u    = float(match.group(6))
                    st   = match.group(7)

                    rows.append([t_rel, flow, temp, kp, ki, kd, u, st])
                    
                    if time.time() - last_print >= 1.0:
                        print(f"  [{t_rel:5.1f}s] Caudal: {flow:6.3f} L/min | Temp: {temp:5.2f} °C | Kp: {kp:4.2f} | Ki: {ki:4.2f} | Kd: {kd:4.2f} | U: {u:5.2f}")
                        last_print = time.time()
        else:
            time.sleep(0.01)

    ser.close()
    print(f"\n[OK] Captura finalizada. Total muestras capturadas: {len(rows)}")

    # Guardar en CSV
    with open(OUTPUT_CSV, "w", newline="", encoding="utf-8") as f:
        writer = csv.writer(f)
        writer.writerow(headers)
        writer.writerows(rows)
    print(f"[OK] Telemetría real exportada exitosamente a {OUTPUT_CSV}")

    # Análisis rápido de métricas reales
    if rows:
        flows = [r[1] for r in rows]
        q_max = max(flows)
        q_mean_ss = sum(flows[-int(len(flows)*0.3):]) / max(1, int(len(flows)*0.3)) # Promedio del último 30%
        print("\n--- Resultados del Banco Físico Real ---")
        print(f"  Caudal Promedio Estacionario: {q_mean_ss:.3f} L/min")
        print(f"  Pico Máximo Registrado:       {q_max:.3f} L/min")

if __name__ == "__main__":
    run_real_hardware_test()

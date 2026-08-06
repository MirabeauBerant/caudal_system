"""
hil_runner.py — Envía comando 'a' al ESP32 HIL y captura salida.
Uso: python hil_runner.py [COM_PORT]
"""
import serial
import sys
import time
import io

PORT = sys.argv[1] if len(sys.argv) > 1 else "COM3"
BAUD = 115200
TIMEOUT_TOTAL = 900  # 15 minutos máximo para todas las suites
OUTPUT_FILE = "hil_results.txt"

# Forzar salida UTF-8
sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding='utf-8', errors='replace')

print(f"[HIL] Abriendo {PORT} @ {BAUD}...")
ser = serial.Serial(PORT, BAUD, timeout=1)
time.sleep(2)  # Esperar reset de ESP32

log_lines = []

def log_print(text):
    print(text)
    log_lines.append(text)

# Leer basura inicial / menú
while ser.in_waiting:
    line = ser.readline().decode('utf-8', errors='replace').rstrip()
    log_print(line)

# Enviar comando 'a' + newline para ejecutar todas las suites
log_print("\n[HIL] Enviando comando 'a' (ejecutar todas las suites)...")
ser.write(b'a\n')
ser.flush()

# Leer salida hasta que termine o timeout
start = time.time()
last_data_time = time.time()
finished = False

while (time.time() - start) < TIMEOUT_TOTAL:
    if ser.in_waiting:
        line = ser.readline().decode('utf-8', errors='replace').rstrip()
        log_print(line)
        last_data_time = time.time()
        
        # Detectar fin de ejecución
        if "REPORTE FINAL" in line:
            # Leer las últimas líneas del reporte
            time.sleep(3)
            while ser.in_waiting:
                line = ser.readline().decode('utf-8', errors='replace').rstrip()
                log_print(line)
            finished = True
            break
    else:
        time.sleep(0.1)
        # Si no hay datos por 5 minutos después de la última lectura, abortar
        if (time.time() - last_data_time) > 300:
            log_print("[HIL] TIMEOUT: Sin datos por 5 minutos.")
            break

elapsed = time.time() - start
log_print(f"\n[HIL] Finalizado. Tiempo total: {elapsed:.1f}s")
ser.close()

# Guardar resultados a archivo
with open(OUTPUT_FILE, 'w', encoding='utf-8') as f:
    for line in log_lines:
        f.write(line + '\n')
log_print(f"[HIL] Resultados guardados en {OUTPUT_FILE}")

import time
import json
import urllib.request
import urllib.error
import math
from validate_math import compute_derivatives

FIREBASE_HOST = "https://caudalimetro-tesis-553d4-default-rtdb.firebaseio.com/"
METER_ID = "meter_01"

def send_telemetry(flow, temp, volume, state):
    deriv = compute_derivatives(flow, temp)
    data = {
        "flow_lmin": flow,
        "temperature": temp,
        "volume": volume,
        "error_state": state,
        "density": deriv["density"],
        "dynamic_visc": deriv["dynamic_visc"],
        "kinematic_visc": deriv["kinematic_visc"],
        "velocity": deriv["velocity"],
        "reynolds": deriv["reynolds"],
        "friction_factor": deriv["friction_factor"],
        "pressure_drop": deriv["pressure_drop"],
        "timestamp": int(time.time() * 1000)
    }
    
    url = f"{FIREBASE_HOST}meters/{METER_ID}/telemetry.json"
    req_data = json.dumps(data).encode("utf-8")
    
    req = urllib.request.Request(
        url, 
        data=req_data, 
        headers={'Content-Type': 'application/json'},
        method='PATCH'
    )
    
    try:
        with urllib.request.urlopen(req) as response:
            return response.status == 200
    except Exception as e:
        print(f"Error enviando telemetría: {e}")
        return False

def get_valve_status():
    url = f"{FIREBASE_HOST}meters/{METER_ID}/control/valve.json"
    try:
        with urllib.request.urlopen(url) as response:
            res = response.read().decode("utf-8").strip()
            return res == "true"
    except Exception as e:
        # Fallback local en caso de error de red o base de datos no existente
        return True

if __name__ == "__main__":
    print(f"Iniciando simulación de Caudalímetro para Firebase ({FIREBASE_HOST})...")
    print("Nota: Si la base de datos no está activa, se imprimirán advertencias de conexión.")
    
    flow = 5.0
    temp = 15.0
    volume = 120.5
    direction = 0.3
    
    # Intentar inicializar estado en Firebase de forma segura
    try:
        init_control_url = f"{FIREBASE_HOST}meters/{METER_ID}/control.json"
        req = urllib.request.Request(
            init_control_url,
            data=json.dumps({"valve": True}).encode("utf-8"),
            headers={'Content-Type': 'application/json'},
            method='PATCH'
        )
        urllib.request.urlopen(req)
        print("Nodo de control de válvula inicializado en Firebase.")
    except Exception as e:
        print(f"Advertencia: No se pudo inicializar nodo de control en Firebase ({e}). Continuando simulación...")

    try:
        # Ejecutar 3 iteraciones rápidas para validación
        for i in range(3):
            flow += direction
            if flow >= 22.0 or flow <= 1.0:
                direction = -direction
            
            temp = 11.0 + 7.0 * math.sin(time.time() / 60.0)
            volume += (flow / 60.0) * 2.0
            
            state = "OK"
            if flow > 20.0:
                state = "ALERT_OVERFLOW"
            elif temp < 5.0:
                state = "WARN_FREEZE"
                
            success = send_telemetry(flow, temp, volume, state)
            valve = get_valve_status()
            
            print(f"Iteración {i+1} | Caudal: {flow:.2f} L/min | Temp: {temp:.1f}°C | Vol: {volume:.3f}L | Envío: {'EXITOSO' if success else 'FALLIDO'}")
            time.sleep(1)
            
    except KeyboardInterrupt:
        print("\nSimulación finalizada.")

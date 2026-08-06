import serial
import sys
import struct
import time

def main():
    port = sys.argv[1] if len(sys.argv) > 1 else "COM3"
    baud = 115200
    
    print(f"--- Live Monitor FPGA (Caudal y PWM) ---")
    print(f"Conectando a {port} a {baud} baudios...")
    
    try:
        ser = serial.Serial(port, baud, timeout=2)
    except Exception as e:
        print(f"Error abriendo el puerto {port}: {e}")
        return

    print("Esperando datos (0xAA ... 0x55)...")
    
    while True:
        try:
            if ser.in_waiting >= 6:
                # Buscamos la cabecera 0xAA
                if ser.read(1)[0] == 0xAA:
                    payload = ser.read(5)
                    if len(payload) == 5 and payload[4] == 0x55:
                        pwm_val = (payload[0] << 8) | payload[1]
                        freq_val = (payload[2] << 8) | payload[3]
                        
                        pwm_percent = (pwm_val / 65535.0) * 100.0
                        flow_lmin = (freq_val + 3) / 7.5 if freq_val > 0 else 0.0
                        
                        print(f"[{time.strftime('%H:%M:%S')}] PWM: {pwm_percent:6.2f}% ({pwm_val}) | Freq: {freq_val:3d} Hz -> Caudal: {flow_lmin:5.2f} L/min")
            else:
                time.sleep(0.01)
        except KeyboardInterrupt:
            print("\nMonitor detenido.")
            break
        except Exception as e:
            print(f"Error de lectura: {e}")
            break

    ser.close()

if __name__ == "__main__":
    main()

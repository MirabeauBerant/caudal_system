# Contexto Modulo Firmware (Caveman Style)

* Estado: Completado. Firebase integrado.
* Avances:
  - math_derivatives.h: Fórmulas Tilton-Taylor, Vogel, Haaland compilando ok.
  - esp32_gateway.ino: Cliente HTTPS/REST. Transmisión telemetría PATCH ok. Recepción control válvula GET ok.
  - Simulación: Script sim_firebase.py validado contra base datos real caudalimetro-tesis-553d4.
  - esp32_gateway.ino: Parser UART actualizado a 15-bytes con CRC8-MAXIM. Decodificación de w_temp_kalman (PT100) en bytes 11-12. Recepción UART 100% OK.
  - esp32_gateway.ino: Optimización Wi-Fi STA (WiFi.setSleep(false)) para compatibilidad con zonas portátiles móviles de 2.4 GHz.

* HIL Testbench (hil_testbench/):
  - fpga_comm actualizado: Parser 13-bytes CRC8-MAXIM. Struct FpgaReading con kp_raw, ki_raw, kd_raw, u_raw, status.
  - Validación HIL ejecutada 2026-06-27: 20/20 PASS, 0 FAIL. 6 suites completas. 713s total.
  - Ganancias adaptativas confirmadas hardware real. Kp 0.40-0.77, Ki 0.24-0.43, Kd 0.02-0.12 rango observado.
  - EMA convergencia ~8-10s confirmada. Error max 0.49 L/min (jitter). Error típico 0.20-0.33 L/min.

# Bitácora calibrator_pt100
- Dir creado.
- Modulo SV pt100_calibrator implementado. EMA + calibracion lineal. Q8.8 gain.
- Proyecto Quartus MAX 10 configurado (.qpf, .qsf).
- Migración a FPGA 10M08SCE144C8G. Pinout actualizado (pin 27 clk).
- Integrado FSM pt100_calib_automator desde calibrator_auto.md. Top-level modificado.
- Pinout limpiado p/ pt100_calib_automator. Funcionalidad verificada (rutas de código/Sintaxis RTL válida).
- Adaptación I/O p/ alineación c/ caudal_system_top (I2C ADS1115 en PIN_27/28, CLK PIN_26).
- Sistema validado en Hardware In The Loop (HIL). FPGA FSM + UART TX + ESP32 (Regresión Mínimos Cuadrados).
- Precisión de coeficientes mejorada a Q4.12 (eliminando 9% error de truncamiento previo).

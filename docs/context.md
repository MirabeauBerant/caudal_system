# Bitácora Consolidada (Context)
- Testbench FOPID SV revisado. Bug sobreimpulso negativo corregido en `StrictScoreboard`.
- Simulación completa: settling time 15ms simulados (sp=10) y 7ms (sp=5). Tolerancia Q8.8 alcanzada.
- Informes Mavis analizados. Falla en cálculo `MIN_DUTY` por `CLK_FREQ` escalado confirmada; ignorada en RTL físico.
- Descripción `caudal_system_top.sv` actualizada. Módulos PT100, Kalman, Fuzzy integrados.
- Rúbrica evaluada. Apartado analógico requiere filtro RC antialiasing físico. Firmware/Digital (ADC, Linealizador, Filtro Digital) califica "Excelente (3)".
- Sistema listo validación gravimétrica.
- Testbench general (`test_system_integration.py`) creado e instanciado. Valida lazo cerrado FOPDT, inyección ADC forzada (PT100 mock) y verificación de señales internas (Kalman, estado). Ejecutado asíncronamente mediante `run_general_sim.py`.
- Guía de hardware redactada (`guia_cableado.md`). Especifica level-shifters, Wheatstone+INA+RC, optoaislamiento PWM, y topología GND en estrella.
- Informe técnico completo generado (`informe_tecnico_completo.md`). Detalla arquitectura global, todos los submódulos (Caudal, Temperatura, Control Difuso, FOPID, Telemetría) y resultados consolidados de cocotb.
- Informe IEEE rigor académico (`informe_tecnico_IEEE.md`). Modelo físico (Ecuación Vogel, Reynolds), aproximación Oustaloup (FOPID), lógica Takagi-Sugeno y validación Guía GUM integrados.
- Informe Maestro Total (`informe_maestro_sistema_completo.md`). Consolida Arquitectura Global, RTL FPGA, Acondicionamiento Analógico, Electrónica de Potencia, Firmware ESP32 (FreeRTOS/MQTT) y Dashboard Web IoT.
- Resumen Ejecutivo Visual (`resumen_ejecutivo_visual.md`). Estructurado en las 3 ideas clave con diagramas ASCII.
- Informes Especializados por área redactados:
  1. `informe_especializado_control.md`: FOPID $PI^\lambda D^\mu$, Oustaloup, Takagi-Sugeno, dinámicas anti-golpe de ariete.
  2. `informe_especializado_potencia_acondicionamiento.md`: Puente Wheatstone, INA122, filtro RC anti-aliasing, optoacoplador PC817, MOSFET IRLZ44N, diodo flyback.
  3. `informe_especializado_microelectronica_rtl.md`: Formatos Q8.8/Q16.16, recursos FPGA MAX 10 (1600 LUTs, 12 DSPs), sincronismo.
  4. `informe_especializado_pt100_metrologia.md`: Callendar-Van Dusen, linealización por tramos, Kalman 1D, análisis de incertidumbre GUM ($U = \pm 0.184^\circ\text{C}$).
  5. `informe_especializado_firmware_iot_web.md`: ESP32 FreeRTOS dual-core, trama UART con CRC8 MAXIM, MQTT+TLS, Dashboard Web HTML5/JS/WebSockets.

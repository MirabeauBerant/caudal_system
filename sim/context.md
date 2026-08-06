Auditoría testbench completada.
Falsos positivos externos rechazados:
- Escalado 1ms->1us PWM monitor es exacto (`CLK_PERIOD_NS=20`).
- Frecuencia de pulsos en ventana 1ms es matemáticamente correcta (inyección acelerada).

Mejoras testbench aplicadas:
1. `PlantFOPDT`: Incorporado dead-time (3 pasos) y constante de tiempo real (`alpha=0.2`).
2. `StrictScoreboard`: Añadido settling time con banda tolerancia (+/-384 Q8.8), 5 periodos consecutivos, límite overshoot (25%).
- Bug I2C BFM fixed: self.sda inout jerarquía resuelta.\n
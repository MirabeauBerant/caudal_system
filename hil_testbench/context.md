# Contexto HIL y Banco Real (Nivel 3)

## Estado
- Dispositivo físico detectado en `COM3` (Silicon Labs CP210x USB to UART Bridge).
- Script `hil_runner.py` v3.0 listo para captura de telemetría del banco real.
- Exportación automática a `real_hardware_telemetry.csv`.

## Instrucción de Ejecución
- Cerrar Monitor Serie de Arduino IDE (liberar `COM3`).
- Ejecutar: `python hil_runner.py COM3 60`

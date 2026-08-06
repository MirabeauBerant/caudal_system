# Reglas Modulo HIL Testbench (Caveman Style)

* Target: ESP32 dev board, PlatformIO framework Arduino.
* Estructura: src/ main.cpp, test_runner, test_suites, logger.
* Log persistente: SPIFFS activo setup. Archivo /hil_log.txt.
* Redireccion Serial: macro Serial -> Logger activa. Evita recursividad undef Serial logger.cpp.
* Menu Serial: comandos p (dump log), c (delete log) integrados.
* Test suites: suite 1-6 auto-inician y auto-cierran sesion log.

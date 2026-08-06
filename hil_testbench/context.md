# Contexto Modulo HIL Testbench (Caveman Style)

* Estado: Implementado sistema log persistente .txt.
* Archivos creados:
  - logger.h: clase DualLoggerClass heredada Stream. Macro redireccion Serial activa.
  - logger.cpp: metodos clase DualLoggerClass. Comunicacion directa hardware undef Serial.
* Archivos modificados:
  - test_runner.h: incluye logger.h. Propaga macro suites y runner.
  - main.cpp: incluye logger.h, inicializa SPIFFS setup, comandos p y c menu, inicia/cierra log suites 1-6 y todas.
* Avance: Registro automatico funcionando. Volcado manual 'p' y borrado 'c' listos.
* Pruebas HIL: Analizado log resultados HIL.txt. Identificados dos fallos testbench:
  - pulse_gen.cpp: setFlowRate a alta tasa en suite senoidal reinicia constantemente m_lastToggleUs (bloquea pin a 0 Hz).
  - config.h: discrepancia modelo (HIL lineal sin offset vs FPGA con offset nominal +3). Explicacion offset sistematico +0.33 L/min.

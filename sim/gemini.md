# Reglas de Simulacion Cocotb (Caveman Style)

* Target: Testbench cocotb para caudal_system.
* Herramientas: cocotb 2.0.1, Python 3.12, Questa Intel Starter Edition (vsim).
* Precision: 1ps. Escala tiempo 1ns.
* Optimo: Uso Timer para esperas largas. Prohibido usar ClockCycles para lapsos mayores a 10 ciclos.
* Codificacion: ASCII estricto en Python. Evitar caracteres Unicode no estandar para compatibilidad cp1252 Windows.

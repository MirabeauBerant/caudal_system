Auditoría RTL completada.
Bugs críticos corregidos:
1. `kalman_temp.sv`: Saturación DSP 64x64 evitada (casteo 32x32->64). Signo `z_q1616` arreglado (`32'(i_temp_q88) <<< 8`). Salida sincronizada con estado actualizado.
2. `fopid_core.sv`: Saturación añadida a acumuladores de ganancia difusa (`MAX_DELTA` +/-32.0).

Falsos positivos de informe Mavis refutados (escalado cocotb es 1000x exacto). RTL preparado síntesis MAX 10.
- Bug Kalman fixed: casteo signed 64-bit explicit.\n- Bug I2C SCL fixed: param I2C_SCL_FREQ sim vs rtl.\n
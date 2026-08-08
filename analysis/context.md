Problema: Usuario reporta display en -18.1°C tras último fix.
Causa: Matemáticamente -18.1°C (-18.08°C real) con RAW=512 SÓLO es posible si el FPGA sigue corriendo el bitstream viejo (OFFSET=5333). Si corriera el nuevo (OFFSET=7360) con RAW=512, saturaría a -20.0°C.
Adicional: El sensor físico debe estar desconectado o en 0V para emitir RAW=512.
Corrección switches: Para ver ADC_RAW, SW1 y SW2 deben estar ON (i_sw=00 -> w_sw_pos=11), no OFF como se dijo antes.

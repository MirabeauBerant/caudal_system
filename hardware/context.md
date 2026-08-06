PT100 SV portado desde Arduino.
Filtro Kalman (Q=0.05, R=0.4) mapeado a EMA en punto fijo (desplazamiento >> 4).
Ecuaciones calibración linealizadas en formato Q16.16.
Módulo RTL `pt100_conditioner.sv` implementado exitosamente.
UART_TX y TX_PACKETIZER SV creados. CRC-8 Dallas implementado en hardware.
Top module `pt100_system_top.sv` creado y conectado.
Verificación lógica completada. Solucionado bug en `tx_packetizer.sv` para evitar pérdida de pulsos `i_temp_valid` consecutivos. FSM optimizada.

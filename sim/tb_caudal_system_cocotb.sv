//=============================================================================
// tb_caudal_system_cocotb.sv — Wrapper para Testbench Cocotb
//=============================================================================
`timescale 1ns / 1ps

module tb_caudal_system_cocotb (
  input  logic        i_clk_50mhz,
  input  logic        i_rst_n,
  input  logic        i_sensor,
  input  logic [3:0]  i_sw,
  output logic [7:0]  o_seg,
  output logic [3:0]  o_dig,
  output logic        o_uart_tx,
  output logic        o_valve_pwm
);

  wire io_adc_scl;
  wire io_adc_sda;

  // Pullups para evitar señales indeterminadas (X) en bus I2C bidireccional
  pullup(io_adc_scl);
  pullup(io_adc_sda);

  // Instancia del top real con constantes de simulación acelerada
  caudal_system_top #(
    .CLK_FREQ       (50000),       // 50 kHz (acelerado 1000x para sim rápida)
    .DEBOUNCE_TICKS (5),           // Reducido para evitar latencia de rebote
    .EMA_SHIFT      (2)            // EMA constante suavizado
  ) dut (
    .i_clk_50mhz (i_clk_50mhz),
    .i_rst_n     (i_rst_n),
    .i_sensor    (i_sensor),
    .i_sw        (i_sw),
    .o_seg       (o_seg),
    .o_dig       (o_dig),
    .o_uart_tx   (o_uart_tx),
    .o_valve_pwm (o_valve_pwm),
    .io_adc_scl  (io_adc_scl),
    .io_adc_sda  (io_adc_sda)
  );

endmodule

//=============================================================================
// tb_caudal_system_top_cocotb.sv — Testbench Wrapper para caudal_system_top
//=============================================================================
`timescale 1ns / 1ps

module tb_caudal_system_top_cocotb (
  input  logic        i_clk_50mhz,
  input  logic        i_rst_n,
  input  logic        i_sensor,
  input  logic [3:0]  i_sw,
  output logic [7:0]  o_seg,
  output logic [3:0]  o_dig,
  output logic        o_uart_tx,
  input  logic        i_uart_rx,
  output logic        o_valve_pwm,
  inout  wire         io_adc_scl,
  inout  wire         io_adc_sda,
  
  // Tristate control drivers para BFM de I2C desde testbench cocotb
  input  logic        tb_sda_drv,
  input  logic        tb_scl_drv,
  output logic        o_obs_sda,
  output logic        o_obs_scl,
  
  // Observabilidad interna para depuracion en cocotb
  output logic signed [15:0] o_obs_adc_raw,
  output logic               o_obs_adc_valid,
  output logic signed [15:0] o_obs_temp_linear,
  output logic signed [15:0] o_obs_temp_kalman,
  output logic signed [15:0] o_obs_flow_cal
);

  // Tristate handling para simulación I2C
  assign io_sda = (tb_sda_drv == 1'b0) ? 1'b0 : 1'bz;
  assign io_scl = (tb_scl_drv == 1'b0) ? 1'b0 : 1'bz;
  
  assign o_obs_sda = io_sda;
  assign o_obs_scl = io_scl;

  // Instancia del top level del sistema
  caudal_system_top #(
    .CLK_FREQ       (5_000_000),   // 5 MHz: 1s sim = 100 ms (BIT_TICKS=43)
    .DEBOUNCE_TICKS (500),
    .EMA_SHIFT      (3),
    .TEMP_SAMPLE_HZ (10),          // 10 Hz muestreo
    .I2C_SCL_FREQ   (100_000)      // 100 kHz SCL
  ) u_top (
    .i_clk_50mhz  (i_clk_50mhz),
    .i_rst_n      (i_rst_n),
    .i_sensor     (i_sensor),
    .i_sw         (i_sw),
    .o_seg        (o_seg),
    .o_dig        (o_dig),
    .o_uart_tx    (o_uart_tx),
    .i_uart_rx    (i_uart_rx),
    .o_valve_pwm  (o_valve_pwm),
    .io_adc_scl   (io_adc_scl),
    .io_adc_sda   (io_adc_sda)
  );

  // Conexión de señales de observabilidad interna
  assign o_obs_adc_raw     = u_top.w_adc_raw;
  assign o_obs_adc_valid   = u_top.w_adc_valid;
  assign o_obs_temp_linear = u_top.w_temp_linear;
  assign o_obs_temp_kalman = u_top.w_temp_kalman;
  assign o_obs_flow_cal    = u_top.w_flow_cal;

endmodule

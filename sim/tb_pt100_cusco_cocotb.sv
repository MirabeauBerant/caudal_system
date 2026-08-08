`timescale 1ns/1ps
//=============================================================================
// tb_pt100_cusco_cocotb.sv — Wrapper Cocotb para subsistema PT100
//
// Instancia pt100_linearizer + kalman_temp con los parámetros REALES
// usados en caudal_system_top.sv (rango Cusco: −20 °C a +80 °C).
//=============================================================================

module tb_pt100_cusco_cocotb (
  input  logic               i_clk,
  input  logic               i_rst_n,
  input  logic signed [15:0] i_adc_raw,
  input  logic               i_valid,

  output logic signed [15:0] o_temp_linear,
  output logic               o_lin_valid,
  output logic signed [15:0] o_temp_kalman,
  output logic               o_kal_valid
);

  // ── Linealización PT100 (parámetros idénticos a caudal_system_top.sv L383-388) ──
  pt100_linearizer #(
    .OFFSET_COUNTS (32'sd5333),
    .SCALE_NUM     (983),
    .SCALE_SHIFT   (10),
    .T_MIN_Q88     (-16'sd5120),   // −20.00 °C
    .T_MAX_Q88     (16'sd20480)    // +80.00 °C
  ) u_lin (
    .i_clk      (i_clk),
    .i_rst_n    (i_rst_n),
    .i_adc_raw  (i_adc_raw),
    .i_valid    (i_valid),
    .o_temp_q88 (o_temp_linear),
    .o_valid    (o_lin_valid)
  );

  // ── Kalman (parámetros idénticos a caudal_system_top.sv L399-402) ──
  kalman_temp #(
    .Q_FIXED  (32'sd3277),
    .R_FIXED  (32'sd26214),
    .X0_FIXED (32'sd1638400)   // 25 °C init
  ) u_kalman (
    .i_clk       (i_clk),
    .i_rst_n     (i_rst_n),
    .i_temp_q88  (o_temp_linear),
    .i_valid     (o_lin_valid),
    .o_temp_filt (o_temp_kalman),
    .o_valid     (o_kal_valid)
  );

endmodule

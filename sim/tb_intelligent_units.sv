`timescale 1ns/1ps

import fuzzy_pkg::*;
import fopid_pkg::*;

module tb_intelligent_units (
  input logic clk,
  input logic rst_n,

  // --- EMA Filter ---
  input  logic [15:0] ema_i_data,
  input  logic        ema_i_valid,
  output logic [15:0] ema_o_filtered,
  output logic        ema_o_valid,

  // --- Kalman Filter ---
  input  logic signed [15:0] kal_i_temp_q88,
  input  logic               kal_i_valid,
  output logic signed [15:0] kal_o_temp_filt,
  output logic               kal_o_valid,

  // --- Fuzzy Supervisor ---
  input  logic signed [15:0] fuzz_i_error,
  input  logic signed [15:0] fuzz_i_deriv,
  input  logic               fuzz_i_valid,
  output logic signed [15:0] fuzz_o_delta_kp,
  output logic signed [15:0] fuzz_o_delta_ki,
  output logic signed [15:0] fuzz_o_delta_kd,
  output logic               fuzz_o_valid
);

  ema_filter #(
    .DATA_WIDTH(16),
    .SHIFT_BITS(1),
    .SIGNED_DATA(0)
  ) u_ema (
    .i_clk(clk),
    .i_rst_n(rst_n),
    .i_data(ema_i_data),
    .i_valid(ema_i_valid),
    .o_filtered(ema_o_filtered),
    .o_valid(ema_o_valid)
  );

  kalman_temp #(
    .Q_FIXED(32'sd3277),
    .R_FIXED(32'sd26214),
    .X0_FIXED(32'sd1638400)
  ) u_kalman (
    .i_clk(clk),
    .i_rst_n(rst_n),
    .i_temp_q88(kal_i_temp_q88),
    .i_valid(kal_i_valid),
    .o_temp_filt(kal_o_temp_filt),
    .o_valid(kal_o_valid)
  );

  fuzzy_supervisor u_fuzzy (
    .i_clk(clk),
    .i_rst_n(rst_n),
    .i_error(fuzz_i_error),
    .i_deriv(fuzz_i_deriv),
    .i_valid(fuzz_i_valid),
    .o_delta_kp(fuzz_o_delta_kp),
    .o_delta_ki(fuzz_o_delta_ki),
    .o_delta_kd(fuzz_o_delta_kd),
    .o_valid(fuzz_o_valid)
  );

endmodule

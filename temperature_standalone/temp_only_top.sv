`timescale 1ns / 1ps

// ==============================================================================
// Módulo: temp_only_top
// Descripción: Top level reducido EXCLUSIVO para probar la cadena de temperatura:
//              I2C (ADS1115) -> PT100 Linearizer -> Kalman Filter -> 7-Segmentos
// ==============================================================================

module temp_only_top #(
  parameter int CLK_FREQ       = 50_000_000,
  parameter int I2C_SCL_FREQ   = 100_000,
  parameter int TEMP_SAMPLE_HZ = 10
)(
  input  logic        i_clk_50mhz,
  input  logic        i_rst_n,

  // Display Mode Switches (negada)
  // 11 = RAW ADC
  // 10 = Temp Linear
  // 01 = Temp Kalman
  // 00 = Temp Kalman
  input  logic [1:0]  i_sw,

  // I2C pines
  inout  wire         io_adc_scl,
  inout  wire         io_adc_sda,

  // Display 7-Segmentos
  output logic [7:0]  o_seg,
  output logic [3:0]  o_dig
);

  // ----------------------------------------------------------------------------
  // Señales Internas
  // ----------------------------------------------------------------------------
  
  // I2C
  logic        w_i2c_valid;
  logic        w_i2c_start;
  logic        w_i2c_stop;
  logic        w_i2c_rw;
  logic [7:0]  w_i2c_data_tx;
  logic        w_i2c_busy;
  logic        w_i2c_ack;
  logic [7:0]  w_i2c_data_rx;
  logic        w_i2c_byte_valid;

  // ADC -> Linearizer
  logic signed [15:0] w_adc_raw;
  logic               w_adc_valid;

  // Linearizer -> Kalman
  logic signed [15:0] w_temp_linear;
  logic               w_temp_lin_valid;

  // Kalman -> Display
  logic signed [15:0] w_temp_kalman;
  logic               w_temp_kal_valid;

  // Display Mux
  logic signed [15:0] w_display_val;

  // ----------------------------------------------------------------------------
  // Instancias
  // ----------------------------------------------------------------------------

  i2c_master #(
    .CLK_FREQ (CLK_FREQ),
    .SCL_FREQ (I2C_SCL_FREQ)
  ) u_i2c_master (
    .i_clk          (i_clk_50mhz),
    .i_rst_n        (i_rst_n),
    .i_valid        (w_i2c_valid),
    .i_start        (w_i2c_start),
    .i_stop         (w_i2c_stop),
    .i_rw           (w_i2c_rw),
    .i_data         (w_i2c_data_tx),
    .o_busy         (w_i2c_busy),
    .o_ack          (w_i2c_ack),
    .o_data         (w_i2c_data_rx),
    .o_byte_valid   (w_i2c_byte_valid),
    .io_scl         (io_adc_scl),
    .io_sda         (io_adc_sda)
  );

  ads1115_ctrl #(
    .CLK_FREQ    (CLK_FREQ),
    .SAMPLE_RATE (TEMP_SAMPLE_HZ),
    .ADS_ADDR    (7'h48)
  ) u_ads1115 (
    .i_clk            (i_clk_50mhz),
    .i_rst_n          (i_rst_n),
    .o_adc_raw        (w_adc_raw),
    .o_valid          (w_adc_valid),
    .o_i2c_valid      (w_i2c_valid),
    .o_i2c_start      (w_i2c_start),
    .o_i2c_stop       (w_i2c_stop),
    .o_i2c_rw         (w_i2c_rw),
    .o_i2c_data       (w_i2c_data_tx),
    .i_i2c_busy       (w_i2c_busy),
    .i_i2c_ack        (w_i2c_ack),
    .i_i2c_data       (w_i2c_data_rx),
    .i_i2c_byte_valid (w_i2c_byte_valid)
  );

  pt100_linearizer #(
    .OFFSET_COUNTS (32'sd5333),   // 1.00V = 0°C (Offset para rango -20°C a +80°C)
    .SCALE_NUM     (983),        // Escala 100°C Span sobre 5V (0.96 en Q8.8 * 1024 = 983)
    .SCALE_SHIFT   (10),
    .T_MIN_Q88     (-16'sd5120),  // Límite mínimo: -20.00 °C (-20 * 256)
    .T_MAX_Q88     (16'sd20480)   // Límite máximo: +80.00 °C (+80 * 256)
  ) u_pt100_lin (
    .i_clk      (i_clk_50mhz),
    .i_rst_n    (i_rst_n),
    .i_adc_raw  (w_adc_raw),
    .i_valid    (w_adc_valid),
    .o_temp_q88 (w_temp_linear),
    .o_valid    (w_temp_lin_valid)
  );

  kalman_temp #(
    .Q_FIXED  (32'sd3277),
    .R_FIXED  (32'sd26214),
    .X0_FIXED (32'sd1638400)
  ) u_kalman_temp (
    .i_clk       (i_clk_50mhz),
    .i_rst_n     (i_rst_n),
    .i_temp_q88  (w_temp_linear),
    .i_valid     (w_temp_lin_valid),
    .o_temp_filt (w_temp_kalman),
    .o_valid     (w_temp_kal_valid)
  );

  // Selector de visualización (Lógica Negada)
  always_comb begin
    case (i_sw)
      2'b11: w_display_val = w_adc_raw;          // OFF OFF: ADC RAW
      2'b10: w_display_val = w_temp_linear;      // OFF ON:  Temp Lineal
      default: w_display_val = w_temp_kalman;    // ON ON / ON OFF: Temp Kalman
    endcase
  end

  seven_seg_driver #(
    .CLK_FREQ   (CLK_FREQ),
    .REFRESH_HZ (1000),
    .NUM_DIGITS (4)
  ) u_7seg (
    .i_clk      (i_clk_50mhz),
    .i_rst_n    (i_rst_n),
    .i_value    (w_display_val),
    .o_segments (o_seg),
    .o_digit_en (o_dig)
  );

endmodule

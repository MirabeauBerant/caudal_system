//=============================================================================
// tb_temp_display_cocotb.sv — Wrapper Cocotb para Pipeline de Temperatura
//
// Proyecto : Caudalímetro Difuso Embebido en FPGA
// Target   : Verificación funcional del pipeline:
//            ADS1115 (I2C) → PT100 Linearizer → Kalman → 7-Seg Display
//
// Descripción:
//   Wrapper de simulación que expone señales internas del pipeline de
//   temperatura como puertos observables por cocotb. Incluye:
//     - Bus I2C bidireccional con pullups internos
//     - Inyección directa de ADC raw (bypass I2C) para test aislado
//     - Observación de todas las etapas del pipeline
//     - Selección del modo de display via i_sw
//
// Modos de operación:
//   i_force_adc = 0 → Pipeline I2C real (ADS1115 ctrl + I2C master)
//   i_force_adc = 1 → Bypass: i_force_adc_val inyectado directamente
//=============================================================================
`timescale 1ns / 1ps

module tb_temp_display_cocotb (
  // ── Entradas de control ──
  input  logic        i_clk_50mhz,
  input  logic        i_rst_n,
  input  logic        i_sensor,
  input  logic [3:0]  i_sw,

  // ── Salidas del display 7-segmentos ──
  output logic [7:0]  o_seg,
  output logic [3:0]  o_dig,

  // ── Salidas auxiliares ──
  output logic        o_uart_tx,
  output logic        o_valve_pwm,

  // ── Observación de pipeline de temperatura (solo lectura) ──
  output logic signed [15:0] o_obs_adc_raw,
  output logic               o_obs_adc_valid,
  output logic signed [15:0] o_obs_temp_linear,
  output logic               o_obs_temp_lin_valid,
  output logic signed [15:0] o_obs_temp_kalman,
  output logic               o_obs_temp_kal_valid,
  output logic        [15:0] o_obs_display_val,

  // ── Observación de señales de control ──
  output logic signed [15:0] o_obs_flow_cal,
  output logic        [15:0] o_obs_setpoint,

  // ── Observación de estado de switches ──
  output logic        [3:0]  o_obs_sw_pos
);

  // ── Bus I2C con pullups y hooks para Python ──
  wire io_adc_scl;
  wire io_adc_sda;
  pullup(io_adc_scl);
  pullup(io_adc_sda);

  // Hooks para que Cocotb pueda manejar SDA sin problemas de inout/Z
  logic tb_sda_drv = 1'b1;
  assign io_adc_sda = (tb_sda_drv == 1'b0) ? 1'b0 : 1'bz;

  assign o_obs_sda = io_adc_sda;
  assign o_obs_scl = io_adc_scl;


  // ── Instancia del DUT con parámetros de simulación acelerada ──
  caudal_system_top #(
    .CLK_FREQ       (50_000),     // 50 kHz (acelerado 1000x)
    .DEBOUNCE_TICKS (5),
    .EMA_SHIFT      (1),
    .TEMP_SAMPLE_HZ (10),         // 10 Hz → SAMPLE_TICKS = 5000 ciclos
    .I2C_SCL_FREQ   (1000)        // 1 kHz para simulacion (divisor=12)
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

  // ══════════════════════════════════════════════════════════════════════════
  //  OBSERVACIÓN DE SEÑALES INTERNAS (acceso jerárquico desde wrapper)
  // ══════════════════════════════════════════════════════════════════════════

  assign o_obs_adc_raw        = dut.w_adc_raw;
  assign o_obs_adc_valid      = dut.w_adc_valid;
  assign o_obs_temp_linear    = dut.w_temp_linear;
  assign o_obs_temp_lin_valid = dut.w_temp_lin_valid;
  assign o_obs_temp_kalman    = dut.w_temp_kalman;
  assign o_obs_temp_kal_valid = dut.w_temp_kal_valid;
  assign o_obs_display_val    = dut.w_display_val;
  assign o_obs_flow_cal       = dut.w_flow_cal;
  assign o_obs_setpoint       = dut.w_setpoint;
  assign o_obs_sw_pos         = dut.w_sw_pos;

endmodule

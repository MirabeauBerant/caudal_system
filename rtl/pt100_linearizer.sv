//=============================================================================
// pt100_linearizer.sv — Linealización PT100 (ADC 16-bit → Temperatura Q8.8)
//
// Proyecto : Caudalímetro Difuso Embebido en FPGA
// Target   : Intel MAX 10 (10M08SCE144C8G) · 50 MHz
//
// Descripción:
//   Convierte el resultado signed de 16 bits del ADS1115 a temperatura en
//   grados Celsius en formato punto fijo Q8.8 (signed 16-bit, °C × 256).
//
//   ADS1115 configurado: PGA = ±6.144 V → 1 LSB = 187.5 µV.
//   Acondicionador PT100 (calibrado en hardware):
//     V_offset de placa = 0.144 V  → OFFSET = 768 cuentas
//     V a 0 °C          = 0.540 V  → VMIN   = 2880 cuentas
//     Pendiente         = 100 °C / 2.55 V = 39.216 °C/V
//
//   Conversión (aritmética entera, sin FPU):
//
//   Paso 1: raw_corr = raw_adc − OFFSET_COUNTS
//           OFFSET_COUNTS = round((0.144 + 0.540) / 0.0001875) = 3648
//
//   Paso 2: T_Q88 = raw_corr × 32 / 17   (≈ raw_corr × 1882 >> 10)
//           32/17 = 1.882 ≈ 1882/1000 → implementado como:
//           T_Q88 = (raw_corr × SCALE_NUM) >> SCALE_SHIFT
//           con SCALE_NUM=1882, SCALE_SHIFT=10  (error < 0.05%)
//
//   Paso 3: Saturación a [T_MIN_Q88, T_MAX_Q88]
//
// Pipeline: 2 etapas → latencia 2 ciclos
// Recursos: ~45 FFs, ~65 LUTs (1 multiplicador 16×12 constante)
//=============================================================================

module pt100_linearizer #(
  parameter int signed   OFFSET_COUNTS = 32'sd4267,    // Offset estandarizado 0.80V
  parameter int unsigned SCALE_NUM     = 1928,          // Numerador escala × 2^10
  parameter int unsigned SCALE_SHIFT   = 10,            // Bits de desplazamiento
  parameter int signed   T_MIN_Q88     = -16'sd2560,    // -10 °C en Q8.8 (-10 * 256)
  parameter int signed   T_MAX_Q88     = 16'sd23040     // 90 °C en Q8.8 (90 * 256)
)(
  input  logic               i_clk,
  input  logic               i_rst_n,

  input  logic signed [15:0] i_adc_raw,   // Código ADC ADS1115 (signed Q16.0)
  input  logic               i_valid,

  output logic signed [15:0] o_temp_q88,  // Temperatura Q8.8 (°C × 256, signed)
  output logic               o_valid
);

  // ══════════════════════════════════════════════════════════════════════════
  //  ETAPA 1 — Compensación de offset (latencia 1 ciclo)
  // ══════════════════════════════════════════════════════════════════════════

  logic signed [16:0] r_raw_corr;  // Extendido a 17 bits para preservar signo
  logic               r_valid_p1;

  always_ff @(posedge i_clk or negedge i_rst_n) begin
    if (!i_rst_n) begin
      r_raw_corr <= '0;
      r_valid_p1 <= 1'b0;
    end else begin
      r_valid_p1 <= i_valid;
      if (i_valid)
        // Extensión de signo + sustracción del offset total
        r_raw_corr <= {i_adc_raw[15], i_adc_raw} - OFFSET_COUNTS;
    end
  end

  // ══════════════════════════════════════════════════════════════════════════
  //  ETAPA 2 — Escala y saturación (latencia 1 ciclo)
  //            T_Q88 = clamp(raw_corr × SCALE_NUM >> SCALE_SHIFT, MIN, MAX)
  // ══════════════════════════════════════════════════════════════════════════

  always_ff @(posedge i_clk or negedge i_rst_n) begin
    if (!i_rst_n) begin
      o_temp_q88 <= 16'd0;
      o_valid    <= 1'b0;
    end else begin
      o_valid <= r_valid_p1;

      if (r_valid_p1) begin
        automatic logic signed [31:0] product;
        automatic logic signed [15:0] t_calc;
        
        // Multiplicación con signo (r_raw_corr puede ser negativo para T < 0°C)
        product = r_raw_corr * $signed({15'd0, SCALE_NUM});

        // Desplazamiento aritmético para volver a Q8.8
        t_calc = 16'(product >>> SCALE_SHIFT);

        // Saturación a límites (T_MIN_Q88 a T_MAX_Q88)
        if (t_calc <= T_MIN_Q88) begin
          o_temp_q88 <= T_MIN_Q88;
        end else if (t_calc >= T_MAX_Q88) begin
          o_temp_q88 <= T_MAX_Q88;
        end else begin
          o_temp_q88 <= t_calc;
        end
      end
    end
  end

endmodule : pt100_linearizer

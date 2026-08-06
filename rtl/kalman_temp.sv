//=============================================================================
// kalman_temp.sv — Filtro de Kalman Discreto en Punto Fijo Q16.16
//
// Proyecto : Caudalímetro Difuso Embebido en FPGA
// Target   : Intel MAX 10 (10M08SCE144C8G) · 50 MHz
//
// Descripción:
//   Estimador de Kalman unidimensional en aritmética de punto fijo Q16.16
//   (factor de escala = 2^16 = 65536). Atenúa el ruido del ADC de 16 bits
//   manteniendo la capacidad de seguir derivas térmicas (Cusco: ±10°C/hora).
//
//   Ecuaciones del filtro discreto (K = ganancia de Kalman):
//     P_pred  = P + Q                           (predicción de covarianza)
//     K       = P_pred / (P_pred + R)           (ganancia óptima)
//     X_new   = X + K × (z − X)                (actualización del estado)
//     P_new   = (1 − K) × P_pred               (actualización de covarianza)
//
//   Conversión de parámetros a Q16.16:
//     Q = 0.05  → Q_FIXED = round(0.05  × 65536) =  3277
//     R = 0.40  → R_FIXED = round(0.40  × 65536) = 26214
//   Temperatura inicial: 25.0 °C → X0_FIXED = 25 × 65536 = 1638400
//
//   La salida o_temp_filt está en Q8.8 (signed 16-bit) para ser compatible
//   con el resto del pipeline del sistema.
//
// Implementación:
//   - División en punto fijo: K = P_pred × 2^16 / (P_pred + R)
//     implementada como multiplicación por recíproco (iteración de Newton-Raphson
//     NO requerida — se usa división de 64-bit sintetizable por Quartus).
//   - Conversión Q16.16 → Q8.8: desplazamiento de 8 bits a la derecha.
//   - Pipeline de 1 ciclo (latencia total 1 ciclo de reloj).
//
// Parámetros:
//   Q_FIXED — Varianza de proceso en Q16.16 (default: 0.05 × 65536 = 3277)
//   R_FIXED — Varianza de medición en Q16.16 (default: 0.40 × 65536 = 26214)
//   X0_FIXED— Estado inicial en Q16.16 (default: 25°C = 1638400)
//
// Recursos estimados: ~100 FFs, ~200 LUTs (con 2 multiplicadores DSP 18×18)
//=============================================================================

module kalman_temp #(
  parameter int signed Q_FIXED  = 32'sd3277,
  parameter int signed R_FIXED  = 32'sd26214,
  parameter int signed X0_FIXED = 32'sd1638400  // 25 °C inicial
)(
  input  logic        i_clk,
  input  logic        i_rst_n,

  // ── Entrada desde pt100_linearizer (Q8.8) ──
  input  logic signed [15:0] i_temp_q88, // Temperatura medida (Q8.8 °C × 256)
  input  logic               i_valid,    // Strobe: nueva medición disponible

  // ── Salida estimada (Q8.8) ──
  output logic signed [15:0] o_temp_filt, // Temperatura filtrada (Q8.8)
  output logic               o_valid      // Strobe: salida válida
);

  // ══════════════════════════════════════════════════════════════════════════
  //  ESTADO DEL FILTRO (Q16.16)
  // ══════════════════════════════════════════════════════════════════════════

  logic signed [31:0] r_x;   // Estado estimado de temperatura (Q16.16)
  logic signed [31:0] r_p;   // Covarianza del error de estimación (Q16.16)

  // ══════════════════════════════════════════════════════════════════════════
  //  FSM DE UN CICLO — Actualización del filtro cada i_valid
  // ══════════════════════════════════════════════════════════════════════════

  always_ff @(posedge i_clk or negedge i_rst_n) begin
    if (!i_rst_n) begin
      r_x         <= X0_FIXED;
      r_p         <= 32'sd65536; // P0 = 1.0 en Q16.16
      o_temp_filt <= 16'sd6400;  // 25.0 en Q8.8 (25 × 256)
      o_valid     <= 1'b0;
    end else begin
      o_valid <= 1'b0;

      if (i_valid) begin
        automatic logic signed [31:0] z_q1616;
        automatic logic signed [31:0] p_pred;
        automatic logic signed [63:0] k_num;
        automatic logic signed [31:0] k_den;
        automatic logic signed [31:0] k_gain;
        automatic logic signed [31:0] innovation;
        automatic logic signed [63:0] update_term;
        automatic logic signed [63:0] kp_term;
        
        automatic logic signed [63:0] p_pred_64;
        automatic logic signed [63:0] k_den_64;
        automatic logic signed [63:0] k_gain_64;
        automatic logic signed [63:0] innovation_64;
        automatic logic signed [31:0] temp_rounded;
        automatic logic signed [31:0] x_new;
        
        // ── Convertir medición de Q8.8 a Q16.16 (desplazamiento ×256) ──
        z_q1616 = 32'(i_temp_q88) <<< 8;  // Extensión de signo correcta para Q8.8 a Q16.16

        // ── PREDICCIÓN: P_pred = P + Q ──
        p_pred = r_p + Q_FIXED;

        // ── GANANCIA DE KALMAN: K = P_pred / (P_pred + R)  [Q16.16] ──
        p_pred_64 = p_pred;
        k_num  = p_pred_64 <<< 16;
        k_den  = p_pred + R_FIXED;
        k_den_64 = k_den;
        k_gain = k_num / k_den_64;

        // ── ACTUALIZACIÓN DEL ESTADO: X_new = X + K × (z − X) ──
        innovation  = z_q1616 - r_x;
        
        // Asignación explícita a variables signed 64-bit para forzar sign-extension correcta
        // y evitar problemas de casteo unsigned con 64'(...).
        k_gain_64 = k_gain;
        innovation_64 = innovation;
        update_term = k_gain_64 * innovation_64;
        
        x_new = r_x + 32'(update_term >>> 16);
        r_x <= x_new;

        // ── ACTUALIZACIÓN DE COVARIANZA: P_new = (1 − K) × P_pred ──
        // p_pred_64 ya fue asignado arriba
        kp_term = k_gain_64 * p_pred_64;
        r_p     <= p_pred - 32'(kp_term >>> 16);

        // ── CONVERTIR SALIDA Q16.16 → Q8.8 (desplazamiento ÷256) usando el estado actualizado ──
        temp_rounded = x_new + 32'sd128;
        o_temp_filt <= temp_rounded[23:8];
        o_valid     <= 1'b1;
      end
    end
  end

endmodule : kalman_temp

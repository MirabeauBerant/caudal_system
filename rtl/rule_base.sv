//=============================================================================
// rule_base.sv — Base de Reglas Difusas 5×3 Takagi-Sugeno
//
// Proyecto : Caudalímetro Difuso Embebido en FPGA
// Curso    : Sistemas Electrónicos (EL215BLI) — UNSAAC
// Target   : Intel MAX 10 (10M08SCE144C8G) · 50 MHz
//
// Descripción:
//   Evalúa las 15 reglas difusas (5 conjuntos de error × 3 de derivada)
//   del motor Takagi-Sugeno. Para cada regla calcula:
//     1. Fuerza de activación (firing strength): T-norma mínimo
//        w_i = min(μ_error[e], μ_deriv[d])
//     2. Consecuente T-S: valor constante pre-definido en fuzzy_pkg
//        z_i = TS_CONSEQUENT[e][d]
//
//   Los resultados (15 pares {w_i, z_i}) se propagan al defuzzificador
//   para el cálculo del promedio ponderado.
//
// Latencia: 1 ciclo de reloj (registrado a la salida)
// Recursos estimados: ~30 LUTs, ~60 FFs (15 comparadores + 15 registros)
//=============================================================================

import fuzzy_pkg::*;                       // Importar constantes, breakpoints y consecuentes T-S

module rule_base (
  input  logic                   i_clk,    // Reloj del sistema (50 MHz)
  input  logic                   i_rst_n,  // Reset asíncrono activo bajo

  // ── Entradas del fuzzificador (grados de membresía) ──
  input  logic [MU_WIDTH-1:0]    i_mu_error [NUM_SETS_ERROR],  // μ del error (5 valores, 0..255)
  input  logic [MU_WIDTH-1:0]    i_mu_deriv [NUM_SETS_DERIV],  // μ de la derivada (3 valores, 0..255)
  input  logic                   i_valid,  // Strobe: membresías válidas del fuzzificador

  // ── Salidas hacia el defuzzificador ──
  output logic [MU_WIDTH-1:0]            o_firing_strength [NUM_RULES],  // Fuerza de activación (15 reglas)
  output logic signed [OUTPUT_WIDTH-1:0] o_consequent       [NUM_RULES], // Consecuente T-S constante
  output logic                   o_valid   // Strobe: resultados de reglas válidos
);

  // ── Señales combinacionales intermedias ──
  logic [MU_WIDTH-1:0]            w_firing [NUM_RULES]; // Fuerza de activación pre-registro
  logic signed [OUTPUT_WIDTH-1:0] w_conseq [NUM_RULES]; // Consecuentes pre-registro

  // ═══════════════════════════════════════════════════════════════════════
  //  Evaluación combinacional de las 15 reglas (5 error × 3 derivada)
  // ═══════════════════════════════════════════════════════════════════════
  always_comb begin
    for (int e = 0; e < NUM_SETS_ERROR; e++) begin
      for (int d = 0; d < NUM_SETS_DERIV; d++) begin
        // Índice lineal de la regla: r = e × 3 + d (mapea matriz 2D a arreglo 1D).
        automatic int rule_idx = e * NUM_SETS_DERIV + d;

        // T-NORMA MÍNIMO: operador AND difuso → w_i = min(μ_error[e], μ_deriv[d]).
        // Se elige el menor grado de membresía como fuerza de activación.
        if (i_mu_error[e] < i_mu_deriv[d])
          w_firing[rule_idx] = i_mu_error[e]; // Error domina (tiene menor membresía)
        else
          w_firing[rule_idx] = i_mu_deriv[d]; // Derivada domina (tiene menor membresía)

        // CONSECUENTE T-S: valor constante de corrección definido en fuzzy_pkg.
        // Cada par (error, derivada) tiene un consecuente pre-calculado en la matriz.
        w_conseq[rule_idx] = TS_CONSEQUENT[e][d]; // Lookup directo en tabla de constantes
      end
    end
  end

  // ═══════════════════════════════════════════════════════════════════════
  //  Registro de salida (añade 1 ciclo de latencia para pipeline timing)
  // ═══════════════════════════════════════════════════════════════════════
  always_ff @(posedge i_clk or negedge i_rst_n) begin
    if (!i_rst_n) begin
      // RESET: Limpiar todas las fuerzas de activación y consecuentes.
      for (int r = 0; r < NUM_RULES; r++) begin
        o_firing_strength[r] <= '0;        // Fuerza de activación a cero (ninguna regla activa)
        o_consequent[r]      <= '0;        // Consecuente a cero (sin corrección)
      end
      o_valid <= 1'b0;                     // Sin dato válido al arrancar
    end
    else begin
      if (i_valid) begin
        // CAPTURA: Registrar resultados combinacionales cuando hay datos nuevos.
        for (int r = 0; r < NUM_RULES; r++) begin
          o_firing_strength[r] <= w_firing[r]; // Registrar fuerza de activación de cada regla
          o_consequent[r]      <= w_conseq[r]; // Registrar consecuente T-S de cada regla
        end
      end
      // Propagar strobe de validez (1 ciclo de latencia).
      o_valid <= i_valid;                  // El defuzzificador consume en el ciclo siguiente
    end
  end

endmodule : rule_base

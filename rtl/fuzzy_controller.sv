//=============================================================================
// fuzzy_controller.sv — Controlador Difuso Takagi-Sugeno (Wrapper)
//
// Proyecto : Caudalímetro Difuso Embebido en FPGA
// Curso    : Sistemas Electrónicos (EL215BLI) — UNSAAC
// Target   : Intel MAX 10 (10M08SCE144C8G) · 50 MHz
//
// Pipeline: Fuzzifier(1cyc) → RuleBase(1cyc) → Defuzzifier(2cyc) = 4 ciclos
// Recursos estimados: ~300 LUTs, ~150 FFs
//=============================================================================

import fuzzy_pkg::*;

module fuzzy_controller (
  input  logic                            i_clk,         // Reloj del sistema (50 MHz)
  input  logic                            i_rst_n,       // Reset asíncrono activo bajo
  input  logic signed [INPUT_WIDTH-1:0]   i_error,       // Error de caudal signed Q8.8
  input  logic signed [INPUT_WIDTH-1:0]   i_deriv,       // Derivada temporal signed Q8.8
  input  logic                            i_valid,       // Strobe: entradas válidas
  output logic signed [OUTPUT_WIDTH-1:0]  o_correction,  // Corrección difusa T-S signed
  output logic                            o_valid        // Strobe: corrección disponible
);

  // -- Fuzzificador → Base de reglas --
  logic [MU_WIDTH-1:0] mu_error [NUM_SETS_ERROR]; // Membresías error (5 conjuntos)
  logic [MU_WIDTH-1:0] mu_deriv [NUM_SETS_DERIV]; // Membresías derivada (3 conjuntos)
  logic                fuzz_valid;                 // Strobe stage 1

  // -- Base de reglas → Defuzzificador --
  logic [MU_WIDTH-1:0]             firing_strength [NUM_RULES]; // Fuerza activación (15 reglas)
  logic signed [OUTPUT_WIDTH-1:0]  consequent      [NUM_RULES]; // Consecuentes T-S
  logic                            rules_valid;                  // Strobe stage 2

  // ── Etapa 1: Fuzzificador ──
  fuzzifier u_fuzzifier (
    .i_clk      (i_clk),
    .i_rst_n    (i_rst_n),
    .i_error    (i_error),
    .i_deriv    (i_deriv),
    .i_valid    (i_valid),
    .o_mu_error (mu_error),
    .o_mu_deriv (mu_deriv),
    .o_valid    (fuzz_valid)
  );

  // ── Etapa 2: Base de reglas 5×3 ──
  rule_base u_rule_base (
    .i_clk             (i_clk),
    .i_rst_n           (i_rst_n),
    .i_mu_error        (mu_error),
    .i_mu_deriv        (mu_deriv),
    .i_valid           (fuzz_valid),
    .o_firing_strength (firing_strength),
    .o_consequent      (consequent),
    .o_valid           (rules_valid)
  );

  // ── Etapa 3-4: Defuzzificador (promedio ponderado) ──
  defuzzifier u_defuzzifier (
    .i_clk             (i_clk),
    .i_rst_n           (i_rst_n),
    .i_firing_strength (firing_strength),
    .i_consequent      (consequent),
    .i_valid           (rules_valid),
    .o_correction      (o_correction),
    .o_valid           (o_valid)
  );

endmodule : fuzzy_controller

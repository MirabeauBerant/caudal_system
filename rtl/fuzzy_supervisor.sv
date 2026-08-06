//=============================================================================
// fuzzy_supervisor.sv — Supervisor Difuso para Sintonización de Ganancias FOPID
//
// Proyecto : Caudalímetro Híbrido Difuso-FOPID Embebido en FPGA
// Target   : Intel MAX 10 (10M08SCE144C8G) · 50 MHz
//
// Descripción:
//   Recibe el error y su derivada, realiza la fuzzificación, evalúa las reglas
//   difusas para obtener la fuerza de activación, y ejecuta 3 defuzzificadores
//   paralelos para calcular las variaciones de las ganancias delta_Kp, delta_Ki, delta_Kd.
//=============================================================================

import fuzzy_pkg::*;

module fuzzy_supervisor (
  input  logic                            i_clk,         // Reloj del sistema (50 MHz)
  input  logic                            i_rst_n,       // Reset asíncrono activo bajo
  input  logic signed [INPUT_WIDTH-1:0]   i_error,       // Error de caudal signed Q8.8
  input  logic signed [INPUT_WIDTH-1:0]   i_deriv,       // Derivada temporal signed Q8.8 (o Hz/s)
  input  logic                            i_valid,       // Strobe: entradas válidas
  output logic signed [OUTPUT_WIDTH-1:0]  o_delta_kp,    // Variación de Kp signed Q8.8
  output logic signed [OUTPUT_WIDTH-1:0]  o_delta_ki,    // Variación de Ki signed Q8.8
  output logic signed [OUTPUT_WIDTH-1:0]  o_delta_kd,    // Variación de Kd signed Q8.8
  output logic                            o_valid        // Strobe: variaciones calculadas y listas
);

  // -- Fuzzificador → Base de reglas --
  logic [MU_WIDTH-1:0] mu_error [NUM_SETS_ERROR];
  logic [MU_WIDTH-1:0] mu_deriv [NUM_SETS_DERIV];
  logic                fuzz_valid;

  // -- Firing strengths compartidos para las reglas --
  logic [MU_WIDTH-1:0] firing_strength [NUM_RULES];
  logic                rules_valid;

  // -- Consecuentes específicos para cada ganancia --
  logic signed [OUTPUT_WIDTH-1:0] consequent_kp [NUM_RULES];
  logic signed [OUTPUT_WIDTH-1:0] consequent_ki [NUM_RULES];
  logic signed [OUTPUT_WIDTH-1:0] consequent_kd [NUM_RULES];

  // ── 1. Fuzzificador ──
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

  // ── 2. Base de reglas unificada (5 error × 3 derivada) ──
  // Calcula firing_strength una sola vez y mapea consecuentes
  always_comb begin
    for (int e = 0; e < NUM_SETS_ERROR; e++) begin
      for (int d = 0; d < NUM_SETS_DERIV; d++) begin
        automatic int rule_idx = e * NUM_SETS_DERIV + d;

        // T-norma mínimo
        if (mu_error[e] < mu_deriv[d])
          firing_strength[rule_idx] = mu_error[e];
        else
          firing_strength[rule_idx] = mu_deriv[d];

        // Mapear consecuentes desde las tablas del paquete
        consequent_kp[rule_idx] = TS_CONSEQUENT_KP[e][d];
        consequent_ki[rule_idx] = TS_CONSEQUENT_KI[e][d];
        consequent_kd[rule_idx] = TS_CONSEQUENT_KD[e][d];
      end
    end
  end

  // Registro de sincronización para propagación por el pipeline
  always_ff @(posedge i_clk or negedge i_rst_n) begin
    if (!i_rst_n)
      rules_valid <= 1'b0;
    else
      rules_valid <= fuzz_valid;
  end

  // Signals para capturar validez de defuzzificadores
  logic valid_kp, valid_ki, valid_kd;
  assign o_valid = valid_kp; // Los tres terminan exactamente al mismo tiempo

  // ── 3. Defuzzificadores paralelos ──

  defuzzifier u_defuz_kp (
    .i_clk             (i_clk),
    .i_rst_n           (i_rst_n),
    .i_firing_strength (firing_strength),
    .i_consequent      (consequent_kp),
    .i_valid           (rules_valid),
    .o_correction      (o_delta_kp),
    .o_valid           (valid_kp)
  );

  defuzzifier u_defuz_ki (
    .i_clk             (i_clk),
    .i_rst_n           (i_rst_n),
    .i_firing_strength (firing_strength),
    .i_consequent      (consequent_ki),
    .i_valid           (rules_valid),
    .o_correction      (o_delta_ki),
    .o_valid           (valid_ki)
  );

  defuzzifier u_defuz_kd (
    .i_clk             (i_clk),
    .i_rst_n           (i_rst_n),
    .i_firing_strength (firing_strength),
    .i_consequent      (consequent_kd),
    .i_valid           (rules_valid),
    .o_correction      (o_delta_kd),
    .o_valid           (valid_kd)
  );

endmodule : fuzzy_supervisor

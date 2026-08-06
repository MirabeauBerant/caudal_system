//=============================================================================
// defuzzifier.sv — Defuzzificación Takagi-Sugeno con División Exacta
//
// Proyecto : Caudalímetro Difuso-FOPID Embebido en FPGA
// Target   : Intel MAX 10 (10M08SCE144C8G) · 50 MHz
//
// Descripción:
//   Calcula la salida crisp del motor difuso mediante promedio ponderado:
//     y = Σ(w_i · z_i) / Σ(w_i)
//
//   Pipeline:
//     Etapa 1 (1 ciclo): Acumula numerador Σ(w_i×z_i) y denominador Σ(w_i)
//     Etapa 2 (ACC_WIDTH ciclos): División iterativa restoring (exacta)
//
// FIX v2: Reemplazada la división por shift (error hasta 100%) con un
//   divisor iterativo restoring que produce resultado EXACTO.
//   Impacto en latencia: de 2 ciclos → ACC_WIDTH+2 ciclos.
//   Irrelevante con Ts = 1 segundo (pipeline completo < 1 μs).
//
// Recursos estimados: ~110 LUTs, ~60 FFs
//=============================================================================

import fuzzy_pkg::*;

module defuzzifier (
  input  logic                            i_clk,
  input  logic                            i_rst_n,
  input  logic [MU_WIDTH-1:0]             i_firing_strength [NUM_RULES],
  input  logic signed [OUTPUT_WIDTH-1:0]  i_consequent      [NUM_RULES],
  input  logic                            i_valid,
  output logic signed [OUTPUT_WIDTH-1:0]  o_correction,
  output logic                            o_valid
);

  // ═══════════════════════════════════════════════════════════════════════
  //  FSM: Serial MAC & Restoring Divider (exact signed division)
  // ═══════════════════════════════════════════════════════════════════════
  //
  //  Algoritmo:
  //  - S_ACCUM: 15 ciclos acumulando w_i y w_i*z_i (1 multiplicador 9x16)
  //  - S_DIV: Non-restoring division, ACC_WIDTH iteraciones.
  //  Total ciclos = 15 + 28 + overhead = 45 ciclos @ 50MHz = 900 ns < 1 ms.

  localparam int ACC_WIDTH = 28;

  // FSM states
  typedef enum logic [2:0] {
    S_IDLE  = 3'd0,
    S_ACCUM = 3'd1,
    S_LOAD  = 3'd2,
    S_DIV   = 3'd3,
    S_DONE  = 3'd4
  } div_state_e;

  div_state_e              r_state;
  logic signed [ACC_WIDTH-1:0] r_numerator;      // Numerador registrado
  logic        [MU_WIDTH+3:0]  r_denominator;    // Denominador registrado
  logic                        r_num_neg;         // Signo del numerador original
  logic [ACC_WIDTH-1:0]        r_num_abs;         // Valor absoluto del numerador
  logic [ACC_WIDTH-1:0]        r_remainder;       // Remainder para restoring division
  logic [ACC_WIDTH-1:0]        r_quotient;        // Cociente parcial
  logic [ACC_WIDTH:0]          r_denom_ext;       // Denominador extendido a ACC_WIDTH+1
  logic [$clog2(ACC_WIDTH)-1:0] r_count;          // Contador de iteraciones (hasta 28)
  logic [$clog2(NUM_RULES):0]   r_rule_idx;       // Indice de regla para MAC
  logic                        r_stage1_valid;    // Strobe de valid

  // Señales combinacionales
  logic [ACC_WIDTH:0]          w_trial_sub;       // Resta tentativa (remainder - denominator)
  logic signed [24:0]          w_mac_prod;        // Multiplicacion 9-bit x 16-bit = 25-bit

  assign w_trial_sub = {r_remainder, r_quotient[ACC_WIDTH-1]} - {1'b0, r_denom_ext[ACC_WIDTH-1:0]};
  assign w_mac_prod = $signed({1'b0, i_firing_strength[r_rule_idx]}) * i_consequent[r_rule_idx];

  always_ff @(posedge i_clk or negedge i_rst_n) begin
    if (!i_rst_n) begin
      r_state        <= S_IDLE;
      r_numerator    <= '0;
      r_denominator  <= '0;
      r_num_neg      <= 1'b0;
      r_num_abs      <= '0;
      r_remainder    <= '0;
      r_quotient     <= '0;
      r_denom_ext    <= '0;
      r_count        <= '0;
      r_rule_idx     <= '0;
      r_stage1_valid <= 1'b0;
      o_correction   <= '0;
      o_valid        <= 1'b0;
    end
    else begin
      o_valid <= 1'b0;      // Default: no output this cycle

      case (r_state)
        S_IDLE: begin
          if (i_valid) begin
            r_numerator   <= '0;
            r_denominator <= '0;
            r_rule_idx    <= '0;
            r_state       <= S_ACCUM;
          end
        end

        S_ACCUM: begin
          r_numerator   <= r_numerator + ACC_WIDTH'(w_mac_prod);
          r_denominator <= r_denominator + {4'b0, i_firing_strength[r_rule_idx]};
          if (r_rule_idx == NUM_RULES - 1) begin
            r_state <= S_LOAD;
          end else begin
            r_rule_idx <= r_rule_idx + 1'b1;
          end
        end

        S_LOAD: begin
          if (r_denominator == '0) begin
            // Sin activación → corrección = 0
            o_correction <= '0;
            o_valid      <= 1'b1;
            r_state      <= S_IDLE;
          end
          else begin
            // Preparar división: valor absoluto del numerador
            r_num_neg   <= r_numerator[ACC_WIDTH-1];
            r_num_abs   <= r_numerator[ACC_WIDTH-1] ?
                           ACC_WIDTH'(-r_numerator) : ACC_WIDTH'(r_numerator);
            r_remainder <= '0;
            r_quotient  <= r_numerator[ACC_WIDTH-1] ?
                           ACC_WIDTH'(-r_numerator) : ACC_WIDTH'(r_numerator);
            // Extender denominador a ACC_WIDTH+1 bits
            r_denom_ext <= {1'b0, {(ACC_WIDTH-MU_WIDTH-4){1'b0}}, r_denominator};
            r_count     <= '0;
            r_state     <= S_DIV;
          end
        end

        S_DIV: begin
          // Non-restoring division: shift left, try subtract
          if (w_trial_sub[ACC_WIDTH] == 1'b0) begin
            // Remainder >= denominator: subtract succeeded
            r_remainder <= w_trial_sub[ACC_WIDTH-1:0];
            r_quotient  <= {r_quotient[ACC_WIDTH-2:0], 1'b1};
          end
          else begin
            // Remainder < denominator: restore (shift without subtract)
            r_remainder <= {r_remainder[ACC_WIDTH-2:0], r_quotient[ACC_WIDTH-1]};
            r_quotient  <= {r_quotient[ACC_WIDTH-2:0], 1'b0};
          end

          if (r_count == (ACC_WIDTH - 1)) begin
            r_state <= S_DONE;
          end
          else begin
            r_count <= r_count + 1'b1;
          end
        end

        S_DONE: begin
          // Aplicar signo original y saturar a OUTPUT_WIDTH
          if (r_num_neg) begin
            if (r_quotient > ACC_WIDTH'(32768))
              o_correction <= -16'sd32767;       // Saturación negativa
            else
              o_correction <= - (OUTPUT_WIDTH'(r_quotient));
          end
          else begin
            if (r_quotient > ACC_WIDTH'(32767))
              o_correction <= 16'sd32767;        // Saturación positiva
            else
              o_correction <= OUTPUT_WIDTH'(r_quotient);
          end
          o_valid <= 1'b1;
          r_state <= S_IDLE;
        end

        default: r_state <= S_IDLE;
      endcase
    end
  end

endmodule : defuzzifier

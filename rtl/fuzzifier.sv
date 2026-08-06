//=============================================================================
// fuzzifier.sv — Módulo de Fuzzificación Optimizado
//
// Proyecto : Caudalímetro Difuso-FOPID Embebido en FPGA
// Target   : Intel MAX 10 (10M08SCE144C8G) · 50 MHz
//
// Descripción:
//   Evalúa funciones de membresía triangulares para dos variables
//   de entrada (Error y Derivada) produciendo grados μ [0..255].
//
// OPTIMIZACIÓN v2: Eliminadas TODAS las divisiones de 32-bit.
//   Método: Multiplicación por recíproco precomputado + shift aritmético.
//   Para denominador constante D: x/D ≈ (x × RECIP) >>> FRAC_BITS
//   donde RECIP = round(2^FRAC_BITS / D).
//
//   Ahorro estimado: ~3500 LUTs (de ~5000 a ~1500).
//
// Latencia: 1 ciclo de reloj (registrado a la salida)
//=============================================================================

import fuzzy_pkg::*;

module fuzzifier (
  input  logic                          i_clk,
  input  logic                          i_rst_n,
  input  logic signed [INPUT_WIDTH-1:0] i_error,    // Error Q8.8 (o Hz/s para derivada)
  input  logic signed [INPUT_WIDTH-1:0] i_deriv,    // Derivada signed
  input  logic                          i_valid,
  output logic [MU_WIDTH-1:0]           o_mu_error [NUM_SETS_ERROR],
  output logic [MU_WIDTH-1:0]           o_mu_deriv [NUM_SETS_DERIV],
  output logic                          o_valid
);

  // ═══════════════════════════════════════════════════════════════════════
  //  Recíprocos precomputados para cada pendiente de triángulo
  // ═══════════════════════════════════════════════════════════════════════
  //
  //  μ = MU_MAX × (distance) / (width)
  //  Reemplazamos:  μ = (MU_MAX × distance × RECIP) >>> FRAC
  //
  //  FRAC_BITS = 16 → RECIP = round(2^16 / width)
  //  Error triángulos: width = center-left = right-center
  //    NB: L→C = -4608-(-7680) = 3072 → RECIP = 65536/3072 = 21
  //    NS: L→C = -1536-(-4608) = 3072 → RECIP = 21
  //    ZE: L→C = 0-(-1536)     = 1536 → RECIP = 43  (65536/1536=42.67)
  //    PS: L→C = 1536-0         = 1536 → RECIP = 43
  //    PB: L→C = 4608-1536      = 3072 → RECIP = 21
  //  Rampas descendentes (C→R) son simétricas.
  //
  //  Derivada triángulos: width = 16 (Hz/s)
  //    RECIP = 65536/16 = 4096

  localparam int FRAC = 16;

  // Recíprocos para error (ancho de pendiente en Q8.8 units)
  // ERR_BP: NB[-7680,-4608,-1536], NS[-4608,-1536,0],
  //         ZE[-1536,0,1536], PS[0,1536,4608], PB[1536,4608,7680]
  // Pendientes: 3072 (NB asc, NB desc, NS asc, PB asc, PB desc, PS desc)
  //             1536 (NS desc=1536, ZE asc=1536, ZE desc=1536, PS asc=1536)
  localparam int unsigned RECIP_3072 = 32'd21;   // 2^16 / 3072 ≈ 21.33
  localparam int unsigned RECIP_1536 = 32'd43;   // 2^16 / 1536 ≈ 42.67
  localparam int unsigned RECIP_4608 = 32'd14;   // 2^16 / 4608 ≈ 14.22

  // Recíprocos para derivada (ancho de pendiente en Hz/s)
  // DRV_BP: NEG[-32,-16,0], ZERO[-16,0,16], POS[0,16,32]
  // Pendientes: 16 (todas iguales)
  localparam int unsigned RECIP_16 = 32'd4096;   // 2^16 / 16 = 4096 exacto

  // ═══════════════════════════════════════════════════════════════════════
  //  Función: evalúa membresía triangular SIN divisor hardware
  // ═══════════════════════════════════════════════════════════════════════
  function automatic logic [MU_WIDTH-1:0] calc_mu_nodiv(
    input logic signed [INPUT_WIDTH-1:0] x,
    input logic signed [INPUT_WIDTH-1:0] left_pt,
    input logic signed [INPUT_WIDTH-1:0] center_pt,
    input logic signed [INPUT_WIDTH-1:0] right_pt,
    input int unsigned                   recip_asc,   // 2^FRAC / (center - left)
    input int unsigned                   recip_desc   // 2^FRAC / (right - center)
  );
    logic signed [31:0] distance;
    logic        [31:0] product;

    if (x <= left_pt || x >= right_pt) begin
      return '0;                                  // Fuera del soporte
    end
    else if (x <= center_pt) begin
      // Rampa ascendente: μ = MU_MAX × (x - L) × RECIP_ASC >>> FRAC
      distance = 32'(x) - 32'(left_pt);              // Distancia (siempre positiva aquí)
      product = MU_MAX * distance[15:0] * recip_asc;
      // Shift derecho por FRAC y saturar a 8 bits
      if ((product >> FRAC) > 32'(MU_MAX))
        return MU_MAX;
      else
        return product[FRAC +: MU_WIDTH];         // Bits [23:16] = resultado
    end
    else begin
      // Rampa descendente: μ = MU_MAX × (R - x) × RECIP_DESC >>> FRAC
      distance = 32'(right_pt) - 32'(x);
      product = MU_MAX * distance[15:0] * recip_desc;
      if ((product >> FRAC) > 32'(MU_MAX))
        return MU_MAX;
      else
        return product[FRAC +: MU_WIDTH];
    end
  endfunction


  // ═══════════════════════════════════════════════════════════════════════
  //  Lógica Secuencial: Fuzzificación multiplexada en el tiempo (8 ciclos)
  // ═══════════════════════════════════════════════════════════════════════

  typedef enum logic [1:0] {
    S_IDLE,
    S_CALC,
    S_DONE
  } state_t;

  state_t r_state;
  logic [3:0] r_idx; // 0..7

  // Mux inputs
  logic signed [INPUT_WIDTH-1:0] mux_x;
  logic signed [INPUT_WIDTH-1:0] mux_left;
  logic signed [INPUT_WIDTH-1:0] mux_center;
  logic signed [INPUT_WIDTH-1:0] mux_right;
  int unsigned                   mux_recip_asc;
  int unsigned                   mux_recip_desc;
  
  logic [MU_WIDTH-1:0] w_mu_result;

  always_comb begin
    mux_x = i_error;
    mux_left = '0; mux_center = '0; mux_right = '0;
    mux_recip_asc = RECIP_16; mux_recip_desc = RECIP_16;
    case (r_idx)
      4'd0: begin
        mux_x = i_error; mux_left = ERR_BP[0][0]; mux_center = ERR_BP[0][1]; mux_right = ERR_BP[0][2];
        mux_recip_asc = RECIP_3072; mux_recip_desc = RECIP_3072;
      end
      4'd1: begin
        mux_x = i_error; mux_left = ERR_BP[1][0]; mux_center = ERR_BP[1][1]; mux_right = ERR_BP[1][2];
        mux_recip_asc = RECIP_3072; mux_recip_desc = RECIP_1536;
      end
      4'd2: begin
        mux_x = i_error; mux_left = ERR_BP[2][0]; mux_center = ERR_BP[2][1]; mux_right = ERR_BP[2][2];
        mux_recip_asc = RECIP_1536; mux_recip_desc = RECIP_1536;
      end
      4'd3: begin
        mux_x = i_error; mux_left = ERR_BP[3][0]; mux_center = ERR_BP[3][1]; mux_right = ERR_BP[3][2];
        mux_recip_asc = RECIP_1536; mux_recip_desc = RECIP_3072;
      end
      4'd4: begin
        mux_x = i_error; mux_left = ERR_BP[4][0]; mux_center = ERR_BP[4][1]; mux_right = ERR_BP[4][2];
        mux_recip_asc = RECIP_3072; mux_recip_desc = RECIP_3072;
      end
      4'd5: begin
        mux_x = i_deriv; mux_left = DRV_BP[0][0]; mux_center = DRV_BP[0][1]; mux_right = DRV_BP[0][2];
        mux_recip_asc = RECIP_16; mux_recip_desc = RECIP_16;
      end
      4'd6: begin
        mux_x = i_deriv; mux_left = DRV_BP[1][0]; mux_center = DRV_BP[1][1]; mux_right = DRV_BP[1][2];
        mux_recip_asc = RECIP_16; mux_recip_desc = RECIP_16;
      end
      4'd7: begin
        mux_x = i_deriv; mux_left = DRV_BP[2][0]; mux_center = DRV_BP[2][1]; mux_right = DRV_BP[2][2];
        mux_recip_asc = RECIP_16; mux_recip_desc = RECIP_16;
      end
      default: ;
    endcase
  end

  // ÚNICA instancia combinacional de ALU para calcular membresía
  assign w_mu_result = calc_mu_nodiv(mux_x, mux_left, mux_center, mux_right, mux_recip_asc, mux_recip_desc);

  always_ff @(posedge i_clk or negedge i_rst_n) begin
    if (!i_rst_n) begin
      r_state <= S_IDLE;
      r_idx   <= '0;
      o_valid <= 1'b0;
      for (int i = 0; i < NUM_SETS_ERROR; i++) o_mu_error[i] <= '0;
      for (int j = 0; j < NUM_SETS_DERIV; j++) o_mu_deriv[j] <= '0;
    end
    else begin
      o_valid <= 1'b0;
      case (r_state)
        S_IDLE: begin
          if (i_valid) begin
            r_idx   <= '0;
            r_state <= S_CALC;
          end
        end
        S_CALC: begin
          if (r_idx < 4'd5) begin
            o_mu_error[r_idx] <= w_mu_result;
          end else begin
            o_mu_deriv[r_idx - 4'd5] <= w_mu_result;
          end

          if (r_idx == 4'd7) begin
            r_state <= S_DONE;
          end else begin
            r_idx <= r_idx + 4'd1;
          end
        end
        S_DONE: begin
          o_valid <= 1'b1;
          r_state <= S_IDLE;
        end
      endcase
    end
  end

endmodule : fuzzifier

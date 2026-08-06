//=============================================================================
// biquad_cascade.sv — Filtro IIR en Cascada de Secciones de 2do Orden (SOS)
//=============================================================================

module biquad_cascade #(
  parameter int NUM_SECTIONS = 4,
  parameter int DATA_W  = 16, // Q8.8
  parameter int COEFF_W = 24, // Q8.16
  parameter int STATE_W = 32  // Q16.16
)(
  input  logic clk,
  input  logic rst_n,
  input  logic i_start,
  input  logic signed [DATA_W-1:0]  i_x, // Q8.8
  
  // Coeficientes pasados de forma plana
  input  logic signed [COEFF_W-1:0] i_coeff_b [0:NUM_SECTIONS*3-1],
  input  logic signed [COEFF_W-1:0] i_coeff_a [0:NUM_SECTIONS*2-1],
  
  output logic signed [DATA_W-1:0]  o_y, // Q8.8
  output logic o_done
);

  // Estados internos (Q16.16)
  logic signed [STATE_W-1:0] w [0:NUM_SECTIONS-1][0:1];
  
  // Señales de cálculo intermedio
  logic signed [COEFF_W-1:0] curr_in; // Q8.16
  logic signed [STATE_W-1:0] curr_y;  // Q16.16

  // Multiplicador único para ahorrar DSPs
  logic signed [COEFF_W-1:0] mult_op_a; // 24-bit
  logic signed [STATE_W-1:0] mult_op_b; // 32-bit
  logic signed [55:0]        mult_result; // 24x32 = 56
  
  assign mult_result = mult_op_a * mult_op_b;

  // Función de saturación
  function automatic logic signed [STATE_W-1:0] saturate_q16_16(input logic signed [55:0] val);
    if (val > 56'sd2147483647)
      return 32'sd2147483647;
    else if (val < -56'sd2147483648)
      return -32'sd2147483647 - 32'sd1;
    else
      return val[STATE_W-1:0];
  endfunction

  function automatic logic signed [DATA_W-1:0] saturate_q8_8(input logic signed [STATE_W-1:0] val);
    if (val > 32'sd32767)
      return 16'sd32767;
    else if (val < -32'sd32768)
      return -16'sd32767 - 16'sd1;
    else
      return val[DATA_W-1:0];
  endfunction

  typedef enum logic [2:0] {
    S_IDLE,
    S_Y_CALC,
    S_W1_CALC_1,
    S_W1_CALC_2,
    S_W2_CALC_1,
    S_W2_CALC_2,
    S_NEXT_SEC
  } state_t;

  state_t r_state;
  logic [2:0] r_sec; // Índice de sección actual (0 a NUM_SECTIONS-1)
  
  logic signed [55:0] r_tmp_acc; // Acumulador temporal para w1_new y w2_new

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      r_state <= S_IDLE;
      r_sec   <= '0;
      o_y     <= '0;
      o_done  <= 1'b0;
      curr_in <= '0;
      curr_y  <= '0;
      r_tmp_acc <= '0;
      mult_op_a <= '0;
      mult_op_b <= '0;
      for (int i = 0; i < NUM_SECTIONS; i++) begin
        w[i][0] <= '0;
        w[i][1] <= '0;
      end
    end else begin
      o_done <= 1'b0;

      case (r_state)
        S_IDLE: begin
          if (i_start) begin
            curr_in <= i_x <<< 8; // Convertir Q8.8 a Q8.16
            r_sec   <= '0;
            r_state <= S_Y_CALC;
            // Preparar mult_result = b0 * curr_in para ciclo próximo
            mult_op_a <= i_coeff_b[0];
            mult_op_b <= 32'(i_x <<< 8);
          end
        end

        S_Y_CALC: begin
          // y_ext = b0*curr_in + (w1 << 16)
          // mult_result ya tiene b0*curr_in (Q8.16 * Q8.16 = Q16.32)
          // w1 está en Q16.16 -> (w1 <<< 16) es Q16.32
          automatic logic signed [55:0] y_ext = mult_result + (56'(w[r_sec][0]) <<< 16);
          // y_q = (y_ext + (1<<15)) >>> 16 -> Q16.16
          curr_y <= saturate_q16_16((y_ext + 56'sd32768) >>> 16);
          
          // Preparar mult para w1_new: b1 * curr_in
          mult_op_a <= i_coeff_b[r_sec*3 + 1];
          mult_op_b <= 32'(curr_in);
          r_state   <= S_W1_CALC_1;
        end

        S_W1_CALC_1: begin
          // Guardamos b1*curr_in + (w2 << 16)
          r_tmp_acc <= mult_result + (56'(w[r_sec][1]) <<< 16);
          
          // Preparar mult_a1: a1 * y_q
          mult_op_a <= i_coeff_a[r_sec*2 + 0];
          mult_op_b <= 32'(curr_y); // que es Q16.16
          r_state   <= S_W1_CALC_2;
        end

        S_W1_CALC_2: begin
          // w1_new = tmp_acc - a1*y_q
          automatic logic signed [55:0] w1_new = r_tmp_acc - mult_result;
          w[r_sec][0] <= saturate_q16_16((w1_new + 56'sd32768) >>> 16);
          
          // Preparar mult para w2_new: b2 * curr_in
          mult_op_a <= i_coeff_b[r_sec*3 + 2];
          mult_op_b <= 32'(curr_in);
          r_state   <= S_W2_CALC_1;
        end

        S_W2_CALC_1: begin
          r_tmp_acc <= mult_result;
          
          // Preparar mult_a2: a2 * y_q
          mult_op_a <= i_coeff_a[r_sec*2 + 1];
          mult_op_b <= 32'(curr_y);
          r_state   <= S_W2_CALC_2;
        end

        S_W2_CALC_2: begin
          // w2_new = tmp_acc - a2*y_q
          automatic logic signed [55:0] w2_new = r_tmp_acc - mult_result;
          w[r_sec][1] <= saturate_q16_16((w2_new + 56'sd32768) >>> 16);
          r_state   <= S_NEXT_SEC;
        end

        S_NEXT_SEC: begin
          if (r_sec == NUM_SECTIONS - 1) begin
            // Fin de la cascada
            // out_q8_8 = (curr_y + (1<<7)) >>> 8
            o_y <= saturate_q8_8((curr_y + 32'sd128) >>> 8);
            o_done <= 1'b1;
            r_state <= S_IDLE;
          end else begin
            // Avanzar a la siguiente sección
            curr_in <= curr_y;
            r_sec   <= r_sec + 3'd1;
            // Preparar b0 * curr_in para la siguiente iteración
            mult_op_a <= i_coeff_b[(r_sec + 1)*3 + 0];
            mult_op_b <= 32'(curr_y);
            r_state   <= S_Y_CALC;
          end
        end
      endcase
    end
  end

endmodule

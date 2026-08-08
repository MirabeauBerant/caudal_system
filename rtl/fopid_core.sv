//=============================================================================
// fopid_core.sv — Núcleo FOPID con Filtros IIR Oustaloup (Biquads SOS)
//=============================================================================
import fopid_pkg::*;
import fopid_coeffs_pkg::*;

module fopid_core #(
  parameter int DATA_W  = 16, // Q8.8
  parameter int COEFF_W = 24  // Q8.16
)(
  input  logic                  clk,
  input  logic                  rst_n,
  input  logic                  i_start,
  // Error de lazo
  input  logic signed [DATA_W-1:0]  i_error,       // e[n] Q8.8
  // Ganancias base configurables
  input  logic signed [COEFF_W-1:0] i_kp_base,     // Kp_base Q8.16
  input  logic signed [COEFF_W-1:0] i_ki_base,     // Ki_base Q8.16
  input  logic signed [COEFF_W-1:0] i_kd_base,     // Kd_base Q8.16
  // Variaciones provenientes del supervisor difuso
  input  logic signed [DATA_W-1:0]  i_delta_kp,    // delta_Kp Q8.8
  input  logic signed [DATA_W-1:0]  i_delta_ki,    // delta_Ki Q8.8
  input  logic signed [DATA_W-1:0]  i_delta_kd,    // delta_Kd Q8.8
  // Salida de control y sincronismo
  output logic signed [DATA_W-1:0]  o_control,     // u[n] Q8.8 (saturado)
  output logic signed [DATA_W-1:0]  o_kp_eff,      // Kp efectivo Q8.8 (debug)
  output logic signed [DATA_W-1:0]  o_ki_eff,      // Ki efectivo Q8.8 (debug)
  output logic signed [DATA_W-1:0]  o_kd_eff,      // Kd efectivo Q8.8 (debug)
  output logic                  o_done
);

  // ═══════════════════════════════════════════════════════════════════════
  //  Cálculo de Ganancias y Acumulación
  // ═══════════════════════════════════════════════════════════════════════
  logic signed [COEFF_W-1:0] kp_eff, ki_eff, kd_eff;
  logic signed [COEFF_W-1:0] r_delta_kp, r_delta_ki, r_delta_kd;
  
  localparam signed [COEFF_W-1:0] MAX_DELTA = 24'sh200000; // Limite de variacion +/- 32.0
  localparam signed [COEFF_W-1:0] MIN_DELTA = -MAX_DELTA;

  logic signed [31:0] next_delta_kp, next_delta_ki, next_delta_kd;

  always_comb begin
    next_delta_kp = 32'(r_delta_kp) + ((32'(i_delta_kp) * 32'sd655) >>> 8);
    next_delta_ki = 32'(r_delta_ki) + ((32'(i_delta_ki) * 32'sd655) >>> 8);
    next_delta_kd = 32'(r_delta_kd) + ((32'(i_delta_kd) * 32'sd655) >>> 8);
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      r_delta_kp <= '0;
      r_delta_ki <= '0;
      r_delta_kd <= '0;
    end else if (i_start) begin
      if (next_delta_kp > 32'(MAX_DELTA)) r_delta_kp <= MAX_DELTA;
      else if (next_delta_kp < 32'(MIN_DELTA)) r_delta_kp <= MIN_DELTA;
      else r_delta_kp <= next_delta_kp[COEFF_W-1:0];

      if (next_delta_ki > 32'(MAX_DELTA)) r_delta_ki <= MAX_DELTA;
      else if (next_delta_ki < 32'(MIN_DELTA)) r_delta_ki <= MIN_DELTA;
      else r_delta_ki <= next_delta_ki[COEFF_W-1:0];

      if (next_delta_kd > 32'(MAX_DELTA)) r_delta_kd <= MAX_DELTA;
      else if (next_delta_kd < 32'(MIN_DELTA)) r_delta_kd <= MIN_DELTA;
      else r_delta_kd <= next_delta_kd[COEFF_W-1:0];
    end
  end

  always_comb begin
    kp_eff = i_kp_base + r_delta_kp;
    ki_eff = i_ki_base + r_delta_ki;
    kd_eff = i_kd_base + r_delta_kd;
    
    // Saturation para ganancias efectivas (evitar overflow/negativos)
    if (kp_eff < 0) kp_eff = '0;
    else if (kp_eff > 24'sh3FFFFF) kp_eff = 24'sh3FFFFF; // Max 63.99
    
    if (ki_eff < 0) ki_eff = '0;
    else if (ki_eff > 24'sh3FFFFF) ki_eff = 24'sh3FFFFF;
    
    if (kd_eff < 0) kd_eff = '0;
    else if (kd_eff > 24'sh3FFFFF) kd_eff = 24'sh3FFFFF;

    o_kp_eff = kp_eff[23:8]; // Convert Q8.16 to Q8.8 roughly for debug

    o_ki_eff = ki_eff[23:8];
    o_kd_eff = kd_eff[23:8];
  end

  // ═══════════════════════════════════════════════════════════════════════
  //  Anti-Windup (Integración Condicional)
  // ═══════════════════════════════════════════════════════════════════════
  //  Si la salida de control anterior quedó saturada en el límite del
  //  actuador (≥100% PWM o ≤0%), se congela la entrada del integrador
  //  fraccional cuando el error empuja en la misma dirección de saturación.
  //  Sin esto, el integrador acumula (windup) y el lazo responde con
  //  overshoot excesivo al desaturarse (observado en simulación).
  logic r_sat_hi, r_sat_lo;
  logic signed [DATA_W-1:0] w_error_int;   // Error gateado para el integrador

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      r_sat_hi <= 1'b0;
      r_sat_lo <= 1'b0;
    end else if (i_start) begin
      // o_control aún conserva la salida de la muestra anterior en este punto
      r_sat_hi <= (o_control >= 16'sd25600);  // Saturación en 100% PWM
      r_sat_lo <= (o_control <= 16'sd0);      // Saturación en 0% PWM
    end
  end

  assign w_error_int = ((r_sat_hi && i_error > 0) || (r_sat_lo && i_error < 0))
                     ? 16'sd0 : i_error;

  // ═══════════════════════════════════════════════════════════════════════
  //  Filtros IIR Biquad en Cascada
  // ═══════════════════════════════════════════════════════════════════════
  logic signed [DATA_W-1:0] int_out, dif_out;
  logic int_done, dif_done;

  biquad_cascade #(
    .NUM_SECTIONS(4)
  ) u_int_cascade (
    .clk(clk),
    .rst_n(rst_n),
    .i_start(i_start),
    .i_x(w_error_int),          // Integrador con anti-windup (entrada gateada)
    .i_coeff_b(COEFF_B_INT),
    .i_coeff_a(COEFF_A_INT),
    .o_y(int_out),
    .o_done(int_done)
  );

  biquad_cascade #(
    .NUM_SECTIONS(4)
  ) u_dif_cascade (
    .clk(clk),
    .rst_n(rst_n),
    .i_start(i_start),
    .i_x(i_error),
    .i_coeff_b(COEFF_B_DIF),
    .i_coeff_a(COEFF_A_DIF),
    .o_y(dif_out),
    .o_done(dif_done)
  );

  // Sincronización
  logic wait_for_biquads;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) wait_for_biquads <= 1'b0;
    else if (i_start) wait_for_biquads <= 1'b1;
    else if (int_done && dif_done) wait_for_biquads <= 1'b0;
  end

  // ═══════════════════════════════════════════════════════════════════════
  //  Sumador PID (Serializado para ahorro masivo de LEs/DSPs)
  // ═══════════════════════════════════════════════════════════════════════
  typedef enum logic [2:0] {
    S_IDLE,
    S_MULT_P,
    S_MULT_I,
    S_MULT_D,
    S_SUM
  } state_sum_t;

  state_sum_t r_state_sum;
  
  logic signed [23:0] r_mult_a; // COEFF_W
  logic signed [15:0] r_mult_b; // DATA_W
  logic signed [39:0] w_mult_res; 

  // Multiplicador único inferido (24x16)
  assign w_mult_res = r_mult_a * r_mult_b;

  logic signed [DATA_W-1:0] u_p, u_i, u_d;

  function automatic logic signed [DATA_W-1:0] saturate_q8_8(input logic signed [39:0] val);
    if (val > 40'sd32767) return 16'sd32767;
    else if (val < -40'sd32768) return -16'sd32767 - 16'sd1;
    else return val[DATA_W-1:0];
  endfunction

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      r_state_sum <= S_IDLE;
      o_control <= '0;
      o_done <= 1'b0;
      r_mult_a <= '0; r_mult_b <= '0;
      u_p <= '0; u_i <= '0; u_d <= '0;
    end else begin
      o_done <= 1'b0;
      case (r_state_sum)
        S_IDLE: begin
          if (wait_for_biquads && int_done && dif_done) begin
            // Preparar Kp_eff * error
            r_mult_a <= kp_eff;
            r_mult_b <= i_error;
            r_state_sum <= S_MULT_P;
          end
        end
        S_MULT_P: begin
          u_p <= saturate_q8_8((w_mult_res + 40'sd32768) >>> 16);
          // Preparar Ki_eff * int_out
          r_mult_a <= ki_eff;
          r_mult_b <= int_out;
          r_state_sum <= S_MULT_I;
        end
        S_MULT_I: begin
          u_i <= saturate_q8_8((w_mult_res + 40'sd32768) >>> 16);
          // Preparar Kd_eff * dif_out
          r_mult_a <= kd_eff;
          r_mult_b <= dif_out;
          r_state_sum <= S_MULT_D;
        end
        S_MULT_D: begin
          u_d <= saturate_q8_8((w_mult_res + 40'sd32768) >>> 16);
          r_state_sum <= S_SUM;
        end
        S_SUM: begin
          automatic logic signed [15:0] total = saturate_q8_8(40'(u_p) + 40'(u_i) + 40'(u_d));
          // Clamp al rango útil del actuador [0, 25600] (0..100% PWM).
          // El control negativo o >100% no tiene efecto físico y solo
          // contribuye al windup del integrador.
          if (total < 16'sd0)         o_control <= 16'sd0;
          else if (total > 16'sd25600) o_control <= 16'sd25600;
          else                         o_control <= total;
          o_done <= 1'b1;
          r_state_sum <= S_IDLE;
        end
        default: r_state_sum <= S_IDLE;
      endcase
    end
  end

endmodule

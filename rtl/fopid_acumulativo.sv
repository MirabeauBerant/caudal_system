//=============================================================================
// fopid_acumulativo.sv — FOPID con Integrador Puro y Grünwald-Letnikov
// Basado en el algoritmo en C++ (caudal_fopid_control.ino)
//=============================================================================

module fopid_acumulativo #(
  parameter int DATA_W  = 16, // Q8.8 para I/O
  parameter int N_GL    = 20
)(
  input  logic                  clk,
  input  logic                  rst_n,
  input  logic                  i_start,        // Pulso cada 50ms (TS_MS)
  
  input  logic signed [DATA_W-1:0] i_error,     // Error e[k] Q8.8
  input  logic signed [DATA_W-1:0] i_setpoint,  // Setpoint Q8.8 (Para lógica de Kick-Start)
  input  logic signed [DATA_W-1:0] i_flow_filt, // Caudal filtrado Q8.8
  
  output logic [7:0]            o_pwm_out,      // PWM (0-255)
  output logic                  o_done          // Calculo terminado
);

  // ------------------------------------------------------------------
  // Constantes FOPID (Convertidas a Fixed Point Q8.16 ó Q16.16)
  // ------------------------------------------------------------------
  // Kp = 15.7482 -> Q8.16 = 1032074
  // Ki = 8.0032  -> Q8.16 = 524498
  // Kd = 0.2999  -> Q8.16 = 19654
  // SCALE_I = 1.8266 -> Q8.16 = 119709
  // SCALE_D = 4.4919 -> Q8.16 = 294380
  
  localparam signed [31:0] KP_Q16 = 32'd1032074;
  localparam signed [31:0] KI_Q16 = 32'd524498;
  localparam signed [31:0] KD_Q16 = 32'd19654;
  localparam signed [31:0] SC_I_Q16 = 32'd119709;
  localparam signed [31:0] SC_D_Q16 = 32'd294380;
  localparam signed [31:0] TS_Q16   = 32'd3276; // 0.05 * 65536
  
  // W_I y W_D en Q2.14 o Q0.16 (multiplicados por 65536)
  const logic signed [31:0] W_I [0:20] = '{
    32'd65536, -32'd13180, -32'd5264, -32'd3156, -32'd2208,
    -32'd1678, -32'd1342, -32'd1112, -32'd945, -32'd818,
    -32'd641, -32'd577, -32'd524, -32'd479, -32'd440,
    -32'd407, -32'd378, -32'd353, -32'd331, -32'd311,
    -32'd292
  };
  
  const logic signed [31:0] W_D [0:20] = '{
    32'd65536, -32'd32865, -32'd8191, -32'd4091, -32'd2555,
    -32'd1788, -32'd1340, -32'd1053, -32'd855, -32'd712,
    -32'd605, -32'd523, -32'd457, -32'd404, -32'd361,
    -32'd325, -32'd294, -32'd268, -32'd246, -32'd226,
    -32'd209
  };

  // ------------------------------------------------------------------
  // Buffers y Estados
  // ------------------------------------------------------------------
  logic signed [31:0] e_buf [0:20]; // Q8.16
  logic signed [31:0] I_state;      // Q8.16
  
  logic signed [47:0] v_i_acc, u_d_acc; // Acumuladores 
  logic signed [31:0] v_i_k, u_d_k;
  logic signed [31:0] u_k, u_sat, u_final;
  logic signed [31:0] kp_e, ki_i, kd_d;
  logic signed [31:0] I_new, u_tmp, u_fin;
  logic [31:0] pwm_calc;

  typedef enum logic [3:0] {
    S_IDLE, S_SHIFT, S_MAC, S_SCALE, S_PID, S_CLAMP, S_KICKSTART
  } fsm_t;
  
  fsm_t state;
  logic [4:0] mac_idx;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state <= S_IDLE;
      o_done <= 1'b0;
      o_pwm_out <= 8'd0;
      I_state <= '0;
      for (int i=0; i<=20; i++) e_buf[i] <= '0;
    end else begin
      o_done <= 1'b0;
      case (state)
        S_IDLE: begin
          if (i_start) begin
            if (i_setpoint < 16'd26) begin // < 0.1 en Q8.8
               // Parada
               o_pwm_out <= 8'd0;
               I_state <= '0;
               o_done <= 1'b1;
            end else begin
               state <= S_SHIFT;
            end
          end
        end
        
        S_SHIFT: begin
          for (int i=20; i>0; i--) e_buf[i] <= e_buf[i-1];
          // Convertimos Q8.8 a Q8.16
          e_buf[0] <= { {8{i_error[15]}}, i_error, 8'd0 }; 
          v_i_acc <= '0;
          u_d_acc <= '0;
          mac_idx <= '0;
          state <= S_MAC;
        end
        
        S_MAC: begin
          // MAC Serializado para W_I y W_D
          v_i_acc <= v_i_acc + ((e_buf[mac_idx] * W_I[mac_idx]) >>> 16);
          u_d_acc <= u_d_acc + ((e_buf[mac_idx] * W_D[mac_idx]) >>> 16);
          if (mac_idx == 5'd20) state <= S_SCALE;
          else mac_idx <= mac_idx + 1'b1;
        end
        
        S_SCALE: begin
          v_i_k <= (v_i_acc[31:0] * SC_I_Q16) >>> 16;
          u_d_k <= (u_d_acc[31:0] * SC_D_Q16) >>> 16;
          state <= S_PID;
        end
        
        S_PID: begin
          // u_k = KP*e + KI*(I_state + Ts*v_i_k) + KD*u_d_k
          I_new = I_state + ((TS_Q16 * v_i_k) >>> 16);
          
          kp_e <= (KP_Q16 * e_buf[0]) >>> 16;
          ki_i <= (KI_Q16 * I_new) >>> 16;
          kd_d <= (KD_Q16 * u_d_k) >>> 16;
          
          I_state <= I_new; // Por defecto asumimos no satura
          state <= S_CLAMP;
        end
        
        S_CLAMP: begin
          u_tmp = kp_e + ki_i + kd_d;
          
          if (u_tmp > 32'd6553600) begin // 100.0 en Q16.16
            u_sat = 32'd6553600;
            // Back calculation: I_state = (u_sat - kp_e - kd_d) / Ki
            I_state <= ((u_sat - kp_e - kd_d) << 16) / KI_Q16;
          end else if (u_tmp < 0) begin
            u_sat = '0;
            I_state <= ((0 - kp_e - kd_d) << 16) / KI_Q16;
          end else begin
            u_sat = u_tmp;
          end
          state <= S_KICKSTART;
        end
        
        S_KICKSTART: begin
          u_fin = u_sat;
          
          // Lógica Asimétrica: Kick-Start vs Sostenimiento
          if (i_setpoint >= 16'd26 && u_sat > 32'd32768) begin // SP>=0.1 y u>0.5
            if (i_flow_filt < 16'd26) begin // caudal < 0.1
               if (u_sat < 32'd1572864) u_fin = 32'd1572864; // 24.0%
            end else begin
               if (u_sat < 32'd1179648) u_fin = 32'd1179648; // 18.0%
            end
          end
          
          // Escalar [0, 100.0] a [0, 255] PWM
          pwm_calc = (u_fin * 32'd255) / 32'd6553600;
          o_pwm_out <= pwm_calc[7:0];
          
          o_done <= 1'b1;
          state <= S_IDLE;
        end
      endcase
    end
  end
endmodule

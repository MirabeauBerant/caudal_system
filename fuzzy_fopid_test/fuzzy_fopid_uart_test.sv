//=============================================================================
// fuzzy_fopid_uart_test.sv — Test HIL para validación separada de Fuzzy-FOPID
//=============================================================================
import fuzzy_pkg::*;
import fopid_pkg::*;
import fopid_coeffs_pkg::*;

module fuzzy_fopid_uart_test (
  input  logic       i_clk_50mhz,
  input  logic       i_rst_n,
  input  logic       i_sensor,     // No se usa aquí pero lo dejamos para mantener pines
  input  logic [3:0] i_sw,
  output logic [7:0] o_seg,
  output logic [3:0] o_dig,
  output logic       o_uart_tx,
  input  logic       i_uart_rx,
  output logic       o_valve_pwm,
  inout  wire        io_adc_scl,
  inout  wire        io_adc_sda
);

  // Apagar display y otros pines
  assign o_seg = 8'hFF;
  assign o_dig = 4'hF;
  assign io_adc_scl = 1'bZ;
  assign io_adc_sda = 1'bZ;

  // --------------------------------------------------------------------------
  // UART RX: Recibir Error y Derivada del ESP32
  // Trama ESP32 -> FPGA: [0xBB] [Error_H] [Error_L] [Deriv_H] [Deriv_L] [0x55]
  // --------------------------------------------------------------------------
  logic [7:0] rx_data;
  logic       rx_valid;

  uart_rx #(
    .CLK_FREQ(50_000_000),
    .BAUD_RATE(115200)
  ) u_uart_rx (
    .i_clk    (i_clk_50mhz),
    .i_rst_n  (i_rst_n),
    .i_rx     (i_uart_rx),
    .o_data   (rx_data),
    .o_valid  (rx_valid)
  );

  logic signed [15:0] r_error = 0;
  logic signed [15:0] r_deriv = 0;
  logic               r_start_fuzzy = 0;

  logic [7:0] rx_buf [6];
  logic [2:0] rx_idx = 0;

  always_ff @(posedge i_clk_50mhz or negedge i_rst_n) begin
    if (!i_rst_n) begin
      rx_idx <= 0;
      r_start_fuzzy <= 0;
    end else begin
      r_start_fuzzy <= 0;
      if (rx_valid) begin
        if (rx_idx == 0) begin
          if (rx_data == 8'hBB) begin
            rx_buf[0] <= rx_data;
            rx_idx <= 1;
          end
        end else begin
          rx_buf[rx_idx] <= rx_data;
          if (rx_idx == 5) begin
            if (rx_data == 8'h55) begin
              r_error <= {rx_buf[1], rx_buf[2]};
              r_deriv <= {rx_buf[3], rx_buf[4]};
              r_start_fuzzy <= 1'b1;
            end
            rx_idx <= 0;
          end else begin
            rx_idx <= 3'(rx_idx + 1);
          end
        end
      end
    end
  end

  // --------------------------------------------------------------------------
  // FUZZY SUPERVISOR
  // --------------------------------------------------------------------------
  logic signed [15:0] w_delta_kp;
  logic signed [15:0] w_delta_ki;
  logic signed [15:0] w_delta_kd;
  logic               w_fuzzy_done;

  fuzzy_supervisor u_fuzzy (
    .i_clk      (i_clk_50mhz),
    .i_rst_n    (i_rst_n),
    .i_error    (r_error),
    .i_deriv    (r_deriv),
    .i_valid    (r_start_fuzzy),
    .o_delta_kp (w_delta_kp),
    .o_delta_ki (w_delta_ki),
    .o_delta_kd (w_delta_kd),
    .o_valid    (w_fuzzy_done)
  );

  // --------------------------------------------------------------------------
  // FOPID CORE (Usamos parámetros recién hallados: Kp=52.4, Ki=17.7, Kd=0)
  // En Q8.16: Kp = 3433431, Ki = 1159987
  // --------------------------------------------------------------------------
  logic signed [15:0] w_fopid_control;
  logic signed [15:0] w_kp_eff, w_ki_eff, w_kd_eff;
  logic               w_fopid_done;

  fopid_core #(
    .DATA_W(16),
    .COEFF_W(24)
  ) u_fopid (
    .clk          (i_clk_50mhz),
    .rst_n        (i_rst_n),
    .i_start      (w_fuzzy_done),
    .i_error      (r_error),
    // En fopid_core.sv el parametro i_kp_base es de 24 bits (Q8.16). 
    // 52.4 * 65536 = 3434086 -> Truncado a 24 bits -> 24'h346666
    // Sin embargo COEFF_W=24, el maximo es 127.999.
    .i_kp_base    (24'd3434086), // ~52.4
    .i_ki_base    (24'd1159987), // ~17.7
    .i_kd_base    (24'd0),       // 0
    .i_delta_kp   (w_delta_kp),
    .i_delta_ki   (w_delta_ki),
    .i_delta_kd   (w_delta_kd),
    .o_control    (w_fopid_control),
    .o_kp_eff     (w_kp_eff),
    .o_ki_eff     (w_ki_eff),
    .o_kd_eff     (w_kd_eff),
    .o_done       (w_fopid_done)
  );

  // --------------------------------------------------------------------------
  // PWM Generator
  // --------------------------------------------------------------------------
  logic [15:0] w_pwm_input;
  always_comb begin
    if (w_fopid_control[15]) begin // Negativo
      w_pwm_input = 16'd0;
    end else if (w_fopid_control >= 16'sd25600) begin // > 100 en Q8.8
      w_pwm_input = 16'd50000;
    end else begin
      // Mapear 0..100 (Q8.8) a 0..50000
      // 50000 / 100 = 500. Pero en Q8.8, 100 es 25600.
      // 50000 / 25600 = 1.953. 
      // Multiplicamos por 50000 y shifteamos 8 bits (dividimos 256):
      // w_pwm_input = (control_entero) * 500
      w_pwm_input = 16'((32'(w_fopid_control) * 32'd500) >> 8);
    end
  end

  pwm_generator #(
    .CLK_FREQ(50_000_000),
    .PWM_FREQ(1000),
    .MIN_DUTY(0),
    .MAX_DUTY(50000)
  ) u_pwm (
    .clk       (i_clk_50mhz),
    .rst_n     (i_rst_n),
    .i_control (w_pwm_input),
    .o_pwm     (o_valve_pwm)
  );

  // --------------------------------------------------------------------------
  // UART TX: Enviar Respuesta
  // Trama FPGA -> ESP32: [0xAA] [PWM_H] [PWM_L] [dKp_H] [dKp_L] [0x55]
  // --------------------------------------------------------------------------
  logic [7:0] tx_data;
  logic       tx_start;
  logic       tx_busy;
  
  uart_tx #(
    .CLK_FREQ(50_000_000),
    .BAUD_RATE(115200)
  ) u_uart_tx (
    .i_clk   (i_clk_50mhz),
    .i_rst_n (i_rst_n),
    .i_data  (tx_data),
    .i_start (tx_start),
    .o_tx    (o_uart_tx),
    .o_busy  (tx_busy)
  );

  logic [7:0] r_tx_pkt [6];
  logic [2:0] r_tx_idx = 0;
  logic       r_tx_sending = 0;

  always_ff @(posedge i_clk_50mhz or negedge i_rst_n) begin
    if (!i_rst_n) begin
      tx_start <= 0;
      r_tx_sending <= 0;
    end else begin
      tx_start <= 0;
      if (w_fopid_done && !r_tx_sending) begin
        r_tx_pkt[0] <= 8'hAA;
        r_tx_pkt[1] <= w_pwm_input[15:8];
        r_tx_pkt[2] <= w_pwm_input[7:0];
        r_tx_pkt[3] <= w_delta_kp[15:8];
        r_tx_pkt[4] <= w_delta_kp[7:0];
        r_tx_pkt[5] <= 8'h55;
        r_tx_idx <= 0;
        r_tx_sending <= 1;
      end else if (r_tx_sending) begin
        if (!tx_busy && !tx_start) begin
          tx_data <= r_tx_pkt[r_tx_idx];
          tx_start <= 1;
        end
        if (tx_start) begin // Un ciclo despues de lanzar
          if (r_tx_idx == 5) begin
            r_tx_sending <= 0;
          end else begin
            r_tx_idx <= 3'(r_tx_idx + 1);
          end
        end
      end
    end
  end

endmodule

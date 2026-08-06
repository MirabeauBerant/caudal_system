`timescale 1ns / 1ps

// ==============================================================================
// flow_uart_test.sv
// Top-level minimalista: 
// ESP32 -> UART RX -> Setpoint Directo a PWM (sin FOPID) -> Válvula
// Sensor -> UART TX -> ESP32
// ==============================================================================

module flow_uart_test #(
  parameter int CLK_FREQ = 50_000_000
)(
  input  logic        i_clk_50mhz,
  input  logic        i_rst_n,
  
  input  logic        i_sensor,
  output logic        o_valve_pwm,
  
  input  logic        i_uart_rx,
  output logic        o_uart_tx
);

  // ---------------------------------------------------------
  // 1. Recepción UART (Desde ESP32)
  // Paquete: [0xBB] [SP_H] [SP_L] [0x55]
  // ---------------------------------------------------------
  logic [7:0] w_rx_data;
  logic       w_rx_valid;
  logic [15:0] r_setpoint_q88;

  uart_rx #(.CLK_FREQ(CLK_FREQ), .BAUD_RATE(115200)) u_rx (
    .i_clk(i_clk_50mhz), .i_rst_n(i_rst_n), .i_rx(i_uart_rx),
    .o_data(w_rx_data), .o_valid(w_rx_valid)
  );

  typedef enum logic [2:0] { IDLE, SP_H, SP_L, END_PKT } rx_st_t;
  rx_st_t r_rx_st;
  logic [7:0] r_sp_h;

  always_ff @(posedge i_clk_50mhz or negedge i_rst_n) begin
    if (!i_rst_n) begin
      r_rx_st <= IDLE;
      r_setpoint_q88 <= '0;
      r_sp_h <= '0;
    end else if (w_rx_valid) begin
      case (r_rx_st)
        IDLE:    if (w_rx_data == 8'hBB) r_rx_st <= SP_H;
        SP_H:    begin r_sp_h <= w_rx_data; r_rx_st <= SP_L; end
        SP_L:    begin r_setpoint_q88 <= {r_sp_h, w_rx_data}; r_rx_st <= END_PKT; end
        END_PKT: begin r_rx_st <= IDLE; end
      endcase
    end
  end

  // ---------------------------------------------------------
  // 2. Control Lazo Abierto PWM (Directo desde UART)
  // Mapeamos el setpoint Q8.8 directamente a 16-bits para PWM
  // Ej: 7.8 L/min -> Q8.8 = ~2000. 2000 * 32 = 64000 (~97% PWM)
  // ---------------------------------------------------------
  logic [15:0] w_pwm_ctrl;
  assign w_pwm_ctrl = (r_setpoint_q88 > 16'd0) ? (r_setpoint_q88 * 16'd32) : 16'd0;

  pwm_generator #(
    .CLK_FREQ(CLK_FREQ), .PWM_FREQ(1000), 
    .MIN_DUTY(0), .MAX_DUTY(50_000)
  ) u_pwm (
    .clk(i_clk_50mhz), .rst_n(i_rst_n), 
    .i_control(w_pwm_ctrl), .o_pwm(o_valve_pwm)
  );

  // ---------------------------------------------------------
  // 3. Sensor y Transmisión UART (Hacia ESP32)
  // Paquete: [0xAA] [PWM_H] [PWM_L] [FREQ_H] [FREQ_L] [0x55]
  // ---------------------------------------------------------
  logic w_window_1hz, w_pulse, w_freq_valid;
  logic [15:0] w_freq;

  clk_divider #(.CLK_FREQ(CLK_FREQ), .TARGET_HZ(1)) u_div1hz (
    .i_clk(i_clk_50mhz), .i_rst_n(i_rst_n), .o_tick(w_window_1hz)
  );
  pulse_detector #(.DEBOUNCE_TICKS(5000)) u_pulse (
    .i_clk(i_clk_50mhz), .i_rst_n(i_rst_n), .i_sensor_raw(i_sensor), .o_pulse(w_pulse)
  );
  freq_counter #(.COUNT_WIDTH(16)) u_freq (
    .i_clk(i_clk_50mhz), .i_rst_n(i_rst_n), .i_pulse(w_pulse), 
    .i_window_tick(w_window_1hz), .o_freq(w_freq), .o_valid(w_freq_valid)
  );

  logic w_tx_start, w_tx_busy;
  logic [7:0] w_tx_data;
  
  uart_tx #(.CLK_FREQ(CLK_FREQ), .BAUD_RATE(115200)) u_tx (
    .i_clk(i_clk_50mhz), .i_rst_n(i_rst_n), .i_data(w_tx_data),
    .i_start(w_tx_start), .o_tx(o_uart_tx), .o_busy(w_tx_busy)
  );

  typedef enum logic [1:0] { T_IDLE, T_SEND, T_WAIT, T_CHECK } tx_st_t;
  tx_st_t r_tx_st;
  logic [2:0] r_idx;
  logic [7:0] r_pkt[6];

  always_ff @(posedge i_clk_50mhz or negedge i_rst_n) begin
    if (!i_rst_n) begin
      r_tx_st <= T_IDLE;
      w_tx_start <= 1'b0;
    end else begin
      w_tx_start <= 1'b0;
      case (r_tx_st)
        T_IDLE: begin
          if (w_freq_valid && !w_tx_busy) begin
            r_pkt[0] <= 8'hAA;
            r_pkt[1] <= w_pwm_ctrl[15:8]; r_pkt[2] <= w_pwm_ctrl[7:0]; // Ojo: enviamos el PWM 16-bits interpolado
            r_pkt[3] <= w_freq[15:8];     r_pkt[4] <= w_freq[7:0];
            r_pkt[5] <= 8'h55;
            r_idx <= '0;
            r_tx_st <= T_SEND;
          end
        end
        T_SEND: begin
          w_tx_data <= r_pkt[r_idx];
          w_tx_start <= 1'b1;
          r_tx_st <= T_WAIT;
        end
        T_WAIT: if (w_tx_busy) r_tx_st <= T_CHECK;
        T_CHECK: if (!w_tx_busy) begin
          if (r_idx == 3'd5) r_tx_st <= T_IDLE;
          else begin r_idx++; r_tx_st <= T_SEND; end
        end
      endcase
    end
  end
endmodule

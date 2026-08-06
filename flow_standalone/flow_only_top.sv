`timescale 1ns / 1ps

// ==============================================================================
// Módulo: flow_only_top
// Descripción: Top level reducido EXCLUSIVO para probar la cadena de caudal y PWM en lazo abierto.
//              Sensor YF-S201 -> Filtro Anti-rebote -> Contador Frecuencia -> 7-Segmentos
//              Switches -> Generador PWM -> Electroválvula/Motor
// ==============================================================================

module flow_only_top #(
  parameter int CLK_FREQ = 50_000_000
)(
  input  logic        i_clk_50mhz,
  input  logic        i_rst_n,

  // Control PWM Manual (Lazo Abierto)
  input  logic [3:0]  i_sw,

  // Sensor de Caudal (YF-S201)
  input  logic        i_sensor,

  // PWM Actuador (Válvula o Motor)
  output logic        o_valve_pwm,

  // Display 7-Segmentos (Muestra frecuencia en Hz)
  output logic [7:0]  o_seg,
  output logic [3:0]  o_dig,

  // UART TX/RX para Monitor y Control en Vivo (PC/HIL)
  input  logic        i_uart_rx,
  output logic        o_uart_tx
);

  // ----------------------------------------------------------------------------
  // Señales Internas
  // ----------------------------------------------------------------------------
  logic        w_pulse;
  logic        w_window_1hz;
  logic [15:0] w_freq;
  logic signed [15:0] w_deriv;
  logic        w_freq_valid;
  logic [15:0] w_pwm_ctrl;

  logic [15:0] w_setpoint;
  logic [15:0] w_flow_q88;
  logic signed [15:0] w_error_q88;
  logic [7:0]  w_fopid_pwm_8bit;
  logic        w_tick_20hz;

  // ----------------------------------------------------------------------------
  // Control de Lazo Cerrado (FOPID)
  // ----------------------------------------------------------------------------
  // Setpoint: Ahora controlado por UART
  logic [15:0] r_setpoint;
  assign w_setpoint = r_setpoint;

  // Caudal Q8.8: (Frecuencia / 7.5) * 256 ≈ Frecuencia * 34
  assign w_flow_q88 = w_freq * 16'd34;
  
  // Error
  assign w_error_q88 = $signed(w_setpoint) - $signed(w_flow_q88);

  // Tick 20 Hz (50 ms) para ejecutar el FOPID
  clk_divider #(
    .CLK_FREQ  (CLK_FREQ),
    .TARGET_HZ (20)
  ) u_clk_div_20hz (
    .i_clk   (i_clk_50mhz),
    .i_rst_n (i_rst_n),
    .o_tick  (w_tick_20hz)
  );

  // ----------------------------------------------------------------------------
  // Instancias
  // ----------------------------------------------------------------------------

  // Divisor de reloj para ventana de medición (1 segundo = 1 Hz)
  clk_divider #(
    .CLK_FREQ  (CLK_FREQ),
    .TARGET_HZ (1)
  ) u_clk_div_1hz (
    .i_clk   (i_clk_50mhz),
    .i_rst_n (i_rst_n),
    .o_tick  (w_window_1hz)
  );

  // Detector de flancos con filtro anti-rebote digital para el sensor Hall
  pulse_detector #(
    .DEBOUNCE_TICKS (5000)
  ) u_pulse_det (
    .i_clk        (i_clk_50mhz),
    .i_rst_n      (i_rst_n),
    .i_sensor_raw (i_sensor),
    .o_pulse      (w_pulse)
  );

  // Contador de frecuencia del caudalímetro
  freq_counter #(
    .COUNT_WIDTH (16)
  ) u_freq_count (
    .i_clk         (i_clk_50mhz),
    .i_rst_n       (i_rst_n),
    .i_pulse       (w_pulse),
    .i_window_tick (w_window_1hz),
    .o_freq        (w_freq),
    .o_deriv       (w_deriv),
    .o_valid       (w_freq_valid)
  );

  // Controlador FOPID Acumulativo
  fopid_acumulativo #(
    .DATA_W(16),
    .N_GL(20)
  ) u_fopid (
    .clk         (i_clk_50mhz),
    .rst_n       (i_rst_n),
    .i_start     (w_tick_20hz),
    .i_error     (w_error_q88),
    .i_setpoint  (w_setpoint),
    .i_flow_filt (w_flow_q88),
    .o_pwm_out   (w_fopid_pwm_8bit),
    .o_done      ()
  );

  // Expansión del PWM de 8 bits (0-255) a 16 bits (0-65535)
  assign w_pwm_ctrl = {w_fopid_pwm_8bit, w_fopid_pwm_8bit};

  // Generador PWM para la válvula o motor (Ejemplo servo SG90: 50 Hz, 1ms-2ms)
  pwm_generator #(
    .CLK_FREQ (CLK_FREQ),
    .PWM_FREQ (50),
    .MIN_DUTY (50_000),
    .MAX_DUTY (100_000)
  ) u_pwm_gen (
    .clk       (i_clk_50mhz),
    .rst_n     (i_rst_n),
    .i_control (w_pwm_ctrl),
    .o_pwm     (o_valve_pwm)
  );

  // Visualización de la frecuencia medida en los 4 displays de 7 segmentos
  seven_seg_driver #(
    .CLK_FREQ   (CLK_FREQ),
    .REFRESH_HZ (1000),
    .NUM_DIGITS (4)
  ) u_7seg (
    .i_clk      (i_clk_50mhz),
    .i_rst_n    (i_rst_n),
    .i_value    (w_freq),
    .o_segments (o_seg),
    .o_digit_en (o_dig)
  );

  // ----------------------------------------------------------------------------
  // UART TX: Envío de telemetría a la PC (Live HIL)
  // ----------------------------------------------------------------------------
  logic        w_uart_start;
  logic [7:0]  w_uart_data;
  logic        w_uart_busy;

  uart_tx #(
    .CLK_FREQ  (CLK_FREQ),
    .BAUD_RATE (115200)
  ) u_uart (
    .i_clk   (i_clk_50mhz),
    .i_rst_n (i_rst_n),
    .i_data  (w_uart_data),
    .i_start (w_uart_start),
    .o_tx    (o_uart_tx),
    .o_busy  (w_uart_busy)
  );

  // FSM para enviar: [0xAA] [PWM_H] [PWM_L] [FREQ_H] [FREQ_L] [0x55]
  typedef enum logic [1:0] {
    U_IDLE, U_SEND, U_WAIT, U_WAIT_DONE
  } uart_st_t;

  uart_st_t r_uart_st;
  logic [2:0] r_byte_idx;
  logic [7:0] r_pkt [6];

  always_ff @(posedge i_clk_50mhz or negedge i_rst_n) begin
    if (!i_rst_n) begin
      r_uart_st    <= U_IDLE;
      r_byte_idx   <= '0;
      w_uart_start <= 1'b0;
      w_uart_data  <= '0;
    end else begin
      w_uart_start <= 1'b0;
      case (r_uart_st)
        U_IDLE: begin
          // Disparamos el envío de UART cada vez que hay una ventana válida (cada segundo)
          if (w_freq_valid && !w_uart_busy) begin
            r_pkt[0] <= 8'hAA;
            r_pkt[1] <= w_pwm_ctrl[15:8];
            r_pkt[2] <= w_pwm_ctrl[7:0];
            r_pkt[3] <= w_freq[15:8];
            r_pkt[4] <= w_freq[7:0];
            r_pkt[5] <= 8'h55;
            r_byte_idx <= '0;
            r_uart_st  <= U_SEND;
          end
        end
        U_SEND: begin
          w_uart_data  <= r_pkt[r_byte_idx];
          w_uart_start <= 1'b1;
          r_uart_st    <= U_WAIT;
        end
        U_WAIT: begin
          if (w_uart_busy) r_uart_st <= U_WAIT_DONE;
        end
        U_WAIT_DONE: begin
          if (!w_uart_busy) begin
            if (r_byte_idx == 3'd5) r_uart_st <= U_IDLE;
            else begin
              r_byte_idx <= r_byte_idx + 1'b1;
              r_uart_st  <= U_SEND;
            end
          end
        end
      endcase
    end
  end

  // ----------------------------------------------------------------------------
  // UART RX: Recepción de Setpoint desde ESP32
  // Paquete: [0xBB] [SP_H] [SP_L] [0x55]
  // ----------------------------------------------------------------------------
  logic [7:0] w_rx_data;
  logic       w_rx_valid;

  uart_rx #(
    .CLK_FREQ  (CLK_FREQ),
    .BAUD_RATE (115200)
  ) u_uart_rx (
    .i_clk   (i_clk_50mhz),
    .i_rst_n (i_rst_n),
    .i_rx    (i_uart_rx),
    .o_data  (w_rx_data),
    .o_valid (w_rx_valid)
  );

  typedef enum logic [2:0] {
    RX_IDLE, RX_SP_H, RX_SP_L, RX_END
  } rx_st_t;

  rx_st_t r_rx_st;
  logic [7:0] r_sp_h, r_sp_l;

  always_ff @(posedge i_clk_50mhz or negedge i_rst_n) begin
    if (!i_rst_n) begin
      r_rx_st <= RX_IDLE;
      r_setpoint <= '0;
      r_sp_h <= '0;
      r_sp_l <= '0;
    end else begin
      if (w_rx_valid) begin
        case (r_rx_st)
          RX_IDLE: begin
            if (w_rx_data == 8'hBB) r_rx_st <= RX_SP_H;
          end
          RX_SP_H: begin
            r_sp_h <= w_rx_data;
            r_rx_st <= RX_SP_L;
          end
          RX_SP_L: begin
            r_sp_l <= w_rx_data;
            r_rx_st <= RX_END;
          end
          RX_END: begin
            if (w_rx_data == 8'h55) begin
              r_setpoint <= {r_sp_h, r_sp_l};
            end
            r_rx_st <= RX_IDLE;
          end
          default: r_rx_st <= RX_IDLE;
        endcase
      end
    end
  end

endmodule

//=============================================================================
// pwm_generator.sv — Generador PWM Parametrizable para Electroválvula
//
// Proyecto : Caudalímetro Híbrido Difuso-FOPID Embebido en FPGA
// Target   : Intel MAX 10 (10M08SCE144C8G) · 50 MHz
//
// Descripción:
//   Genera una señal PWM para controlar una electroválvula o servomotor (SG90).
//   La entrada de control i_control (0..65535) se mapea de manera lineal al rango
//   de ciclos de trabajo [MIN_DUTY, MAX_DUTY] dentro de un período completo (PERIOD_TICKS).
//
// Parámetros por defecto para servomotor SG90 (50 Hz, 1ms a 2ms de ancho de pulso):
//   - CLK_FREQ = 50_000_000 (50 MHz)
//   - PWM_FREQ = 50 (50 Hz -> periodo de 20 ms)
//   - PERIOD_TICKS = 50MHz / 50Hz = 1_000_000 ciclos
//   - MIN_DUTY = 50_000 ciclos (1 ms pulso -> 0 grados)
//   - MAX_DUTY = 100_000 ciclos (2 ms pulso -> 180 grados)
//=============================================================================

module pwm_generator #(
  parameter int CLK_FREQ     = 50_000_000,
  parameter int PWM_FREQ     = 50,
  parameter int MIN_DUTY     = 0,
  parameter int MAX_DUTY     = CLK_FREQ / PWM_FREQ
)(
  input  logic        clk,
  input  logic        rst_n,
  input  logic [15:0] i_control,   // Entrada 0..65535 (0: cerrado/0%, 65535: abierto/100%)
  output logic        o_pwm
);

  localparam int PERIOD_TICKS = CLK_FREQ / PWM_FREQ;
  localparam int DUTY_RANGE   = MAX_DUTY - MIN_DUTY;

  logic [31:0] r_counter;
  logic [31:0] r_duty_ticks;

  // Cálculo del ciclo de trabajo en ticks de reloj
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      r_duty_ticks <= MIN_DUTY;
    end
    else begin
      // duty = MIN_DUTY + (DUTY_RANGE * i_control) / 65536
      r_duty_ticks <= MIN_DUTY + 32'((32'(DUTY_RANGE) * 32'(i_control)) >> 16);
    end
  end

  // Contador del período PWM
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      r_counter <= '0;
      o_pwm     <= 1'b0;
    end
    else begin
      if (r_counter >= 32'(PERIOD_TICKS - 1)) begin
        r_counter <= '0;
      end
      else begin
        r_counter <= r_counter + 1'b1;
      end

      // Generar señal de salida PWM
      o_pwm <= (r_counter < r_duty_ticks);
    end
  end

endmodule : pwm_generator

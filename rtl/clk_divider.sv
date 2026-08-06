//=============================================================================
// clk_divider.sv — Divisor de Reloj Parametrizable
//
// Proyecto : Caudalímetro Difuso Embebido en FPGA
// Curso    : Sistemas Electrónicos (EL215BLI) — UNSAAC
// Target   : Intel MAX 10 (10M08SCE144C8G) · 50 MHz
//
// Descripción:
//   Genera un pulso de 1 ciclo de reloj a frecuencia reducida.
//   Configurado por defecto para producir un tick de 1 Hz (ventana
//   de 1 segundo) a partir del reloj base de 50 MHz.
//
//   Usos principales:
//     - Ventana de conteo para freq_counter (1 segundo)
//     - Refresh de display 7 segmentos (~1 kHz)
//     - Parpadeo de LEDs de diagnóstico
//
// Parámetros:
//   CLK_FREQ   — Frecuencia del reloj de entrada en Hz
//   TARGET_HZ  — Frecuencia deseada del tick de salida en Hz
//
// Recursos estimados: ~26 FFs (contador 26-bit), ~30 LUTs
//=============================================================================

module clk_divider #(
  parameter int CLK_FREQ  = 50_000_000,   // Reloj de entrada: 50 MHz (oscilador de la placa FPGA Init)
  parameter int TARGET_HZ = 1             // Frecuencia objetivo del tick de salida: 1 Hz por defecto
)(
  input  logic i_clk,                     // Señal de reloj del sistema (dominio único de 50 MHz)
  input  logic i_rst_n,                   // Reset asíncrono activo bajo (power-on o botón externo)
  output logic o_tick                     // Pulso de salida: dura exactamente 1 ciclo de i_clk a TARGET_HZ
);

  // Cuenta máxima del contador: (CLK_FREQ / TARGET_HZ) - 1 ciclos entre cada tick.
  // Para 50 MHz / 1 Hz = 49_999_999 ciclos por periodo de salida.
  localparam int COUNT_MAX = CLK_FREQ / TARGET_HZ - 1;

  // Ancho óptimo del contador calculado en tiempo de síntesis con $clog2.
  // Para COUNT_MAX = 49_999_999 → CNT_WIDTH = 26 bits (suficiente hasta 67M ciclos).
  localparam int CNT_WIDTH = $clog2(COUNT_MAX + 1);

  // Registro del contador de ciclos: cuenta de 0 a COUNT_MAX y se reinicia.
  logic [CNT_WIDTH-1:0] r_count;

  always_ff @(posedge i_clk or negedge i_rst_n) begin
    if (!i_rst_n) begin
      // RESET: Forzar contador a cero y desactivar tick de salida.
      r_count <= '0;                      // Inicializar contador en 0
      o_tick  <= 1'b0;                    // Asegurar que no hay tick espúreo al arrancar
    end
    else begin
      if (r_count == CNT_WIDTH'(COUNT_MAX)) begin
        // ROLLOVER: El contador alcanzó el valor máximo → un periodo completo transcurrió.
        r_count <= '0;                    // Reiniciar contador para el próximo periodo
        o_tick  <= 1'b1;                  // Generar pulso de tick durante exactamente 1 ciclo de reloj
      end
      else begin
        // CONTEO: Incrementar el contador en cada ciclo de reloj.
        r_count <= r_count + 1'b1;        // Avanzar 1 posición hacia COUNT_MAX
        o_tick  <= 1'b0;                  // Mantener tick inactivo durante la cuenta
      end
    end
  end

endmodule : clk_divider

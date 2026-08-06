//=============================================================================
// freq_counter.sv — Contador de Frecuencia con Derivada
//
// Proyecto : Caudalímetro Difuso Embebido en FPGA
// Curso    : Sistemas Electrónicos (EL215BLI) — UNSAAC
// Target   : Intel MAX 10 (10M08SCE144C8G) · 50 MHz
//
// Descripción:
//   Cuenta los pulsos del detector de flancos durante una ventana
//   temporal de 1 segundo (controlada por i_window_tick del clk_divider).
//   Al final de cada ventana:
//     1. Captura el conteo como frecuencia (Hz ≈ pulsos/seg)
//     2. Calcula la derivada: dFreq = freq_actual - freq_anterior
//     3. Reinicia el contador para la siguiente ventana
//
//   Conversión a caudal (L/min) según ecuación del fabricante:
//     Q(L/min) = (F + 3) / 7.5
//   Esta conversión se realiza downstream en el auto_calibrator.
//
//   Ecuación sensor YF-S201:
//     F = 7.5 * Q − 3  →  450 pulsos/litro
//
// Salidas:
//   o_freq       — Frecuencia medida (pulsos en la ventana), unsigned 16-bit
//   o_deriv      — Derivada de frecuencia (signed): freq - freq_prev
//   o_valid      — Pulso de 1 ciclo cuando los datos son válidos
//
// Recursos estimados: ~48 FFs, ~30 LUTs
//=============================================================================

module freq_counter #(
  parameter int COUNT_WIDTH = 16           // Ancho del contador de pulsos: 16 bits (max 65535 Hz)
)(
  input  logic                            i_clk,          // Reloj del sistema (50 MHz)
  input  logic                            i_rst_n,        // Reset asíncrono activo bajo
  input  logic                            i_pulse,        // Pulso limpio del pulse_detector (1 ciclo/flanco)
  input  logic                            i_window_tick,  // Tick de 1 segundo del clk_divider (fin de ventana)
  output logic [COUNT_WIDTH-1:0]          o_freq,         // Frecuencia medida (pulsos/s = Hz, unsigned)
  output logic signed [COUNT_WIDTH-1:0]   o_deriv,        // Derivada temporal: freq_actual − freq_anterior
  output logic                            o_valid         // Strobe: dato nuevo disponible (1 ciclo)
);

  // ── Contador de pulsos en la ventana activa ──
  // Se incrementa con cada pulso del sensor y se reinicia al final de cada ventana.
  logic [COUNT_WIDTH-1:0] r_count;         // Contador de pulsos acumulados en la ventana actual

  // ── Registros de resultado (actualizados al final de cada ventana) ──
  logic [COUNT_WIDTH-1:0] r_freq;          // Frecuencia de la ventana actual (resultado latched)
  logic [COUNT_WIDTH-1:0] r_freq_prev;     // Frecuencia de la ventana anterior (para derivada)

  always_ff @(posedge i_clk or negedge i_rst_n) begin
    if (!i_rst_n) begin
      // RESET: Inicializar todos los registros y salidas a cero.
      r_count     <= '0;                   // Contador de pulsos a cero
      r_freq      <= '0;                   // Frecuencia actual a cero
      r_freq_prev <= '0;                   // Frecuencia anterior a cero
      o_freq      <= '0;                   // Salida de frecuencia a cero
      o_deriv     <= '0;                   // Salida de derivada a cero
      o_valid     <= 1'b0;                 // Sin dato válido al arrancar
    end
    else begin
      // DEFAULT: Desactivar strobe de validez (dura solo 1 ciclo).
      o_valid <= 1'b0;

      if (i_window_tick) begin
        // ── FIN DE VENTANA: capturar resultado y preparar siguiente ventana ──
        r_freq_prev <= r_freq;             // Guardar frecuencia anterior para calcular derivada
        r_freq      <= r_count;            // Latchar conteo actual como nueva frecuencia
        o_freq      <= r_count;            // Propagar frecuencia a la salida

        // Derivada temporal: diferencia entre mediciones consecutivas (signed).
        // Se extiende a signed ({1'b0, x}) para evitar underflow en resta unsigned.
        o_deriv     <= $signed({1'b0, r_count})  // Freq actual (extendida a signed)
                     - $signed({1'b0, r_freq});  // Freq anterior (extendida a signed)

        o_valid     <= 1'b1;               // Activar strobe: freq y deriv son válidos este ciclo
        r_count     <= '0;                 // Reiniciar contador para la siguiente ventana de 1 segundo
      end
      else if (i_pulse) begin
        // ── PULSO DEL SENSOR: incrementar contador con protección anti-overflow ──
        if (r_count != {COUNT_WIDTH{1'b1}})// Solo incrementar si no estamos en máximo (65535)
          r_count <= r_count + 1'b1;       // Acumular pulso del sensor YF-S201
      end
    end
  end

endmodule : freq_counter

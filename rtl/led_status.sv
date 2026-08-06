//=============================================================================
// led_status.sv — Controlador de LEDs de Estado y Diagnóstico
//
// Proyecto : Caudalímetro Difuso Embebido en FPGA
// Curso    : Sistemas Electrónicos (EL215BLI) — UNSAAC
// Target   : Intel MAX 10 (10M08SCE144C8G) · 50 MHz
//
// Descripción:
//   Controla 4 LEDs indicadores del estado del sistema:
//     LED 0 (Verde)    — OK:    Sistema operando correctamente (sólido)
//     LED 1 (Amarillo) — WARN:  Advertencia (parpadeo lento ~1 Hz)
//     LED 2 (Rojo)     — ALERT: Alerta crítica (parpadeo rápido ~4 Hz)
//     LED 3 (Azul)     — DEBUG: Heartbeat (parpadeo ~0.5 Hz = señal de vida)
//
// Recursos estimados: ~10 FFs, ~15 LUTs
//=============================================================================

module led_status #(
  parameter int CLK_FREQ = 50_000_000     // Frecuencia del reloj del sistema (Hz)
)(
  input  logic i_clk,                     // Reloj del sistema (50 MHz)
  input  logic i_rst_n,                   // Reset asíncrono activo bajo

  // ── Señales de estado provenientes del auto_calibrator ──
  input  logic i_status_ok,               // Flag: operación normal (sin anomalías)
  input  logic i_status_warn,             // Flag: advertencia (burbuja, error alto)
  input  logic i_status_alert,            // Flag: alerta crítica (fuga, atasco)

  // ── Base de tiempo ──
  input  logic i_tick_1hz,                // Tick de 1 Hz del clk_divider principal

  // ── Salidas a LEDs (activo alto) ──
  output logic o_led_ok,                  // LED 0 verde: encendido sólido cuando OK
  output logic o_led_warn,                // LED 1 amarillo: parpadeo lento cuando WARN
  output logic o_led_alert,               // LED 2 rojo: parpadeo rápido cuando ALERT
  output logic o_led_heartbeat            // LED 3 azul: parpadeo constante (señal de vida FPGA)
);

  // ═══════════════════════════════════════════════════════════════════════
  //  Contador de parpadeo lento (basado en tick de 1 Hz)
  // ═══════════════════════════════════════════════════════════════════════
  // Usa el tick de 1 Hz para generar patrones de parpadeo sin divisores extra.
  logic [3:0] r_blink_count;               // Contador de ticks de 1 Hz (0..15, recicla cada 16 seg)

  always_ff @(posedge i_clk or negedge i_rst_n) begin
    if (!i_rst_n)
      r_blink_count <= 4'd0;              // Reiniciar contador de parpadeo al reset
    else if (i_tick_1hz)
      r_blink_count <= r_blink_count + 4'd1; // Incrementar cada segundo (wraps automáticamente)
  end

  // ═══════════════════════════════════════════════════════════════════════
  //  Generación de señales de parpadeo a diferentes frecuencias
  // ═══════════════════════════════════════════════════════════════════════
  logic w_blink_slow;                      // Toggle lento: cambia cada 1 segundo (~0.5 Hz visual)
  logic w_blink_fast;                      // Toggle medio: cambia cada 2 ticks (no usado directamente)

  assign w_blink_slow = r_blink_count[0]; // Bit 0: alterna cada tick → periodo 2 seg → 0.5 Hz
  assign w_blink_fast = r_blink_count[1]; // Bit 1: alterna cada 2 ticks → periodo 4 seg

  // ── Parpadeo rápido real a ~4 Hz (independiente del tick de 1 Hz) ──
  // Se necesita un divisor dedicado porque 4 Hz requiere resolución sub-segundo.
  // Parámetros: 50 MHz / 8 semi-periodos/seg = 6,250,000 ciclos por toggle.
  localparam int FAST_BLINK_MAX = CLK_FREQ / 8 - 1; // Cuenta máxima para toggle a 4 Hz
  localparam int FB_WIDTH = $clog2(FAST_BLINK_MAX + 1); // Ancho del contador (~23 bits)

  logic [FB_WIDTH-1:0] r_fast_count;       // Contador de ciclos para parpadeo rápido
  logic                r_fast_blink;       // Señal de parpadeo rápido (toggle a 4 Hz)

  always_ff @(posedge i_clk or negedge i_rst_n) begin
    if (!i_rst_n) begin
      r_fast_count <= '0;                  // Reiniciar contador de parpadeo rápido
      r_fast_blink <= 1'b0;                // Iniciar en bajo
    end
    else begin
      if (r_fast_count == FB_WIDTH'(FAST_BLINK_MAX)) begin
        r_fast_count <= '0;                // Reiniciar contador al alcanzar máximo
        r_fast_blink <= ~r_fast_blink;     // Invertir señal de parpadeo (toggle)
      end
      else begin
        r_fast_count <= r_fast_count + 1'b1; // Incrementar hacia el próximo toggle
      end
    end
  end

  // ═══════════════════════════════════════════════════════════════════════
  //  Asignación final de LEDs según estado y patrón de parpadeo
  // ═══════════════════════════════════════════════════════════════════════
  always_comb begin
    o_led_ok        = i_status_ok;                  // LED OK: sólido cuando todo bien
    o_led_warn      = i_status_warn & w_blink_slow; // LED WARN: parpadeo lento cuando hay advertencia
    o_led_alert     = i_status_alert & r_fast_blink;// LED ALERT: parpadeo rápido cuando hay alerta
    o_led_heartbeat = w_blink_slow;                 // LED Heartbeat: siempre parpadea (FPGA activa)
  end

endmodule : led_status

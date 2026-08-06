//=============================================================================
// pulse_detector.sv — Detector de Flancos con Anti-Rebote Digital
//
// Proyecto : Caudalímetro Difuso Embebido en FPGA
// Curso    : Sistemas Electrónicos (EL215BLI) — UNSAAC
// Target   : Intel MAX 10 (10M08SCE144C8G) · 50 MHz
//
// Descripción:
//   Sincroniza la señal asíncrona del sensor YF-S201 al dominio de
//   reloj de 50 MHz mediante un doble flip-flop, aplica un filtro
//   anti-rebote digital, y genera un pulso limpio de 1 ciclo por
//   cada flanco ascendente detectado.
//
//   Cadena de procesamiento:
//     Sensor → [FF sync 1] → [FF sync 2] → [Debounce] → [Edge detect]
//
// Parámetros:
//   DEBOUNCE_TICKS — Ciclos de estabilidad requeridos antes de aceptar
//                    un cambio. Default: 5000 (~100 μs a 50 MHz).
//                    El YF-S201 genera máx ~225 Hz, así que 100 μs
//                    es seguro contra rebotes mecánicos.
//
// Recursos estimados: ~15 FFs, ~20 LUTs
//=============================================================================

module pulse_detector #(
  parameter int DEBOUNCE_TICKS = 5000     // Ciclos de reloj requeridos para validar un cambio (~100 μs @ 50 MHz)
)(
  input  logic i_clk,                     // Reloj del sistema (50 MHz, dominio único)
  input  logic i_rst_n,                   // Reset asíncrono activo bajo
  input  logic i_sensor_raw,              // Señal directa del sensor YF-S201 (post level-shifter 5V→3.3V)
  output logic o_pulse                    // Pulso limpio: exactamente 1 ciclo de i_clk por flanco ascendente
);

  // ═══════════════════════════════════════════════════════════════════════
  //  Sincronizador de doble flip-flop (anti-metaestabilidad)
  // ═══════════════════════════════════════════════════════════════════════
  // La señal del sensor es asíncrona respecto a i_clk. Sin sincronización,
  // la lógica downstream podría entrar en estado metaestable. Dos flip-flops
  // en cascada reducen la probabilidad de fallo a ~10^-20 (para MTBF > 100 años).
  logic r_sync_1, r_sync_2;               // Cadena de sincronización: 2 etapas

  always_ff @(posedge i_clk or negedge i_rst_n) begin
    if (!i_rst_n) begin
      r_sync_1 <= 1'b0;                   // Limpiar primer FF de sincronización al reset
      r_sync_2 <= 1'b0;                   // Limpiar segundo FF de sincronización al reset
    end
    else begin
      r_sync_1 <= i_sensor_raw;           // Etapa 1: capturar señal asíncrona (puede ser metaestable)
      r_sync_2 <= r_sync_1;               // Etapa 2: re-muestrear (resuelve metaestabilidad)
    end
  end

  // ═══════════════════════════════════════════════════════════════════════
  //  Filtro anti-rebote digital (debounce)
  // ═══════════════════════════════════════════════════════════════════════
  // El contacto mecánico del sensor de efecto Hall puede generar rebotes
  // (bouncing) de ~10-50 μs. Este filtro requiere DEBOUNCE_TICKS ciclos
  // consecutivos de señal estable antes de aceptar un cambio de nivel.

  // Ancho del contador de debounce: calculado automáticamente en síntesis.
  // Para DEBOUNCE_TICKS=5000 → DB_WIDTH = 13 bits (cabe hasta 8191).
  localparam int DB_WIDTH = $clog2(DEBOUNCE_TICKS + 1);

  logic [DB_WIDTH-1:0] r_db_count;        // Contador de ciclos de estabilidad consecutivos
  logic                r_debounced;        // Señal filtrada (libre de rebotes)

  always_ff @(posedge i_clk or negedge i_rst_n) begin
    if (!i_rst_n) begin
      r_db_count  <= '0;                   // Reiniciar contador de debounce
      r_debounced <= 1'b0;                 // Señal filtrada inicia en bajo
    end
    else begin
      if (r_sync_2 != r_debounced) begin
        // TRANSICIÓN DETECTADA: la señal sincronizada difiere de la salida filtrada.
        // Contar ciclos consecutivos hasta confirmar que el cambio es real.
        if (r_db_count == DB_WIDTH'(DEBOUNCE_TICKS)) begin
          r_debounced <= r_sync_2;         // CONFIRMADO: aceptar el nuevo nivel como válido
          r_db_count  <= '0;               // Reiniciar contador para la próxima transición
        end
        else begin
          r_db_count <= r_db_count + 1'b1; // PENDIENTE: incrementar contador de estabilidad
        end
      end
      else begin
        // SEÑAL ESTABLE: la entrada coincide con la salida filtrada → no hay transición.
        r_db_count <= '0;                  // Reiniciar contador (la señal volvió a su estado previo)
      end
    end
  end

  // ═══════════════════════════════════════════════════════════════════════
  //  Detector de flanco ascendente (rising edge)
  // ═══════════════════════════════════════════════════════════════════════
  // Genera un pulso de exactamente 1 ciclo de reloj cuando la señal
  // debounced pasa de 0 a 1 (flanco ascendente = paso de la paleta del sensor).
  logic r_debounced_prev;                  // Registro del valor anterior de la señal filtrada

  always_ff @(posedge i_clk or negedge i_rst_n) begin
    if (!i_rst_n)
      r_debounced_prev <= 1'b0;            // Inicializar historial en bajo
    else
      r_debounced_prev <= r_debounced;     // Almacenar valor actual para comparación en el próximo ciclo
  end

  // Lógica combinacional: pulso = flanco ascendente = (actual=1) AND (anterior=0).
  assign o_pulse = r_debounced & ~r_debounced_prev;  // Pulso de 1 ciclo por revolución de la turbina

endmodule : pulse_detector

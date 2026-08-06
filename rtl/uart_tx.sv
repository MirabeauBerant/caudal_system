//=============================================================================
// uart_tx.sv — Transmisor UART para comunicación con ESP32
//
// Proyecto : Caudalímetro Difuso Embebido en FPGA
// Curso    : Sistemas Electrónicos (EL215BLI) — UNSAAC
// Target   : Intel MAX 10 (10M08SCE144C8G) · 50 MHz
//
// Descripción:
//   Módulo de transmisión UART estándar (8N1: 8 bits de datos, sin
//   paridad, 1 bit de parada). Permite enviar tramas de datos
//   serializadas hacia el ESP32 como pasarela IoT.
//
//   Protocolo de trama UART:
//     [IDLE=1] → [START=0] → [D0..D7 LSB-first] → [STOP=1] → [IDLE=1]
//
//   La FSM controla la temporización de cada bit usando un contador
//   de ticks de reloj por bit (BIT_TICKS = CLK_FREQ / BAUD_RATE).
//
// Parámetros:
//   CLK_FREQ   — Frecuencia del reloj de entrada en Hz (default: 50 MHz)
//   BAUD_RATE  — Velocidad de transmisión en baudios (default: 115200)
//
// Interfaz:
//   i_data[7:0] — Byte a transmitir (debe ser estable mientras o_busy=0)
//   i_start     — Pulso de inicio de transmisión (1 ciclo)
//   o_tx        — Línea serial de salida (conectar a PIN_118 → ESP32 RX)
//   o_busy      — Indicador de transmisión en curso (1 = ocupado)
//
// Latencia: (1 + 8 + 1) × BIT_TICKS ciclos de reloj por byte transmitido
// Recursos estimados: ~25 FFs, ~30 LUTs
//=============================================================================

module uart_tx #(
  parameter CLK_FREQ  = 50_000_000,       // Reloj del sistema: 50 MHz
  parameter BAUD_RATE = 115200            // Velocidad UART: 115200 baudios (estándar ESP32)
)(
  input  logic       i_clk,              // Señal de reloj del sistema (dominio único de 50 MHz)
  input  logic       i_rst_n,            // Reset asíncrono activo bajo
  input  logic [7:0] i_data,             // Byte de datos a transmitir (latched en flanco de i_start)
  input  logic       i_start,            // Pulso de 1 ciclo que inicia la transmisión del byte
  output logic       o_tx,               // Línea serial de salida UART (idle = alto)
  output logic       o_busy              // Flag de ocupado: 1 mientras transmite, 0 cuando listo
);

  // Ciclos de reloj por bit UART: 50 MHz / 115200 = 434 ciclos por bit.
  // Esto garantiza la temporización exacta de cada símbolo en la trama serial.
  localparam int BIT_TICKS = CLK_FREQ / BAUD_RATE;

  // FSM de 4 estados para controlar la secuencia de transmisión UART 8N1.
  // IDLE → START (bit bajo) → DATA (8 bits, LSB primero) → STOP (bit alto) → IDLE
  typedef enum logic [1:0] {
    IDLE  = 2'b00,                        // Esperando solicitud de envío (o_tx = alto)
    START = 2'b01,                        // Transmitiendo bit de inicio (o_tx = bajo por BIT_TICKS)
    DATA  = 2'b10,                        // Transmitiendo bits de datos D0..D7 (LSB primero)
    STOP  = 2'b11                         // Transmitiendo bit de parada (o_tx = alto por BIT_TICKS)
  } state_t;

  state_t r_state, w_next_state;          // Estado actual (registrado) y próximo estado (combinacional)
  logic [15:0] r_tick_cnt, w_tick_cnt;    // Contador de ticks dentro de cada bit (0..BIT_TICKS-1)
  logic [2:0]  r_bit_cnt, w_bit_cnt;     // Índice del bit actual en transmisión (0..7 para 8 bits)
  logic [7:0]  r_tx_data, w_tx_data;     // Registro de desplazamiento con el byte siendo transmitido
  logic        r_tx, w_tx;               // Valor actual de la línea serial (registrado para glitch-free)

  // ── Registro secuencial: captura el próximo estado en cada flanco de reloj ──
  always_ff @(posedge i_clk or negedge i_rst_n) begin
    if (!i_rst_n) begin
      r_state    <= IDLE;                 // Arrancar en estado inactivo
      r_tick_cnt <= '0;                   // Contador de ticks a cero
      r_bit_cnt  <= '0;                   // Índice de bit a cero
      r_tx_data  <= '0;                   // Limpiar registro de datos
      r_tx       <= 1'b1;                 // Línea UART idle = alto (marca)
    end else begin
      r_state    <= w_next_state;         // Avanzar al próximo estado calculado por la lógica comb.
      r_tick_cnt <= w_tick_cnt;           // Actualizar contador de temporización de bit
      r_bit_cnt  <= w_bit_cnt;            // Actualizar índice de bit en curso
      r_tx_data  <= w_tx_data;            // Actualizar contenido del registro de desplazamiento
      r_tx       <= w_tx;                 // Actualizar valor de la línea serial de salida
    end
  end

  // ── Lógica combinacional: calcula próximo estado y señales de control ──
  always_comb begin
    // Valores por defecto: mantener estado actual (evita latches inferidos).
    w_next_state = r_state;               // Permanecer en el mismo estado salvo transición explícita
    w_tick_cnt   = r_tick_cnt;            // Mantener cuenta de ticks actual
    w_bit_cnt    = r_bit_cnt;             // Mantener índice de bit actual
    w_tx_data    = r_tx_data;             // Mantener datos del registro de desplazamiento
    w_tx         = r_tx;                  // Mantener nivel de la línea serial
    o_busy       = 1'b1;                  // Por defecto reportar ocupado (se sobreescribe en IDLE)

    case (r_state)
      // ── IDLE: Esperando solicitud de envío ──
      IDLE: begin
        o_busy = 1'b0;                    // Indicar que el transmisor está disponible
        w_tx   = 1'b1;                    // Mantener línea serial en alto (mark / idle)
        if (i_start) begin
          w_tx_data    = i_data;          // Capturar (latch) el byte a transmitir desde la entrada
          w_tick_cnt   = '0;              // Reiniciar contador de ticks para el bit de inicio
          w_next_state = START;           // Transicionar al estado de transmisión del bit START
        end
      end

      // ── START: Transmitiendo el bit de inicio (espacio = bajo) ──
      START: begin
        w_tx = 1'b0;                      // Forzar línea serial a bajo (bit de inicio UART)
        if (r_tick_cnt < BIT_TICKS - 1) begin
          w_tick_cnt = r_tick_cnt + 1'b1; // Contar ciclos de reloj hasta completar la duración de 1 bit
        end else begin
          w_tick_cnt   = '0;              // Reiniciar contador para el primer bit de datos
          w_bit_cnt    = '0;              // Iniciar transmisión desde D0 (LSB)
          w_next_state = DATA;            // Transicionar al estado de transmisión de datos
        end
      end

      // ── DATA: Transmitiendo los 8 bits de datos (LSB primero) ──
      DATA: begin
        w_tx = r_tx_data[r_bit_cnt];     // Colocar en la línea serial el bit actual (D0..D7)
        if (r_tick_cnt < BIT_TICKS - 1) begin
          w_tick_cnt = r_tick_cnt + 1'b1; // Esperar BIT_TICKS ciclos por cada bit de datos
        end else begin
          w_tick_cnt = '0;                // Reiniciar contador de ticks para el próximo bit
          if (r_bit_cnt < 7) begin
            w_bit_cnt = r_bit_cnt + 1'b1; // Avanzar al siguiente bit (D1, D2, ... D7)
          end else begin
            w_next_state = STOP;          // Todos los 8 bits transmitidos → pasar al bit de parada
          end
        end
      end

      // ── STOP: Transmitiendo el bit de parada (marca = alto) ──
      STOP: begin
        w_tx = 1'b1;                      // Forzar línea serial a alto (bit de parada UART)
        if (r_tick_cnt < BIT_TICKS - 1) begin
          w_tick_cnt = r_tick_cnt + 1'b1; // Esperar la duración completa del bit de parada
        end else begin
          w_next_state = IDLE;            // Transmisión completada → regresar a espera
        end
      end

      // ── DEFAULT: Estado de seguridad ante síntesis impredecible ──
      default: w_next_state = IDLE;       // Cualquier estado no codificado → regresar a IDLE
    endcase
  end

  // Conectar el registro de salida directamente al puerto o_tx.
  // Se usa registro (r_tx) en lugar de lógica combinacional para evitar glitches
  // en la línea serial que podrían corromper la trama UART.
  assign o_tx = r_tx;

endmodule : uart_tx

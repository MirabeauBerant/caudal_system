//=============================================================================
// ema_filter.sv — Filtro de Media Móvil Exponencial (EMA)
//
// Proyecto : Caudalímetro Difuso Embebido en FPGA
// Curso    : Sistemas Electrónicos (EL215BLI) — UNSAAC
// Target   : Intel MAX 10 (10M08SCE144C8G) · 50 MHz
//
// Descripción:
//   Implementa un filtro EMA (Exponential Moving Average) para suavizar
//   las mediciones de frecuencia y derivada antes del motor difuso.
//
//   Ecuación:
//     y[n] = α · x[n] + (1 − α) · y[n-1]
//
//   Implementación sin multiplicaciones:
//     α = 1/(2^SHIFT_BITS), implementado como desplazamiento a la derecha.
//
//     y[n] = y[n-1] + (x[n] - y[n-1]) >> SHIFT_BITS
//
//   Con SHIFT_BITS=3:  α = 1/8 = 0.125 (suavizado moderado)
//   Con SHIFT_BITS=4:  α = 1/16 = 0.0625 (suavizado fuerte)
//
// Parámetros:
//   DATA_WIDTH  — Ancho de datos (default: 16 bits)
//   SHIFT_BITS  — Bits de shift para α (default: 3 → α=1/8)
//   SIGNED_DATA — Si los datos son con signo (default: 1 = signed)
//
// Latencia: 1 ciclo de reloj
// Recursos estimados: ~20 FFs, ~25 LUTs
//=============================================================================

module ema_filter #(
  parameter int DATA_WIDTH  = 16,          // Ancho de la palabra de datos de entrada/salida (bits)
  parameter int SHIFT_BITS  = 3,           // Exponente del factor α: α = 1/2^SHIFT_BITS
  parameter int SIGNED_DATA = 1            // Modo de aritmética: 1 = signed (derivada), 0 = unsigned (freq)
)(
  input  logic                          i_clk,      // Reloj del sistema (50 MHz)
  input  logic                          i_rst_n,    // Reset asíncrono activo bajo
  input  logic [DATA_WIDTH-1:0]         i_data,     // Dato de entrada (frecuencia o derivada)
  input  logic                          i_valid,    // Strobe: indica que i_data tiene un valor nuevo
  output logic [DATA_WIDTH-1:0]         o_filtered, // Dato suavizado (mismo ancho que la entrada)
  output logic                          o_valid     // Strobe de salida: dato filtrado listo
);

  // Ancho extendido para cálculo intermedio: añadir SHIFT_BITS de precisión fraccionaria.
  // Esto evita perder resolución al dividir por 2^SHIFT_BITS en cada iteración.
  // Para DATA_WIDTH=16, SHIFT_BITS=3 → EXT_WIDTH=19 bits internos.
  localparam int EXT_WIDTH = DATA_WIDTH + SHIFT_BITS;

  // Acumulador interno con precisión extendida (contiene bits fraccionarios).
  // Los SHIFT_BITS bits bajos son la parte fraccionaria (no visibles en la salida).
  logic signed [EXT_WIDTH-1:0] r_accum;    // Acumulador EMA: almacena y[n-1] escalado por 2^SHIFT_BITS

  // ── Señales intermedias del cálculo EMA ──
  logic signed [EXT_WIDTH-1:0] w_input_ext; // Entrada escalada: x[n] × 2^SHIFT_BITS
  logic signed [EXT_WIDTH-1:0] w_diff;      // Diferencia: (x[n] × 2^SHIFT) − acumulador
  logic signed [EXT_WIDTH-1:0] w_delta;     // Incremento: diferencia ÷ 2^SHIFT_BITS = α × (x − y)
  logic signed [EXT_WIDTH-1:0] w_new_accum; // Nuevo acumulador: y[n] = y[n-1] + delta

  // ── Extensión de la entrada según modo signed/unsigned ──
  // Se escala la entrada por 2^SHIFT_BITS para alinear con la precisión del acumulador.
  generate
    if (SIGNED_DATA) begin : gen_signed
      // Modo signed: extensión de signo + shift aritmético a la izquierda.
      assign w_input_ext = EXT_WIDTH'($signed(i_data)) <<< SHIFT_BITS;
    end
    else begin : gen_unsigned
      // Modo unsigned: extensión con cero + shift lógico a la izquierda.
      assign w_input_ext = EXT_WIDTH'({1'b0, i_data}) <<< SHIFT_BITS;
    end
  endgenerate

  // Diferencia entre entrada escalada y acumulador: e[n] = x_scaled − accum.
  assign w_diff  = w_input_ext - r_accum;  // Error del filtro (cuánto difiere la entrada del promedio)

  // Delta = error / 2^SHIFT_BITS: equivale a multiplicar por α = 1/2^SHIFT.
  // Se usa shift aritmético (>>>) para preservar el signo en datos signed.
  assign w_delta = w_diff >>> SHIFT_BITS;  // Fracción del error que se aplica al acumulador

  // Nuevo valor del acumulador: y_scaled[n] = y_scaled[n-1] + α × (x_scaled − y_scaled[n-1]).
  assign w_new_accum = r_accum + w_delta;  // Actualización incremental del promedio EMA

  // ── Registro secuencial: actualiza el acumulador en cada dato nuevo ──
  always_ff @(posedge i_clk or negedge i_rst_n) begin
    if (!i_rst_n) begin
      r_accum  <= '0;                      // Inicializar acumulador a cero (filtro arranca sin historial)
      o_valid  <= 1'b0;                    // Sin dato válido al arrancar
    end
    else begin
      o_valid <= 1'b0;                     // Default: desactivar strobe (dura solo 1 ciclo)
      if (i_valid) begin
        r_accum <= w_new_accum;            // Actualizar acumulador con el nuevo valor filtrado
        o_valid <= 1'b1;                   // Señalar que la salida filtrada es válida este ciclo
      end
    end
  end

  // ── Salida: extraer la parte entera del acumulador (descartar bits fraccionarios) ──
  // Los SHIFT_BITS bits bajos son precisión interna; la salida es la parte alta.
  generate
    if (SIGNED_DATA) begin : gen_out_signed
      // Shift aritmético a la derecha: preserva el signo en datos signed.
      assign o_filtered = DATA_WIDTH'(r_accum >>> SHIFT_BITS);
    end
    else begin : gen_out_unsigned
      // Shift lógico a la derecha: rellena con ceros para datos unsigned.
      assign o_filtered = DATA_WIDTH'(r_accum >> SHIFT_BITS);
    end
  endgenerate

endmodule : ema_filter

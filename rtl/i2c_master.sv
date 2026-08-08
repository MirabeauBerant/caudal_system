//=============================================================================
// i2c_master.sv — Maestro I2C Byte-Level (Open-Drain, Fast Mode 400 kHz)
//
// Proyecto : Caudalímetro Difuso Embebido en FPGA
// Target   : Intel MAX 10 (10M08SCE144C8G) · 50 MHz
//
// Descripción:
//   Controlador I2C maestro con interfaz de nivel de byte. Genera START,
//   STOP, bits de dato y ciclos ACK/NACK conforme al estándar I2C Rev.6.
//   Las líneas SDA y SCL son open-drain: la FPGA las maneja como salidas
//   tristate (1 = alta impedancia, pull-up externo 4.7 kΩ).
//
// Parámetros:
//   CLK_FREQ   — Frecuencia del reloj del sistema (Hz). Default: 50 MHz.
//   SCL_FREQ   — Frecuencia SCL deseada (Hz). Default: 400 kHz (Fast Mode).
//
// Interfaz de transacción (nivel de byte):
//   i_start  — Emitir condición START antes del byte
//   i_stop   — Emitir condición STOP después del byte
//   i_rw     — 0 = Maestro escribe;  1 = Maestro lee
//   i_data   — Byte a enviar (válido cuando i_valid=1 e i_rw=0)
//   i_valid  — Strobe: dato/solicitud lista
//   o_busy   — 1 mientras el módulo procesa un byte
//   o_ack    — ACK recibido del esclavo (0=ACK OK, 1=NACK)
//   o_data   — Byte leído del esclavo (válido cuando o_byte_valid=1)
//
// Temporización (400 kHz, 50 MHz sistema):
//   TICK_DIV = 50_000_000 / (400_000 × 4) = 31 → SCL ≈ 403.2 kHz
//   Cada cuarto de período SCL = 31 ciclos = ~620 ns
//
// Recursos estimados: ~120 FFs, ~150 LUTs
//=============================================================================

module i2c_master #(
  parameter int unsigned CLK_FREQ = 50_000_000,
  parameter int unsigned SCL_FREQ = 400_000
)(
  input  logic       i_clk,
  input  logic       i_rst_n,

  // ── Interfaz byte-level ──
  input  logic       i_valid,
  input  logic       i_start,
  input  logic       i_stop,
  input  logic       i_rw,
  input  logic [7:0] i_data,

  output logic       o_busy,
  output logic       o_ack,
  output logic [7:0] o_data,
  output logic       o_byte_valid,

  // ── Líneas I2C open-drain ──
  inout  wire        io_scl,
  inout  wire        io_sda
);

  // ══════════════════════════════════════════════════════════════════════════
  //  PARÁMETROS DE TEMPORIZACIÓN
  // ══════════════════════════════════════════════════════════════════════════

  // Un tick = cuarto de período SCL
  localparam int TICK_DIV = int'(CLK_FREQ / (SCL_FREQ * 4));
  localparam int TICK_W   = $clog2(TICK_DIV + 1);

  // ══════════════════════════════════════════════════════════════════════════
  //  DEFINICIÓN DE FSM
  // ══════════════════════════════════════════════════════════════════════════

  typedef enum logic [4:0] {
    ST_IDLE       = 5'd0,
    ST_START_A    = 5'd1,   // START: SDA cae con SCL alto
    ST_START_B    = 5'd2,   // START: bajar SCL tras SDA baja
    ST_WR_DATA    = 5'd3,   // Escritura: presentar bit, SCL bajo
    ST_WR_CLK_H   = 5'd4,   // Escritura: SCL alto (esclavo muestrea)
    ST_WR_CLK_L   = 5'd5,   // Escritura: SCL baja de nuevo
    ST_RD_PREP    = 5'd6,   // Lectura: liberar SDA, SCL bajo
    ST_RD_CLK_H   = 5'd7,   // Lectura: SCL alto, muestrear SDA
    ST_RD_CLK_L   = 5'd8,   // Lectura: bajar SCL
    ST_ACK_PREP   = 5'd9,   // ACK esclavo: liberar SDA
    ST_ACK_CLK_H  = 5'd10,  // ACK esclavo: SCL sube, muestrear
    ST_ACK_CLK_L  = 5'd11,  // ACK esclavo: SCL baja, evaluar
    ST_NACK_PREP  = 5'd12,  // NACK maestro: SDA alto
    ST_NACK_CLK_H = 5'd13,  // NACK maestro: SCL sube
    ST_NACK_CLK_L = 5'd14,  // NACK maestro: SCL baja
    ST_MACK_PREP  = 5'd15,  // ACK maestro: SDA bajo (0) para pedir siguiente byte
    ST_MACK_CLK_H = 5'd16,  // ACK maestro: SCL sube
    ST_MACK_CLK_L = 5'd17,  // ACK maestro: SCL baja
    ST_STOP_A     = 5'd18,  // STOP: SDA baja con SCL bajo
    ST_STOP_B     = 5'd19,  // STOP: SCL sube con SDA bajo
    ST_STOP_C     = 5'd20,  // STOP: SDA sube con SCL alto
    ST_DONE       = 5'd21,
    ST_WAIT_NEXT  = 5'd22
  } i2c_st_t;

  i2c_st_t r_st;

  // ══════════════════════════════════════════════════════════════════════════
  //  REGISTROS INTERNOS
  // ══════════════════════════════════════════════════════════════════════════

  logic [TICK_W-1:0] r_tick_cnt;
  logic              w_tick;

  logic [2:0] r_bit_idx;
  logic [7:0] r_shift;
  logic       r_stop_pend;
  logic       r_rw_latch;
  logic       r_scl_drv;   // 1 = flotar (pull-up), 0 = pull a GND
  logic       r_sda_drv;

  // ══════════════════════════════════════════════════════════════════════════
  //  GENERADOR DE TICK
  // ══════════════════════════════════════════════════════════════════════════

  always_ff @(posedge i_clk or negedge i_rst_n) begin
    if (!i_rst_n) begin
      r_tick_cnt <= '0;
    end else begin
      if (r_tick_cnt == (TICK_DIV - 1))
        r_tick_cnt <= '0;
      else
        r_tick_cnt <= r_tick_cnt + 1'b1;
    end
  end

  assign w_tick = (r_tick_cnt == (TICK_DIV - 1));

  // ══════════════════════════════════════════════════════════════════════════
  //  FSM PRINCIPAL
  // ══════════════════════════════════════════════════════════════════════════

  always_ff @(posedge i_clk or negedge i_rst_n) begin
    if (!i_rst_n) begin
      r_st         <= ST_IDLE;
      r_scl_drv    <= 1'b1;
      r_sda_drv    <= 1'b1;
      r_bit_idx    <= 3'd7;
      r_shift      <= '0;
      r_stop_pend  <= 1'b0;
      r_rw_latch   <= 1'b0;
      o_busy       <= 1'b0;
      o_ack        <= 1'b1;
      o_data       <= '0;
      o_byte_valid <= 1'b0;
    end else begin
      o_byte_valid <= 1'b0;

      case (r_st)

        // ──────────────────────────────────────────
        ST_IDLE: begin
          r_scl_drv <= 1'b1;
          r_sda_drv <= 1'b1;
          o_busy    <= 1'b0;
          if (i_valid) begin
            o_busy      <= 1'b1;
            r_shift     <= i_data;
            r_stop_pend <= i_stop;
            r_rw_latch  <= i_rw;
            r_bit_idx   <= 3'd7;
            r_st        <= i_start ? ST_START_A
                                   : (i_rw ? ST_RD_PREP : ST_WR_DATA);
          end
        end

        // ──────────────────────────────────────────
        // START: SDA cae mientras SCL está alto
        ST_START_A: begin
          if (w_tick) begin
            r_sda_drv <= 1'b0;  // SDA ↓
            r_st      <= ST_START_B;
          end
        end

        ST_START_B: begin
          if (w_tick) begin
            r_scl_drv <= 1'b0;  // SCL ↓
            r_st      <= r_rw_latch ? ST_RD_PREP : ST_WR_DATA;
          end
        end

        // ──────────────────────────────────────────
        // ESCRITURA DE BYTE: presentar bit → SCL alto → SCL bajo → siguiente bit
        ST_WR_DATA: begin
          if (w_tick) begin
            r_sda_drv <= r_shift[7];
            r_scl_drv <= 1'b0;
            r_st      <= ST_WR_CLK_H;
          end
        end

        ST_WR_CLK_H: begin
          if (w_tick) begin
            r_scl_drv <= 1'b1;  // SCL ↑ (esclavo muestrea)
            r_st      <= ST_WR_CLK_L;
          end
        end

        ST_WR_CLK_L: begin
          if (w_tick) begin
            r_scl_drv <= 1'b0;  // SCL ↓
            r_shift   <= {r_shift[6:0], 1'b0};
            if (r_bit_idx == 3'd0) begin
              r_st <= ST_ACK_PREP;
            end else begin
              r_bit_idx <= r_bit_idx - 1'b1;
              r_st      <= ST_WR_DATA;
            end
          end
        end

        // ──────────────────────────────────────────
        // LECTURA DE BYTE: liberar SDA → SCL alto → muestrear → SCL bajo
        ST_RD_PREP: begin
          if (w_tick) begin
            r_sda_drv <= 1'b1;  // Liberar SDA para que esclavo la maneje
            r_scl_drv <= 1'b0;
            r_st      <= ST_RD_CLK_H;
          end
        end

        ST_RD_CLK_H: begin
          if (w_tick) begin
            r_scl_drv <= 1'b1;
            r_shift   <= {r_shift[6:0], io_sda};  // Capturar bit
            r_st      <= ST_RD_CLK_L;
          end
        end

        ST_RD_CLK_L: begin
          if (w_tick) begin
            r_scl_drv <= 1'b0;
            if (r_bit_idx == 3'd0) begin
              // Byte completo: enviar NACK si es el último (r_stop_pend=1), o Master ACK si hay más (r_stop_pend=0)
              r_st <= r_stop_pend ? ST_NACK_PREP : ST_MACK_PREP;
            end else begin
              r_bit_idx <= r_bit_idx - 1'b1;
              r_st      <= ST_RD_PREP;
            end
          end
        end

        // ──────────────────────────────────────────
        // ACK DEL ESCLAVO (tras escritura)
        ST_ACK_PREP: begin
          if (w_tick) begin
            r_sda_drv <= 1'b1;  // Liberar SDA → esclavo pone ACK/NACK
            r_scl_drv <= 1'b0;
            r_st      <= ST_ACK_CLK_H;
          end
        end

        ST_ACK_CLK_H: begin
          if (w_tick) begin
            r_scl_drv <= 1'b1;               // SCL ↑ — esclavo presenta ACK/NACK
            o_ack     <= io_sda;             // Muestrear: 0=ACK, 1=NACK
            r_st      <= ST_ACK_CLK_L;
          end
        end

        ST_ACK_CLK_L: begin
          if (w_tick) begin
            r_scl_drv <= 1'b0;               // SCL ↓
            r_st      <= r_stop_pend ? ST_STOP_A : ST_DONE;
          end
        end

        // ──────────────────────────────────────────
        // NACK DEL MAESTRO (tras lectura final)
        ST_NACK_PREP: begin
          if (w_tick) begin
            r_sda_drv <= 1'b1;  // NACK: SDA = 1
            r_scl_drv <= 1'b0;
            r_st      <= ST_NACK_CLK_H;
          end
        end

        ST_NACK_CLK_H: begin
          if (w_tick) begin
            r_scl_drv <= 1'b1;               // SCL ↑ — NACK visible
            r_st      <= ST_NACK_CLK_L;
          end
        end

        ST_NACK_CLK_L: begin
          if (w_tick) begin
            r_scl_drv <= 1'b0;               // SCL ↓
            r_st      <= ST_STOP_A;
          end
        end

        // ──────────────────────────────────────────
        // ACK DEL MAESTRO (tras lectura de byte intermedio)
        ST_MACK_PREP: begin
          if (w_tick) begin
            r_sda_drv <= 1'b0;  // ACK Maestro: forzar SDA a GND (0)
            r_scl_drv <= 1'b0;
            r_st      <= ST_MACK_CLK_H;
          end
        end

        ST_MACK_CLK_H: begin
          if (w_tick) begin
            r_scl_drv <= 1'b1;  // SCL ↑ — esclavo lee ACK (0)
            r_st      <= ST_MACK_CLK_L;
          end
        end

        ST_MACK_CLK_L: begin
          if (w_tick) begin
            r_scl_drv <= 1'b0;  // SCL ↓
            r_sda_drv <= 1'b1;  // Liberar SDA
            r_st      <= ST_DONE;
          end
        end

        // ──────────────────────────────────────────
        // CONDICIÓN STOP: SDA baja (SCL bajo) → SCL sube → SDA sube
        ST_STOP_A: begin
          if (w_tick) begin
            r_sda_drv <= 1'b0;
            r_scl_drv <= 1'b0;
            r_st      <= ST_STOP_B;
          end
        end

        ST_STOP_B: begin
          if (w_tick) begin
            r_scl_drv <= 1'b1;   // SCL ↑
            r_st      <= ST_STOP_C;
          end
        end

        ST_STOP_C: begin
          if (w_tick) begin
            r_sda_drv <= 1'b1;   // SDA ↑ con SCL alto → STOP
            r_st      <= ST_DONE;
          end
        end

        // ──────────────────────────────────────────
        ST_DONE: begin
          if (r_rw_latch) begin
            o_data       <= r_shift;
            o_byte_valid <= 1'b1;
          end
          o_busy <= 1'b0;
          if (r_stop_pend) begin
            r_st <= ST_IDLE;
          end else begin
            r_st <= ST_WAIT_NEXT;
          end
        end

        ST_WAIT_NEXT: begin
          // Hold SCL low between bytes of the same transaction
          r_scl_drv <= 1'b0;
          if (i_valid) begin
            o_busy      <= 1'b1;
            r_shift     <= i_data;
            r_stop_pend <= i_stop;
            r_rw_latch  <= i_rw;
            r_bit_idx   <= 3'd7;
            r_st        <= i_start ? ST_START_A
                                   : (i_rw ? ST_RD_PREP : ST_WR_DATA);
          end else if (!o_busy && r_scl_drv == 1'b1) begin
             // If we somehow got here and SCL is high, it's IDLE.
             r_st <= ST_IDLE;
          end
        end

        default: r_st <= ST_IDLE;
      endcase
    end
  end

  // ══════════════════════════════════════════════════════════════════════════
  //  SALIDAS TRISTATE OPEN-DRAIN
  //  1 = alta impedancia (pull-up externo tira la línea a Vcc)
  //  0 = pull a GND activamente
  // ══════════════════════════════════════════════════════════════════════════

  assign io_scl = r_scl_drv ? 1'bz : 1'b0;
  assign io_sda = r_sda_drv ? 1'bz : 1'b0;

endmodule : i2c_master

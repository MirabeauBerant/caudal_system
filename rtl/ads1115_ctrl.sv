//=============================================================================
// ads1115_ctrl.sv — Controlador de Alto Nivel para ADS1115 (I2C)
//
// Proyecto : Caudalímetro Difuso Embebido en FPGA
// Target   : Intel MAX 10 (10M08SCE144C8G) · 50 MHz
//
// Descripción:
//   Secuencia de transacciones I2C para configurar el ADS1115 en modo
//   continuo y leer la conversión a ~10 Hz (cada 5_000_000 ciclos de reloj).
//=============================================================================

module ads1115_ctrl #(
  parameter int unsigned CLK_FREQ    = 50_000_000,
  parameter int unsigned SAMPLE_RATE = 10,          // 10 Hz
  parameter logic [6:0]  ADS_ADDR    = 7'h48        // ADDR pin a GND
)(
  input  logic        i_clk,
  input  logic        i_rst_n,

  // ── Resultado de conversión ──
  output logic signed [15:0] o_adc_raw,    // Resultado Q16.0 signed del ADS1115
  output logic               o_valid,       // Strobe: nueva lectura disponible

  // ── Interfaz con i2c_master ──
  output logic        o_i2c_valid,
  output logic        o_i2c_start,
  output logic        o_i2c_stop,
  output logic        o_i2c_rw,
  output logic [7:0]  o_i2c_data,
  input  logic        i_i2c_busy,
  input  logic        i_i2c_ack,
  input  logic [7:0]  i_i2c_data,
  input  logic        i_i2c_byte_valid
);

  localparam int unsigned SAMPLE_TICKS = CLK_FREQ / SAMPLE_RATE;
  localparam int unsigned TICK_W       = $clog2(SAMPLE_TICKS + 1);

  // Bytes de escritura para config register
  localparam logic [7:0] ADS_ADDR_W  = {ADS_ADDR, 1'b0}; // 0x90 Write
  localparam logic [7:0] ADS_ADDR_R  = {ADS_ADDR, 1'b1}; // 0x91 Read
  localparam logic [7:0] ADS_REG_CFG = 8'h01;
  localparam logic [7:0] ADS_REG_CNV = 8'h00;
  localparam logic [7:0] ADS_CFG_MSB = 8'hC0; // OS=1,MUX=AIN0,PGA=±6.144V,MODE=continuo
  localparam logic [7:0] ADS_CFG_LSB = 8'h83; // DR=128SPS, COMP desactivado

  typedef enum logic [4:0] {
    ST_RESET    = 5'd0,
    ST_INIT_0   = 5'd1,
    ST_INIT_1   = 5'd2,
    ST_INIT_2   = 5'd3,
    ST_INIT_3   = 5'd4,
    ST_WAIT     = 5'd5,
    ST_PTR_0    = 5'd6,
    ST_PTR_1    = 5'd7,
    ST_DELAY_TBUF= 5'd8,
    ST_RD_0     = 5'd9,
    ST_RD_MSB   = 5'd10,
    ST_RD_LSB   = 5'd11,
    ST_RD_DONE  = 5'd12,
    ST_WAIT_I2C = 5'd13
  } ads_st_t;

  logic [7:0] r_delay_cnt;

  ads_st_t r_st;
  ads_st_t r_st_next;

  logic [TICK_W-1:0] r_sample_cnt;
  logic              w_sample_tick;
  logic [7:0]        r_msb_latch;

  logic       r_i2c_valid;
  logic       r_i2c_start;
  logic       r_i2c_stop;
  logic       r_i2c_rw;
  logic [7:0] r_i2c_data;

  always_ff @(posedge i_clk or negedge i_rst_n) begin
    if (!i_rst_n) begin
      r_sample_cnt <= '0;
    end else begin
      if (r_sample_cnt == (SAMPLE_TICKS - 1))
        r_sample_cnt <= '0;
      else
        r_sample_cnt <= r_sample_cnt + 1'b1;
    end
  end

  assign w_sample_tick = (r_sample_cnt == (SAMPLE_TICKS - 1));

  always_ff @(posedge i_clk or negedge i_rst_n) begin
    if (!i_rst_n) begin
      r_st        <= ST_RESET;
      r_st_next   <= ST_RESET;
      r_i2c_valid <= 1'b0;
      r_i2c_start <= 1'b0;
      r_i2c_stop  <= 1'b0;
      r_i2c_rw    <= 1'b0;
      r_i2c_data  <= '0;
      r_msb_latch <= '0;
      o_adc_raw   <= '0;
      o_valid     <= 1'b0;
      r_delay_cnt <= '0;
    end else begin
      o_valid <= 1'b0;

      case (r_st)
        ST_RESET: begin
          if (w_sample_tick) r_st <= ST_INIT_0;
        end

        // ─────────────── INIT ───────────────
        ST_INIT_0: begin
          r_i2c_valid <= 1'b1;
          r_i2c_start <= 1'b1;
          r_i2c_stop  <= 1'b0;
          r_i2c_rw    <= 1'b0;
          r_i2c_data  <= ADS_ADDR_W;
          r_st_next   <= ST_INIT_1;
          r_st        <= ST_WAIT_I2C;
        end
        ST_INIT_1: begin
          r_i2c_valid <= 1'b1;
          r_i2c_start <= 1'b0;
          r_i2c_stop  <= 1'b0;
          r_i2c_rw    <= 1'b0;
          r_i2c_data  <= ADS_REG_CFG;
          r_st_next   <= ST_INIT_2;
          r_st        <= ST_WAIT_I2C;
        end
        ST_INIT_2: begin
          r_i2c_valid <= 1'b1;
          r_i2c_start <= 1'b0;
          r_i2c_stop  <= 1'b0;
          r_i2c_rw    <= 1'b0;
          r_i2c_data  <= ADS_CFG_MSB;
          r_st_next   <= ST_INIT_3;
          r_st        <= ST_WAIT_I2C;
        end
        ST_INIT_3: begin
          r_i2c_valid <= 1'b1;
          r_i2c_start <= 1'b0;
          r_i2c_stop  <= 1'b1; // STOP
          r_i2c_rw    <= 1'b0;
          r_i2c_data  <= ADS_CFG_LSB;
          r_st_next   <= ST_WAIT;
          r_st        <= ST_WAIT_I2C;
        end

        // ─────────────── WAIT ───────────────
        ST_WAIT: begin
          if (w_sample_tick) r_st <= ST_PTR_0;
        end

        // ─────────────── PTR WRITE ───────────────
        ST_PTR_0: begin
          r_i2c_valid <= 1'b1;
          r_i2c_start <= 1'b1;
          r_i2c_stop  <= 1'b0;
          r_i2c_rw    <= 1'b0;
          r_i2c_data  <= ADS_ADDR_W;
          r_st_next   <= ST_PTR_1;
          r_st        <= ST_WAIT_I2C;
        end
        ST_PTR_1: begin
          r_i2c_valid <= 1'b1;
          r_i2c_start <= 1'b0;
          r_i2c_stop  <= 1'b1; // STOP
          r_i2c_rw    <= 1'b0;
          r_i2c_data  <= ADS_REG_CNV;
          r_st_next   <= ST_DELAY_TBUF;
          r_st        <= ST_WAIT_I2C;
        end

        ST_DELAY_TBUF: begin
          // Delay to satisfy I2C T_BUF (Bus Free Time) before next START
          // ADS1115 requires at least 1.3us in Fast Mode.
          // 128 cycles at 50MHz = 2.56us.
          if (r_delay_cnt < 8'd128) begin
            r_delay_cnt <= r_delay_cnt + 1'b1;
          end else begin
            r_delay_cnt <= '0;
            r_st        <= ST_RD_0;
          end
        end

        // ─────────────── READ ───────────────
        ST_RD_0: begin
          r_i2c_valid <= 1'b1;
          r_i2c_start <= 1'b1;
          r_i2c_stop  <= 1'b0;
          r_i2c_rw    <= 1'b0;
          r_i2c_data  <= ADS_ADDR_R;
          r_st_next   <= ST_RD_MSB;
          r_st        <= ST_WAIT_I2C;
        end
        ST_RD_MSB: begin
          r_i2c_valid <= 1'b1;
          r_i2c_start <= 1'b0;
          r_i2c_stop  <= 1'b0;
          r_i2c_rw    <= 1'b1; // Modo lectura
          r_i2c_data  <= 8'h00;
          r_st_next   <= ST_RD_LSB;
          r_st        <= ST_WAIT_I2C;
        end
        ST_RD_LSB: begin
          r_i2c_valid <= 1'b1;
          r_i2c_start <= 1'b0;
          r_i2c_stop  <= 1'b1; // STOP + NACK
          r_i2c_rw    <= 1'b1;
          r_i2c_data  <= 8'h00;
          r_st_next   <= ST_RD_DONE;
          r_st        <= ST_WAIT_I2C;
        end
        ST_RD_DONE: begin
          r_st <= ST_WAIT;
        end

        // ─────────────── WAIT I2C ───────────────
        ST_WAIT_I2C: begin
          // Borrar valid una vez que el maestro levanta busy
          if (i_i2c_busy) r_i2c_valid <= 1'b0;
          
          // Capturar datos en el ciclo exacto en que termina la recepción de un byte
          if (i_i2c_byte_valid) begin
            if (r_st_next == ST_RD_LSB) begin
              r_msb_latch <= i_i2c_data;
            end else if (r_st_next == ST_RD_DONE) begin
              o_adc_raw <= {r_msb_latch, i_i2c_data};
              o_valid   <= 1'b1;
            end
          end

          // Si el maestro ya no está ocupado y ya bajamos valid, evaluar resultado
          if (!i_i2c_busy && !r_i2c_valid) begin
            // Evaluación de NACK: Si el esclavo NACKea durante una escritura de dirección/registro (i_rw=0)
            if (!r_i2c_rw && i_i2c_ack) begin
              // Abortar secuencia actual si el ADS1115 no responde (NACK)
              if (r_st_next == ST_INIT_1 || r_st_next == ST_INIT_2 || r_st_next == ST_INIT_3)
                r_st <= ST_RESET; // Reintentar INIT completo
              else
                r_st <= ST_WAIT;  // Reintentar lectura en la siguiente ventana
            end else begin
              r_st <= r_st_next;
            end
          end
        end

        default: r_st <= ST_RESET;
      endcase
    end
  end

  assign o_i2c_valid = r_i2c_valid;
  assign o_i2c_start = r_i2c_start;
  assign o_i2c_stop  = r_i2c_stop;
  assign o_i2c_rw    = r_i2c_rw;
  assign o_i2c_data  = r_i2c_data;

endmodule : ads1115_ctrl

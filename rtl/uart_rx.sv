//=============================================================================
// uart_rx.sv — Receptor UART simple 8N1
//=============================================================================

module uart_rx #(
  parameter int CLK_FREQ  = 50_000_000,
  parameter int BAUD_RATE = 115200
)(
  input  logic       i_clk,
  input  logic       i_rst_n,
  input  logic       i_rx,
  output logic [7:0] o_data,
  output logic       o_valid
);

  localparam int CLKS_PER_BIT = CLK_FREQ / BAUD_RATE;
  
  typedef enum logic [2:0] {
    S_IDLE, S_START_WAIT, S_DATA, S_STOP
  } state_t;
  
  state_t r_state;
  logic [15:0] r_clk_count;
  logic [2:0]  r_bit_idx;
  logic [7:0]  r_shift_reg;
  
  // Sincronización de i_rx para evitar metaestabilidad
  logic rx_q1, rx_q2;
  always_ff @(posedge i_clk or negedge i_rst_n) begin
    if (!i_rst_n) begin
      rx_q1 <= 1'b1;
      rx_q2 <= 1'b1;
    end else begin
      rx_q1 <= i_rx;
      rx_q2 <= rx_q1;
    end
  end

  always_ff @(posedge i_clk or negedge i_rst_n) begin
    if (!i_rst_n) begin
      r_state     <= S_IDLE;
      r_clk_count <= '0;
      r_bit_idx   <= '0;
      r_shift_reg <= '0;
      o_data      <= '0;
      o_valid     <= 1'b0;
    end else begin
      o_valid <= 1'b0;
      
      case (r_state)
        S_IDLE: begin
          r_clk_count <= '0;
          if (rx_q2 == 1'b0) begin // Detectado Start bit
            r_state <= S_START_WAIT;
          end
        end
        
        S_START_WAIT: begin
          if (r_clk_count == (CLKS_PER_BIT / 2) - 1) begin
            if (rx_q2 == 1'b0) begin // Confirmar Start bit a la mitad
              r_clk_count <= '0;
              r_bit_idx   <= '0;
              r_state     <= S_DATA;
            end else begin
              r_state <= S_IDLE; // Falso positivo
            end
          end else begin
            r_clk_count <= r_clk_count + 1'b1;
          end
        end
        
        S_DATA: begin
          if (r_clk_count == CLKS_PER_BIT - 1) begin
            r_clk_count <= '0;
            r_shift_reg <= {rx_q2, r_shift_reg[7:1]};
            if (r_bit_idx == 3'd7) begin
              r_state <= S_STOP;
            end else begin
              r_bit_idx <= r_bit_idx + 1'b1;
            end
          end else begin
            r_clk_count <= r_clk_count + 1'b1;
          end
        end
        
        S_STOP: begin
          if (r_clk_count == CLKS_PER_BIT - 1) begin
            o_data  <= r_shift_reg;
            o_valid <= 1'b1;
            r_state <= S_IDLE;
          end else begin
            r_clk_count <= r_clk_count + 1'b1;
          end
        end
        
        default: r_state <= S_IDLE;
      endcase
    end
  end
endmodule

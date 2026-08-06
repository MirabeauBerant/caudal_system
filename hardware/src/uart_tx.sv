module uart_tx #(
    parameter int CLK_FREQ = 50000000,
    parameter int BAUD_RATE = 19200
)(
    input  logic       i_clk,
    input  logic       i_rst_n,
    input  logic [7:0] i_tx_data,
    input  logic       i_tx_start,
    output logic       o_tx_active,
    output logic       o_tx_serial,
    output logic       o_tx_done
);

    localparam int CLKS_PER_BIT = CLK_FREQ / BAUD_RATE;

    typedef enum logic [2:0] {
        IDLE,
        START,
        DATA,
        STOP,
        CLEANUP
    } state_t;

    state_t r_state;
    logic [$clog2(CLKS_PER_BIT)-1:0] r_clk_cnt;
    logic [2:0] r_bit_idx;
    logic [7:0] r_tx_data;
    logic       r_tx_serial;
    logic       r_tx_done;

    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_state      <= IDLE;
            r_clk_cnt    <= '0;
            r_bit_idx    <= '0;
            r_tx_data    <= '0;
            r_tx_serial  <= 1'b1;
            r_tx_done    <= 1'b0;
        end else begin
            r_tx_done <= 1'b0;
            case (r_state)
                IDLE: begin
                    r_tx_serial <= 1'b1;
                    r_clk_cnt   <= '0;
                    r_bit_idx   <= '0;
                    if (i_tx_start) begin
                        r_tx_data <= i_tx_data;
                        r_state   <= START;
                    end
                end

                START: begin
                    r_tx_serial <= 1'b0;
                    if (r_clk_cnt < CLKS_PER_BIT - 1) begin
                        r_clk_cnt <= r_clk_cnt + 1;
                    end else begin
                        r_clk_cnt <= '0;
                        r_state   <= DATA;
                    end
                end

                DATA: begin
                    r_tx_serial <= r_tx_data[r_bit_idx];
                    if (r_clk_cnt < CLKS_PER_BIT - 1) begin
                        r_clk_cnt <= r_clk_cnt + 1;
                    end else begin
                        r_clk_cnt <= '0;
                        if (r_bit_idx < 7) begin
                            r_bit_idx <= r_bit_idx + 1;
                        end else begin
                            r_bit_idx <= '0;
                            r_state   <= STOP;
                        end
                    end
                end

                STOP: begin
                    r_tx_serial <= 1'b1;
                    if (r_clk_cnt < CLKS_PER_BIT - 1) begin
                        r_clk_cnt <= r_clk_cnt + 1;
                    end else begin
                        r_clk_cnt <= '0;
                        r_tx_done <= 1'b1;
                        r_state   <= CLEANUP;
                    end
                end

                CLEANUP: begin
                    r_state <= IDLE;
                end

                default: r_state <= IDLE;
            endcase
        end
    end

    assign o_tx_active = (r_state != IDLE) && (r_state != CLEANUP);
    assign o_tx_serial = r_tx_serial;
    assign o_tx_done   = r_tx_done;

endmodule

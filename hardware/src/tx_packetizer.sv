module tx_packetizer (
    input  logic        i_clk,
    input  logic        i_rst_n,
    input  logic [31:0] i_temp_q16,
    input  logic        i_temp_valid,
    output logic [7:0]  o_tx_data,
    output logic        o_tx_start,
    input  logic        i_tx_done
);

    // CRC-8 Maxim/Dallas polynomial: x^8 + x^5 + x^4 + 1 (0x31)
    function automatic logic [7:0] crc8(logic [7:0] crc, logic [7:0] data);
        logic [7:0] n_crc;
        n_crc = crc ^ data;
        for (int i = 0; i < 8; i++) begin
            if (n_crc[7])
                n_crc = (n_crc << 1) ^ 8'h31;
            else
                n_crc = n_crc << 1;
        end
        return n_crc;
    endfunction

    typedef enum logic [2:0] {
        IDLE,
        SEND_HEADER,
        SEND_D0,
        SEND_D1,
        SEND_D2,
        SEND_D3,
        SEND_CRC,
        WAIT_TX
    } state_t;

    state_t r_state, r_next_state;
    logic [7:0] r_tx_data;
    logic       r_tx_start;
    logic [31:0] r_temp_reg;
    logic [7:0]  r_crc;

    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_state    <= IDLE;
            r_temp_reg <= '0;
            r_crc      <= '0;
        end else begin
            r_state <= r_next_state;
            if (i_temp_valid && (r_state == IDLE || (r_state == SEND_CRC && i_tx_done))) begin
                r_temp_reg <= i_temp_q16;
                r_crc      <= '0; // Reset CRC
            end else if (o_tx_start && i_tx_done) begin
                // Acumular CRC en transiciones de estado
                r_crc <= crc8(r_crc, o_tx_data);
            end
        end
    end

    always_comb begin
        r_next_state = r_state;
        r_tx_data    = 8'h00;
        r_tx_start   = 1'b0;

        case (r_state)
            IDLE: begin
                if (i_temp_valid) begin
                    r_next_state = SEND_HEADER;
                end
            end

            SEND_HEADER: begin
                r_tx_data  = 8'hAA; // Cabecera
                r_tx_start = 1'b1;
                if (i_tx_done) begin
                    r_next_state = SEND_D0;
                end
            end

            SEND_D0: begin
                r_tx_data  = r_temp_reg[7:0];
                r_tx_start = 1'b1;
                if (i_tx_done) begin
                    r_next_state = SEND_D1;
                end
            end

            SEND_D1: begin
                r_tx_data  = r_temp_reg[15:8];
                r_tx_start = 1'b1;
                if (i_tx_done) begin
                    r_next_state = SEND_D2;
                end
            end

            SEND_D2: begin
                r_tx_data  = r_temp_reg[23:16];
                r_tx_start = 1'b1;
                if (i_tx_done) begin
                    r_next_state = SEND_D3;
                end
            end

            SEND_D3: begin
                r_tx_data  = r_temp_reg[31:24];
                r_tx_start = 1'b1;
                if (i_tx_done) begin
                    r_next_state = SEND_CRC;
                end
            end

            SEND_CRC: begin
                r_tx_data  = r_crc;
                r_tx_start = 1'b1;
                if (i_tx_done) begin
                    if (i_temp_valid)
                        r_next_state = SEND_HEADER;
                    else
                        r_next_state = IDLE;
                end
            end

            default: r_next_state = IDLE;
        endcase
    end

    assign o_tx_data  = r_tx_data;
    assign o_tx_start = r_tx_start;

endmodule

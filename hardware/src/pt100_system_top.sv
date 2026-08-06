module pt100_system_top #(
    parameter int CLK_FREQ = 50000000,
    parameter int BAUD_RATE = 19200,
    parameter int ADC_BITS = 10,
    parameter int EMA_ALPHA_SHIFT = 4
)(
    input  logic                  i_clk,
    input  logic                  i_rst_n,
    input  logic                  i_en,
    input  logic [ADC_BITS-1:0]   i_adc_data,
    input  logic                  i_adc_valid,
    output logic                  o_tx_serial,
    output logic                  o_tx_active
);

    logic signed [31:0] w_temp_q16;
    logic               w_temp_valid;
    
    logic [7:0]         w_tx_data;
    logic               w_tx_start;
    logic               w_tx_done;

    pt100_conditioner #(
        .ADC_BITS(ADC_BITS),
        .EMA_ALPHA_SHIFT(EMA_ALPHA_SHIFT)
    ) u_conditioner (
        .i_clk(i_clk),
        .i_rst_n(i_rst_n),
        .i_en(i_en),
        .i_adc_data(i_adc_data),
        .i_adc_valid(i_adc_valid),
        .o_temp_q16(w_temp_q16),
        .o_temp_valid(w_temp_valid)
    );

    tx_packetizer u_packetizer (
        .i_clk(i_clk),
        .i_rst_n(i_rst_n),
        .i_temp_q16(w_temp_q16),
        .i_temp_valid(w_temp_valid),
        .o_tx_data(w_tx_data),
        .o_tx_start(w_tx_start),
        .i_tx_done(w_tx_done)
    );

    uart_tx #(
        .CLK_FREQ(CLK_FREQ),
        .BAUD_RATE(BAUD_RATE)
    ) u_uart_tx (
        .i_clk(i_clk),
        .i_rst_n(i_rst_n),
        .i_tx_data(w_tx_data),
        .i_tx_start(w_tx_start),
        .o_tx_active(o_tx_active),
        .o_tx_serial(o_tx_serial),
        .o_tx_done(w_tx_done)
    );

endmodule

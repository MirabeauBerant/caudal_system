module pt100_conditioner #(
    parameter int ADC_BITS = 10,
    parameter int EMA_ALPHA_SHIFT = 4 // Equivalente a Q ~ 0.05
)(
    input  logic                   i_clk,
    input  logic                   i_rst_n,
    input  logic                   i_en,
    input  logic [ADC_BITS-1:0]    i_adc_data,
    input  logic                   i_adc_valid,
    output logic signed [31:0]     o_temp_q16, // Formato Q16.16
    output logic                   o_temp_valid
);

    // K_adc = 5.0 / 1023 = 0.0048875855
    // Ecuacion PT100: T = (V - 0.54) * 100 / 2.55 = V * 39.215686 - 21.17647
    // V = adc_val * K_adc - 0.144
    // T = (adc_val * K_adc - 0.684) * 39.215686 = adc_val * 0.19167 - 26.8235
    // Multiplicador Q16: 0.19167 * 2^16 = 12561
    // Offset Q16: 26.8235 * 2^16 = 1757917

    localparam signed [31:0] MULT   = 32'd12561;
    localparam signed [31:0] OFFSET = 32'd1757917;

    logic signed [31:0] temp_inst_q16;
    logic signed [31:0] mult_res;

    // Etapa 1: Ecuacion lineal
    always_comb begin
        mult_res = signed'({1'b0, i_adc_data}) * MULT;
        if (mult_res >= OFFSET) begin
            temp_inst_q16 = mult_res - OFFSET;
        end else begin
            temp_inst_q16 = '0;
        end
    end

    // Etapa 2: Filtro EMA hardware (reemplazo de Kalman)
    logic signed [31:0] r_ema;
    logic               r_valid;

    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_ema <= '0;
            r_valid <= 1'b0;
        end else if (i_en) begin
            if (i_adc_valid) begin
                // y[n] = y[n-1] + (x[n] - y[n-1]) >>> alpha
                r_ema <= r_ema + ((temp_inst_q16 - r_ema) >>> EMA_ALPHA_SHIFT);
                r_valid <= 1'b1;
            end else begin
                r_valid <= 1'b0;
            end
        end
    end

    assign o_temp_q16 = r_ema;
    assign o_temp_valid = r_valid;

endmodule

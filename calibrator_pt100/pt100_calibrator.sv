// Modulo calibración Pt100 con filtro EMA
// Target: Intel MAX 10 FPGA
// Estándar: Metrología Q2 (soporta corrección dinámica)

module pt100_calibrator #(
    parameter int WIDTH = 16,
    parameter int ALPHA_SHIFT = 4  // Factor EMA alpha = 1 / 2^4
) (
    input  logic             clk,
    input  logic             rst_n,
    input  logic             valid_in,
    input  logic signed [WIDTH-1:0] adc_raw_in,
    
    // Parámetros calibración (interfaz desde pasarela IoT ESP32)
    input  logic signed [WIDTH-1:0] cal_offset,
    input  logic signed [WIDTH-1:0] cal_gain, // Punto fijo Q4.12
    
    output logic signed [WIDTH-1:0] temp_out,
    output logic             valid_out
);

    logic signed [WIDTH-1:0] ema_val;
    logic signed [WIDTH*2-1:0] mult_res;
    
    // Filtro EMA: y[n] = y[n-1] + (x[n] - y[n-1]) * alpha
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ema_val <= '0;
            valid_out <= 1'b0;
            temp_out <= '0;
        end else if (valid_in) begin
            // Filtrado ruido térmico/ADC (desplazamiento aritmético)
            ema_val <= ema_val + ((adc_raw_in - ema_val) >>> ALPHA_SHIFT);
            
            // Corrección metrológica lineal: y = m*x + b
            mult_res <= ema_val * cal_gain; 
            
            // Ajuste punto fijo Q4.12 y offset
            temp_out <= (mult_res >>> 12) + cal_offset; 
            valid_out <= 1'b1;
        end else begin
            valid_out <= 1'b0;
        end
    end

endmodule

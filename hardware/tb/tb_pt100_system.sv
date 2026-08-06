`timescale 1ns/1ps

module tb_pt100_system;

    logic        clk;
    logic        rst_n;
    logic        en;
    logic [9:0]  adc_data;
    logic        adc_valid;
    logic        tx_serial;
    logic        tx_active;

    // Instanciar top de prueba
    pt100_system_top #(
        .CLK_FREQ(50000000), // 50 MHz
        .BAUD_RATE(1152000),  // Elevado para acelerar simulación
        .ADC_BITS(10),
        .EMA_ALPHA_SHIFT(4)
    ) uut (
        .i_clk(clk),
        .i_rst_n(rst_n),
        .i_en(en),
        .i_adc_data(adc_data),
        .i_adc_valid(adc_valid),
        .o_tx_serial(tx_serial),
        .o_tx_active(tx_active)
    );

    // Generador de Clock (50MHz -> T=20ns)
    always #10 clk = ~clk;

    initial begin
        clk = 0;
        rst_n = 0;
        en = 0;
        adc_data = '0;
        adc_valid = 0;

        #100;
        rst_n = 1;
        en = 1;
        #40;

        // Caso 1: Enviar valor ADC 800 (Aprox 3.91V)
        // Voltaje corregido: 3.91 - 0.144 = 3.766V
        // T = (3.766 - 0.54) * 100 / 2.55 = 126.5 °C
        // Q16.16 esperado: 126.5 * 65536 = 8290304 (0x007E8000)
        adc_data = 10'd800;
        adc_valid = 1;
        #20;
        adc_valid = 0;

        // Esperar que termine de transmitir
        @(negedge tx_active);
        #500;

        // Caso 2: Enviar valor ADC 150 (Aprox 0.73V -> Bajo el offset de 0.684V total)
        // Debería arrojar 0 °C por saturación
        adc_data = 10'd150;
        adc_valid = 1;
        #20;
        adc_valid = 0;

        @(negedge tx_active);
        #1000;
        $finish;
    end

endmodule

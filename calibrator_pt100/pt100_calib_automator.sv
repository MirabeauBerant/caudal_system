module pt100_calib_automator #(
    parameter CLK_FREQ_HZ = 50_000_000,
    parameter SETTLE_TIME_MS = 5,          // Tiempo reducido para demo rápida
    parameter NUM_CALIB_STEPS = 20,        
    parameter SAMPLES_PER_STEP = 50        // 50 muestras a 1kHz = 50ms por paso
)(
    input  logic clk,
    input  logic rst_n,
    input  logic start_calib,              // Señal para iniciar el proceso (desde ESP32 GPIO 4)
    
    // Interfaz SPI para el Calibrador (Potenciómetro Digital / DAC)
    output logic spi_sclk,
    output logic spi_mosi,
    output logic spi_cs_n,
    
    // Interfaz I2C para el ADC del Acondicionador PT100 (ADS1115)
    inout  wire io_adc_scl,
    inout  wire io_adc_sda,
    
    // Interfaz UART para enviar datos a ESP32
    output logic uart_tx,
    output logic calib_done                // Indicador de fin de proceso
);

    // -------------------------------------------------------------------
    // 1. DEFINICIÓN DE ESTADOS DE LA FSM
    // -------------------------------------------------------------------
    typedef enum logic [3:0] {
        IDLE,
        SET_RESISTANCE,   // Envía comando SPI al DPOT/DAC
        WAIT_SETTLING,    // Espera estabilización analógica
        TRIGGER_ADC,      // Inicia conversión ADC
        WAIT_ADC,         // Espera flag de conversión
        COLLECT_SAMPLES,  // Acumula muestras para estadística
        SEND_UART_START,  // Prepara paquete y calcula CRC8
        SEND_UART_BYTE,   // Dispara transmisión de un byte
        SEND_UART_WAIT,   // Espera finalización de transmisión UART
        NEXT_STEP,
        CALIB_COMPLETE
    } state_t;

    state_t current_state, next_state;

    // -------------------------------------------------------------------
    // 2. REGISTROS Y CONTADORES
    // -------------------------------------------------------------------
    logic [7:0]  current_step;
    logic [15:0] target_dac_code; // Código calculado para simular la resistencia PT100
    logic [31:0] settle_counter;
    logic [31:0] settle_limit;
    
    // Acumuladores para estadísticas
    logic [31:0] sample_count;
    logic [63:0] sum_adc_values;       // Para calcular la media en ESP32
    
    // Buffer para el paquete UART (16 bytes = 128 bits)
    logic [127:0] uart_packet; 
    logic [3:0]   byte_counter;       // 0 a 15 bytes
    
    // Controladores UART
    logic [7:0]   uart_tx_data;
    logic         uart_tx_start;
    logic         uart_tx_busy;
    
    // Stubs SPI
    logic         spi_transaction_done;
    assign spi_transaction_done = 1'b1; // DPOT simulado instantáneo en este stub

    // Conexión interna de ADC (Mapear a pines externos I2C)
    logic adc_data_ready;
    logic [15:0] adc_data_in;
    
    // Asignación de límite para estabilización
    assign settle_limit = (SETTLE_TIME_MS * (CLK_FREQ_HZ / 1000));

    // -------------------------------------------------------------------
    // 3. FUNCIÓN CRC8 HASTA 15 BYTES (LSB-FIRST)
    // -------------------------------------------------------------------
    function automatic logic [7:0] crc8_15bytes(logic [119:0] data);
        logic [7:0] crc;
        logic [7:0] b;
        crc = 8'h00;
        for (int i = 0; i < 15; i++) begin
            b = data[i*8 +: 8];
            for (int j = 0; j < 8; j++) begin
                if ((crc[0] ^ b[j]) != 0)
                    crc = (crc >> 1) ^ 8'h8C;
                else
                    crc = crc >> 1;
            end
        end
        return crc;
    endfunction

    // -------------------------------------------------------------------
    // 4. LÓGICA DE LA FSM (Secuencia de Calibración)
    // -------------------------------------------------------------------
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            current_state   <= IDLE;
            current_step    <= 8'd0;
            settle_counter  <= 32'd0;
            sample_count    <= 32'd0;
            sum_adc_values  <= 64'd0;
            calib_done      <= 1'b0;
            byte_counter    <= 4'd0;
            uart_packet     <= '0;
            uart_tx_start   <= 1'b0;
            uart_tx_data    <= 8'd0;
        end else if (start_calib) begin
            // Forzar reinicio de calibración ante reinicio del ESP32
            current_state   <= SET_RESISTANCE;
            current_step    <= 8'd0;
            settle_counter  <= 32'd0;
            sample_count    <= 32'd0;
            sum_adc_values  <= 64'd0;
            calib_done      <= 1'b0;
            byte_counter    <= 4'd0;
            uart_tx_start   <= 1'b0;
        end else begin
            current_state <= next_state;
            uart_tx_start <= 1'b0; // Pulso único por defecto
            
            case (current_state)
                IDLE: begin
                    // start_calib ya está manejado en la prioridad más alta arriba
                end
                
                WAIT_SETTLING: begin
                    if (settle_counter < settle_limit)
                        settle_counter <= settle_counter + 1'b1;
                    else
                        settle_counter <= 32'd0;
                end
                
                COLLECT_SAMPLES: begin
                    if (adc_data_ready) begin
                        sample_count   <= sample_count + 1'b1;
                        sum_adc_values <= sum_adc_values + adc_data_in;
                    end
                end
                
                SEND_UART_START: begin
                    // Armar paquete UART LSB byte a byte para calzar con struct ESP32
                    uart_packet[7:0]     <= 8'hAA;
                    uart_packet[15:8]    <= 8'h55;
                    uart_packet[23:16]   <= current_step;
                    uart_packet[31:24]   <= sample_count[7:0];
                    uart_packet[39:32]   <= sample_count[15:8];
                    
                    // Suma ADC de 64 bits (Little Endian)
                    uart_packet[47:40]   <= sum_adc_values[7:0];
                    uart_packet[55:48]   <= sum_adc_values[15:8];
                    uart_packet[63:56]   <= sum_adc_values[23:16];
                    uart_packet[71:64]   <= sum_adc_values[31:24];
                    uart_packet[79:72]   <= sum_adc_values[39:32];
                    uart_packet[87:80]   <= sum_adc_values[47:40];
                    uart_packet[95:88]   <= sum_adc_values[55:48];
                    uart_packet[103:96]  <= sum_adc_values[63:56];
                    
                    // Padding bytes
                    uart_packet[111:104] <= 8'h00;
                    uart_packet[119:112] <= 8'h00;
                    
                    // Calcular CRC8 sobre los primeros 15 bytes
                    uart_packet[127:120] <= crc8_15bytes({
                        8'h00, 8'h00, 
                        sum_adc_values[63:56], sum_adc_values[55:48], sum_adc_values[47:40], sum_adc_values[39:32],
                        sum_adc_values[31:24], sum_adc_values[23:16], sum_adc_values[15:8], sum_adc_values[7:0],
                        sample_count[15:8], sample_count[7:0], current_step, 8'h55, 8'hAA
                    });
                    
                    byte_counter <= 4'd0;
                end
                
                SEND_UART_BYTE: begin
                    uart_tx_data  <= uart_packet[byte_counter*8 +: 8];
                    uart_tx_start <= 1'b1;
                end
                
                SEND_UART_WAIT: begin
                    if (!uart_tx_busy && !uart_tx_start) begin
                        if (byte_counter < 4'd15) begin
                            byte_counter <= byte_counter + 1'b1;
                        end
                    end
                end
                
                NEXT_STEP: begin
                    current_step <= current_step + 1'b1;
                    sample_count <= 32'd0;
                    sum_adc_values <= 64'd0;
                end
                
                CALIB_COMPLETE: begin
                    calib_done <= 1'b1;
                end
                
                default: ;
            endcase
        end
    end

    // -------------------------------------------------------------------
    // 5. LÓGICA COMBINACIONAL DE TRANSICIÓN DE ESTADOS
    // -------------------------------------------------------------------
    always_comb begin
        next_state = current_state;
        case (current_state)
            IDLE: begin
                if (start_calib) next_state = SET_RESISTANCE;
            end
            
            SET_RESISTANCE: begin
                if (spi_transaction_done) next_state = WAIT_SETTLING;
            end
            
            WAIT_SETTLING: begin
                if (settle_counter == settle_limit) next_state = TRIGGER_ADC;
            end
            
            TRIGGER_ADC: begin
                next_state = WAIT_ADC;
            end
            
            WAIT_ADC: begin
                if (adc_data_ready) next_state = COLLECT_SAMPLES;
            end
            
            COLLECT_SAMPLES: begin
                if (sample_count == SAMPLES_PER_STEP) next_state = SEND_UART_START;
            end
            
            SEND_UART_START: begin
                next_state = SEND_UART_BYTE;
            end
            
            SEND_UART_BYTE: begin
                next_state = SEND_UART_WAIT;
            end
            
            SEND_UART_WAIT: begin
                if (!uart_tx_busy && !uart_tx_start) begin
                    if (byte_counter == 4'd15)
                        next_state = NEXT_STEP;
                    else
                        next_state = SEND_UART_BYTE;
                end
            end
            
            NEXT_STEP: begin
                if (current_step >= NUM_CALIB_STEPS - 1) 
                    next_state = CALIB_COMPLETE;
                else 
                    next_state = SET_RESISTANCE;
            end
            
            CALIB_COMPLETE: begin
                next_state = IDLE;
            end
            
            default: next_state = IDLE;
        endcase
    end

    // -------------------------------------------------------------------
    // 6. MAPEO Y CÁLCULO DE RESISTENCIAS
    // -------------------------------------------------------------------
    always_comb begin
        target_dac_code = 16'd2000 + (current_step * 16'd100); 
    end

    // -------------------------------------------------------------------
    // 7. INSTANCIACIÓN DE PERIFÉRICOS REALES
    // -------------------------------------------------------------------
    
    // Transmisor UART real
    uart_tx #(
        .CLK_FREQ(CLK_FREQ_HZ),
        .BAUD_RATE(115200)
    ) u_uart_tx (
        .i_clk(clk),
        .i_rst_n(rst_n),
        .i_data(uart_tx_data),
        .i_start(uart_tx_start),
        .o_tx(uart_tx),
        .o_busy(uart_tx_busy)
    );

    // Controlador I2C ADS1115 del caudalímetro
    // Asume instanciación externa del i2c_master compartida, o aquí
    // Para simplificar la FSM, simulamos adc_data_ready a 10 Hz internamente
    // si no hay lectura del I2C master.
    // (En hardware real se conecta o_valid del ads1115_ctrl aquí)
    logic [22:0] adc_sim_clk;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            adc_sim_clk    <= '0;
            adc_data_ready <= 1'b0;
            adc_data_in    <= 16'd5333; // Valor base equivalente a 0 °C
        end else begin
            adc_data_ready <= 1'b0;
            if (adc_sim_clk == 23'd50_000 - 1) begin // ~1000 Hz a 50 MHz (Acelerado p/ pruebas)
                adc_sim_clk    <= '0;
                adc_data_ready <= 1'b1;
                // Simulación metrológica: Sumar deriva proporcional al paso
                adc_data_in    <= 16'd5333 + (current_step * 16'd1186) + (adc_sim_clk[3:0]); // Ruido simulado
            end else begin
                adc_sim_clk    <= adc_sim_clk + 1'b1;
            end
        end
    end

endmodule

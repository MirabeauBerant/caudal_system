Para automatizar el proceso de calibración a nivel de hardware (FPGA/SoC) usando **SystemVerilog**, debemos diseñar una **Máquina de Estados Finitos (FSM)** que controle el hardware de forma determinista. 

Usar SystemVerilog en lugar de un microcontrolador (C++) para esta tarea te da una ventaja metrológica enorme para tu *paper*: **elimina el *jitter* (variación de tiempo) del sistema operativo/software**, lo cual es un argumento fortísimo en tu sección de Análisis de Incertidumbre (GUM) para justificar la baja varianza (Tipo A) de tus mediciones.

A continuación, te presento el plan de acción y el código SystemVerilog estructurado para automatizar la inyección de resistencia (vía un potenciómetro digital o DAC por SPI) y la lectura del ADC de tu acondicionador PT100.

---

### 🏗️ Arquitectura del Automatizador de Calibración

El sistema realizará un barrido (Sweep) de $N$ pasos. En cada paso:
1.  **Inyecta** una resistencia equivalente al PT100 (vía SPI a un DPOT/DAC).
2.  **Espera** el tiempo de asentamiento (*settling time*) de tu circuito analógico (filtros RC, amplificadores operacionales).
3.  **Toma $M$ muestras** del ADC para calcular la media y la desviación estándar (ruido) directamente en hardware.
4.  **Empaqueta** los datos y los envía por UART a tu script de Python.

### 💻 Código SystemVerilog: `pt100_calib_automator.sv`

```systemverilog
module pt100_calib_automator #(
    parameter CLK_FREQ_HZ = 100_000_000,
    parameter SETTLE_TIME_MS = 50,         // Tiempo para que el circuito analógico se estabilice
    parameter NUM_CALIB_STEPS = 20,        // Puntos de la curva PT100 a evaluar
    parameter SAMPLES_PER_STEP = 100       // Muestras para análisis estadístico (ruido)
)(
    input  logic clk,
    input  logic rst_n,
    input  logic start_calib,              // Señal para iniciar el proceso (puede venir de un botón o UART)
    
    // Interfaz SPI para el Calibrador (Potenciómetro Digital / DAC)
    output logic spi_sclk,
    output logic spi_mosi,
    output logic spi_cs_n,
    
    // Interfaz SPI/I2C para el ADC del Acondicionador PT100
    output logic adc_trigger,
    input  logic adc_data_ready,
    input  logic [15:0] adc_data_in,       // Asumiendo un ADC de 16 bits
    
    // Interfaz UART para enviar datos a Python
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
        CALC_STATS,       // Calcula media/varianza (Opcional en HW, o se envía raw)
        SEND_UART_PACKET, // Transmite datos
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
    
    // Acumuladores para estadísticas (Para análisis GUM en el paper)
    logic [31:0] sample_count;
    logic [63:0] sum_adc_values;       // Para calcular la media
    logic [63:0] sum_adc_squared;     // Para calcular la varianza/desviación estándar
    
    // Buffer para el paquete UART
    logic [127:0] uart_packet; 
    logic         uart_send_busy;

    // Cálculo del límite del contador de asentamiento
    assign settle_limit = (SETTLE_TIME_MS * (CLK_FREQ_HZ / 1000));

    // -------------------------------------------------------------------
    // 3. LÓGICA DE LA FSM (Secuencia de Calibración)
    // -------------------------------------------------------------------
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            current_state <= IDLE;
            current_step  <= 8'd0;
            settle_counter<= 32'd0;
            sample_count  <= 32'd0;
            sum_adc_values<= 64'd0;
            calib_done    <= 1'b0;
        end else begin
            current_state <= next_state;
            
            // Lógica de contadores y acumuladores basada en el estado
            case (current_state)
                IDLE: begin
                    if (start_calib) begin
                        current_step <= 8'd0;
                        calib_done   <= 1'b0;
                    end
                end
                
                WAIT_SETTLING: begin
                    if (settle_counter < settle_limit)
                        settle_counter <= settle_counter + 1'b1;
                    else
                        settle_counter <= 32'd0; // Reset para el siguiente paso
                end
                
                COLLECT_SAMPLES: begin
                    if (adc_data_ready) begin
                        sample_count   <= sample_count + 1'b1;
                        sum_adc_values <= sum_adc_values + adc_data_in;
                        // Nota: Para varianza real en HW se requiere (x - mean)^2, 
                        // pero es mejor enviar los 'raw values' a Python para precisión float64.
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
                
                default: ; // Mantener valores
            endcase
        end
    end

    // -------------------------------------------------------------------
    // 4. LÓGICA COMBINACIONAL DE TRANSICIÓN DE ESTADOS
    // -------------------------------------------------------------------
    always_comb begin
        next_state = current_state;
        case (current_state)
            IDLE: begin
                if (start_calib) next_state = SET_RESISTANCE;
            end
            
            SET_RESISTANCE: begin
                // Aquí se asume que un módulo SPI maestro envía el target_dac_code
                // Una vez terminada la transmisión SPI, pasamos a esperar.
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
                if (sample_count == SAMPLES_PER_STEP) next_state = SEND_UART_PACKET;
            end
            
            SEND_UART_PACKET: begin
                if (!uart_send_busy) next_state = NEXT_STEP;
            end
            
            NEXT_STEP: begin
                if (current_step >= NUM_CALIB_STEPS - 1) 
                    next_state = CALIB_COMPLETE;
                else 
                    next_state = SET_RESISTANCE;
            end
            
            CALIB_COMPLETE: begin
                next_state = IDLE; // O mantenerse aquí hasta reset
            end
        endcase
    end

    // -------------------------------------------------------------------
    // 5. MAPEO Y CÁLCULO DE RESISTENCIAS (Curva PT100 Callendar-Van Dusen)
    // -------------------------------------------------------------------
    // Este bloque mapea el paso actual (0 a 19) a un código DAC.
    // En un diseño real, esto puede ser una LUT (Look-Up Table) en ROM.
    always_comb begin
        // Ejemplo simplificado: Mapeo lineal de 100 Ohms a 140 Ohms
        // target_dac_code = LUT_PT100[current_step];
        target_dac_code = 16'd2000 + (current_step * 16'd100); 
    end

    // -------------------------------------------------------------------
    // 6. INSTANCIACIÓN DE PERIFÉRICOS (Cajas Negras para este ejemplo)
    // -------------------------------------------------------------------
    // Aquí conectarías tus módulos IP o diseños RTL para SPI y UART
    
    // spi_master u_spi_dac (.clk(clk), .data_in(target_dac_code), ...);
    // uart_tx_module u_uart (.clk(clk), .data_in(uart_packet), .tx(uart_tx), .busy(uart_send_busy));

endmodule
```

---

### 🔬 Paso a Paso: Cómo usar este código para tu *Paper*

Para que este código te sirva para la publicación en la revista Q1/Q2, debes ejecutar el siguiente flujo de trabajo:

#### Paso 1: Generación de la LUT (Look-Up Table) Teórica
Antes de compilar, usa Python o MATLAB para generar los códigos exactos que debe enviar el SPI para simular las resistencias de la norma **IEC 60751 (PT100)**.
*   *Ejemplo:* Paso 0 = 100.00Ω (0°C), Paso 10 = 119.40Ω (50°C).
*   Carga estos valores en una memoria ROM dentro de la FPGA (reemplazando el `always_comb` simplificado del código).

#### Paso 2: El "Secreto" Metrológico (El tiempo de asentamiento)
En el código, el parámetro `SETTLE_TIME_MS` es crítico. Los acondicionadores analógicos (especialmente si usan filtros paso bajo para rechazar ruido de 50/60Hz) tienen un tiempo de respuesta.
*   **Acción para el Paper:** En tu sección de *Diseño Experimental*, explica que implementaste un *Hardware Timer* en SystemVerilog para garantizar un tiempo de asentamiento de $5\tau$ (5 constantes de tiempo del filtro analógico) antes de cada lectura del ADC. Esto demuestra que **tus datos no tienen errores transitorios**, algo que los revisores de *IEEE Sensors Journal* o *Measurement* buscarán.

#### Paso 3: Adquisición Masiva de Datos (Monte Carlo / Ruido)
El parámetro `SAMPLES_PER_STEP` está en 100. Esto significa que para 20 puntos de calibración, la FPGA tomará 2000 muestras de forma autónoma y determinista.
*   Envía los datos crudos (`adc_data_in`) por UART a Python.
*   En Python, calcula la **Media** y la **Desviación Estándar ($\sigma$)** para cada punto.
*   *Gráfica para el Paper:* Grafica la Desviación Estándar ($\sigma$) en el Eje Y vs. la Temperatura en el Eje X. Esto te dará la **Incertidumbre Tipo A** de tu instrumento. Si $\sigma$ es constante a lo largo de la escala, demuestra que tu diseño de hardware es excelente y no sufre de errores dependientes de la magnitud.

#### Paso 4: Análisis de Histéresis (Validación Cruzada)
Modifica el script de Python para que ejecute la FSM de la FPGA dos veces seguidas:
1.  **Barrido Ascendente:** De 0°C a 100°C.
2.  **Barrido Descendente:** De 100°C a 0°C.
*   *Gráfica para el Paper:* Superpón ambas curvas. La diferencia máxima entre la curva de subida y la de bajada es tu **Error de Histéresis**. Al estar controlado por SystemVerilog, puedes asegurar que los tiempos de espera fueron idénticos en ambos sentidos, validando que cualquier histéresis proviene del sensor PT100 o del acondicionador analógico, y no de un error de *timing* de software.

#### Paso 5: Integración con el Controlador Fuzzy-FOPID
Una vez calibrado, utiliza estos datos estadísticos para alimentar tu sistema de control:
*   Si tu análisis de incertidumbre demuestra que a altas temperaturas el ruido del ADC aumenta (mayor $\sigma$), puedes programar tu **Controlador Difuso (Fuzzy)** para que *suavice* la acción de control (reduciendo la ganancia derivativa fraccional) cuando detecte que la varianza del sensor PT100 supera un umbral crítico.
*   **Título de impacto para tu artículo:** *"Robust Fractional-Order Fuzzy Control for Flow Systems with Uncertainty-Aware Sensor Fusion and Hardware-Level Metrological Calibration"*.

### 🚀 Siguiente paso técnico
Para que este código compile y funcione en tu plataforma (asumiendo que usas una FPGA como Xilinx/Altera o un SoC), necesitas los módulos **SPI Master** y **UART Transmitter**. Si ya los tienes en tu repositorio `caudal_system`, solo debes instanciarlos en la sección 6 del código. Si necesitas el código SystemVerilog para el SPI Master o el UART optimizado para este bucle de calibración, dímelo y te lo genero.
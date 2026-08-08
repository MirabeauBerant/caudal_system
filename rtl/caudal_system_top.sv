//=============================================================================
// caudal_system_top.sv — Top-Level del Sistema Caudalímetro Difuso
//
// Proyecto : Caudalímetro Difuso Embebido en FPGA
// Curso    : Sistemas Electrónicos (EL215BLI) — UNSAAC
// Target   : Intel MAX 10 (10M08SCE144C8G) · 50 MHz
//
// Descripción:
//   Módulo top-level que integra todo el pipeline de control y metrología.
//   Integra la lectura de caudal, lectura de temperatura, y el lazo cerrado de
//   control FOPID con auto-sintonía difusa (Fuzzy Takagi-Sugeno):
//
//      ┌────────────┐   ┌────────────┐   ┌────────────┐   ┌────────────────┐
//      │ PT100      │──>│ PT100      │──>│ Filtro de  │──>│ Fuzzy          │
//      │ (ADS1115)  │   │ Linearizer │   │ Kalman     │   │ Supervisor     │
//      └────────────┘   └────────────┘   └────────────┘   └───────┬────────┘
//                                                                 │ dKp,dKi,dKd
//      ┌────────────┐   ┌────────────┐   ┌────────────┐           ↓
//      │ YF-S201    │──>│ Freq       │──>│ EMA        │──>┌────────────┐     ┌───────────┐
//      │ Pulse Det. │   │ Counter    │   │ Filter     │   │ FOPID      │────>│ PWM Gen.  │──> Electroválvula
//      └────────────┘   └────────────┘   └──────┬─────┘   │ Core       │     └───────────┘
//                                               │         └────────────┘
//                                               ↓               ↑ Error
//                                        ┌────────────┐         │
//                                        │ Auto Cal.  │─────────┘
//                                        └──────┬─────┘
//                                               ↓ Display + UART (Tx a ESP32) + LEDs
//
//   Pipeline total (Actualizado):
//     Adquisición: Freq Counter (Caudal YF-S201) + ADC I2C (Transmisor Temperatura PT100 vía ADS1115)
//     Acondic.   : Linealizador Digital PT100 (Compensación Callendar-Van Dusen)
//     Filtrado   : Filtro EMA (Caudal, suavizado digital) + Filtro de Kalman (Temperatura, rechazo ruido gaussiano)
//     Control    : Auto_Cal → FOPID Core fraccionario ← Supervisor Difuso Takagi-Sugeno → PWM Gen → Válvula
//
// Interfaces externas:
//   - i_clk_50mhz    : Oscilador de 50 MHz de la placa
//   - i_rst_n        : Reset activo bajo (botón)
//   - i_sensor       : Entrada del sensor YF-S201 (post-conversor nivel)
//   - i_sw           : 4 slide switches para configuración de setpoint
//   - o_seg          : Segmentos del display 7-seg (A..G, DP)
//   - o_dig          : Habilitación de dígitos del display (4)
//   - o_uart_tx      : Línea serial hacia ESP32 (pasarela IoT)
//   - o_valve_pwm    : Salida PWM hacia la electroválvula (servomotor)
//   - io_adc_scl     : Reloj I2C hacia ADS1115 (transmisor de temperatura)
//   - io_adc_sda     : Datos I2C hacia ADS1115 (transmisor de temperatura)
//
// Board: FPGA Init (4 SW, 4-digit 7-seg)
// Recursos estimados totales: ~1600 LUTs, ~600 FFs, 12 DSPs (≤20% MAX 10 08K)
//=============================================================================

import fuzzy_pkg::*;                      // Importar constantes globales del controlador difuso
import fopid_pkg::*;                      // Importar constantes globales del FOPID

module caudal_system_top #(
  parameter int unsigned CLK_FREQ       = 50_000_000,
  parameter int unsigned DEBOUNCE_TICKS = 50_000,
  parameter int unsigned EMA_SHIFT      = 3,
  parameter int unsigned TEMP_SAMPLE_HZ = 10,
  parameter int unsigned I2C_SCL_FREQ   = 100_000
)(
  // ══════════════════════════════════════════════════════════════════════
  //  INTERFAZ EXTERNA — Puertos físicos conectados a pines del FPGA
  // ══════════════════════════════════════════════════════════════════════
  input  logic        i_clk_50mhz,       // PIN_26:  Oscilador de 50 MHz de la placa FPGA Init
  input  logic        i_rst_n,           // PIN_120: Reset activo bajo (GPIO externo del header)

  // ── Sensor de efecto Hall ──
  input  logic        i_sensor,          // PIN_119: Señal del YF-S201 (post level-shifter 5V→3.3V)

  // ── Panel de configuración ──
  input  logic [3:0]  i_sw,             // PIN_74..77: 4 slide switches para seleccionar setpoint

  // ── Display 7 segmentos multiplexado ──
  output logic [7:0]  o_seg,            // PIN_85,91,88,81,79,87,90: Segmentos {dp,g,f,e,d,c,b,a}
  output logic [3:0]  o_dig,            // PIN_78,84,89,92: Habilitación de dígitos (activo bajo)

  // ── Pasarela de comunicación IoT ──
  output logic        o_uart_tx,        // PIN_118: Línea serial UART TX hacia ESP32 (115200-8N1)
  input  logic        i_uart_rx,        // PIN_121: Línea serial UART RX desde ESP32
  output logic        o_valve_pwm,      // PIN_114: Salida PWM hacia la electroválvula

  // ── Transmisor de temperatura PT100 (ADS1115 vía I2C) ──
  inout  wire         io_adc_scl,       // PIN_27: SCL del ADS1115 (open-drain, pull-up 4.7kΩ ext)
  inout  wire         io_adc_sda        // PIN_28: SDA del ADS1115 (open-drain, pull-up 4.7kΩ ext)
);

  // ═══════════════════════════════════════════════════════════════════════
  //  SEÑALES INTERNAS — Interconexión entre módulos del pipeline
  // ═══════════════════════════════════════════════════════════════════════

  // -- Clock divider: genera la base de tiempo de 1 segundo --
  logic w_tick_1hz;                       // Pulso de 1 ciclo cada segundo (ventana de conteo)

  // -- Pulse detector: limpia la señal cruda del sensor --
  logic w_pulse;                          // Pulso limpio: 1 ciclo por flanco ascendente detectado

  // -- Frequency counter: mide pulsos por segundo --
  logic [15:0]          w_freq;           // Frecuencia cruda del sensor (pulsos/s, unsigned 16-bit)
  logic signed [15:0]   w_deriv_raw;      // Derivada cruda: freq_actual − freq_anterior (signed)
  logic                 w_freq_valid;     // Strobe: indica nueva medición de frecuencia disponible

  // -- Filtros EMA: suavizan frecuencia y derivada --
  logic [15:0]          w_freq_filtered;  // Frecuencia suavizada por el filtro EMA (sin ruido)
  logic                 w_freq_filt_valid;// Strobe: frecuencia filtrada lista
  logic [15:0]          w_deriv_filtered; // Derivada suavizada por el filtro EMA
  logic                 w_deriv_filt_valid;// Strobe: derivada filtrada lista

  // -- Auto calibrator → Fuzzy controller (lazo de realimentación) --
  logic signed [INPUT_WIDTH-1:0]  w_error;     // Error: setpoint − caudal_medido (entrada al fuzzy)
  logic signed [INPUT_WIDTH-1:0]  w_deriv_fb;  // Derivada filtrada (entrada al fuzzy)
  logic                           w_cal_valid; // Strobe: error y derivada listos para el fuzzy

  // -- Fuzzy supervisor: sintonización de ganancias --
  logic signed [OUTPUT_WIDTH-1:0] w_delta_kp;
  logic signed [OUTPUT_WIDTH-1:0] w_delta_ki;
  logic signed [OUTPUT_WIDTH-1:0] w_delta_kd;
  logic                           w_fuzzy_valid;

  // -- FOPID core: acción de control --
  logic signed [15:0] w_fopid_control;
  logic signed [15:0] w_kp_eff;
  logic signed [15:0] w_ki_eff;
  logic signed [15:0] w_kd_eff;
  logic               w_fopid_done;

  // -- PWM input --
  logic [15:0] w_pwm_input;

  // -- Auto calibrator: salidas finales del sistema --
  logic [15:0]  w_flow_raw;              // Caudal bruto sin corrección (Q8.8 L/min)
  logic [15:0]  w_flow_cal;              // Caudal calibrado con corrección difusa (Q8.8 L/min)
  logic         w_status_ok;             // Flag: operación normal
  logic         w_status_warn;           // Flag: advertencia (burbuja, error alto)
  logic         w_status_alert;          // Flag: alerta (fuga, atasco)

  // ── Subsistema de temperatura PT100 + ADS1115 + Kalman (declaraciones) ──
  logic signed [15:0] w_adc_raw;         // Código ADC crudo ADS1115 (signed Q16.0)
  logic               w_adc_valid;       // Strobe: nueva muestra del ADS1115
  logic signed [15:0] w_temp_linear;     // Temperatura linealizada Q8.8 (°C × 256)
  logic               w_temp_lin_valid;  // Strobe: temperatura linealizada lista
  logic signed [15:0] w_temp_kalman;     // Temperatura filtrada Q8.8 (salida al UART)
  logic               w_temp_kal_valid;  // Strobe: temperatura Kalman lista

  // ── Bus I2C interno (ads1115_ctrl → i2c_master) ──
  logic        w_i2c_valid;
  logic        w_i2c_start;
  logic        w_i2c_stop;
  logic        w_i2c_rw;
  logic [7:0]  w_i2c_data_tx;
  logic        w_i2c_busy;
  logic        w_i2c_ack;
  logic [7:0]  w_i2c_data_rx;
  logic        w_i2c_byte_valid;

  // ── Setpoint del caudal y Selector de Display (configurado via 4 switches con lógica negada) ──
  // SW1 (PIN 74) -> i_sw[0], SW2 (PIN 75) -> i_sw[1], SW3 (PIN 76) -> i_sw[2], SW4 (PIN 77) -> i_sw[3]
  // Lógica física negada (pull-up): Switch ON = 0, Switch OFF = 1.
  // Invertimos las entradas para trabajar con lógica positiva: 1 = ON/Active, 0 = OFF/Inactive.
  logic [3:0] w_sw_pos;
  assign w_sw_pos = ~i_sw;

  // w_sw_pos[3:2] : Setpoint de caudal (0, 4, 8, 12 L/min)
  // w_sw_pos[1:0] : Mux de visualización en display 7-segmentos
  logic [15:0] r_cloud_setpoint;
  logic        r_cloud_setpoint_valid;
  logic signed [15:0] r_cal_gain;
  logic signed [15:0] r_cal_offset;
  logic [15:0] w_setpoint;
  assign w_setpoint = r_cloud_setpoint_valid ? r_cloud_setpoint : {4'b0, w_sw_pos[3:2], 2'b0, 8'b0}; // Nube tiene prioridad sobre los switches

  logic [15:0] w_display_val;
  always_comb begin
    case (w_sw_pos[1:0])
      2'b00: w_display_val = 16'(w_temp_kalman);      // SW2=OFF, SW1=OFF : Temperatura Kalman (°C) [DEFAULT POR DEFECTO]
      2'b01: w_display_val = w_flow_cal;              // SW2=OFF, SW1=ON  : Caudal Calibrado (L/min)
      2'b10: w_display_val = 16'(w_temp_linear);      // SW2=ON,  SW1=OFF : Temperatura Lineal Directa (°C)
      2'b11: w_display_val = w_adc_raw;               // SW2=ON,  SW1=ON  : Cuentas RAW ADC del ADS1115
      default: w_display_val = 16'(w_temp_kalman);
    endcase
  end


  // ═══════════════════════════════════════════════════════════════════════
  //  INSTANCIACIÓN DE MÓDULOS — Pipeline de procesamiento
  // ═══════════════════════════════════════════════════════════════════════

  // ── 1. Clock Divider: genera tick de 1 Hz para la ventana de conteo ──
  // Este tick define la resolución temporal del frecuencímetro (1 muestra/segundo).
  clk_divider #(
    .CLK_FREQ  (CLK_FREQ),                // Heredar frecuencia del parámetro top-level
    .TARGET_HZ (1)                         // Generar 1 tick por segundo
  ) u_clk_div_1hz (
    .i_clk   (i_clk_50mhz),               // Conectar al oscilador principal de la placa
    .i_rst_n (i_rst_n),                    // Conectar al reset global del sistema
    .o_tick  (w_tick_1hz)                  // Pulso de 1 ciclo cada segundo → freq_counter
  );

  // ── 2. Pulse Detector: sincroniza y filtra la señal cruda del sensor ──
  // Elimina metaestabilidad (doble FF) y rebotes mecánicos del YF-S201.
  pulse_detector #(
    .DEBOUNCE_TICKS (DEBOUNCE_TICKS)       // ~100 μs de estabilidad requerida antes de aceptar flanco
  ) u_pulse_det (
    .i_clk        (i_clk_50mhz),           // Dominio de reloj único del sistema
    .i_rst_n      (i_rst_n),               // Reset global
    .i_sensor_raw (i_sensor),              // Señal cruda del YF-S201 (post level-shifter)
    .o_pulse      (w_pulse)                // Pulso limpio: 1 ciclo por revolución de la turbina
  );

  // ── 3. Frequency Counter: cuenta pulsos en ventana de 1 segundo ──
  // Mide frecuencia (Hz ≈ pulsos/s) y calcula derivada temporal (cambio entre ventanas).
  freq_counter #(
    .COUNT_WIDTH (16)                      // 16 bits: soporta hasta 65535 Hz (YF-S201 max ~225 Hz)
  ) u_freq_cnt (
    .i_clk         (i_clk_50mhz),          // Reloj del sistema
    .i_rst_n       (i_rst_n),              // Reset global
    .i_pulse       (w_pulse),              // Pulsos limpios del pulse_detector
    .i_window_tick (w_tick_1hz),           // Tick de ventana de 1 segundo del clk_divider
    .o_freq        (w_freq),               // Resultado: pulsos contados en la última ventana
    .o_deriv       (w_deriv_raw),          // Resultado: diferencia con la ventana anterior
    .o_valid       (w_freq_valid)          // Strobe: ambos resultados están listos
  );

  // ── 4a. EMA Filter (frecuencia): suaviza la medición de frecuencia ──
  // Elimina variaciones rápidas (ruido electromecánico) manteniendo la tendencia.
  // α = 1/2^3 = 0.125 → constante de tiempo ≈ 8 muestras (8 segundos a 1 Hz).
  ema_filter #(
    .DATA_WIDTH  (16),                     // Ancho de datos: 16 bits (coincide con freq_counter)
    .SHIFT_BITS  (EMA_SHIFT),              // Exponente del factor α: 3 → α = 1/8
    .SIGNED_DATA (0)                       // Frecuencia es siempre positiva (unsigned)
  ) u_ema_freq (
    .i_clk      (i_clk_50mhz),            // Reloj del sistema
    .i_rst_n    (i_rst_n),                 // Reset global
    .i_data     (w_freq),                  // Entrada: frecuencia cruda del freq_counter
    .i_valid    (w_freq_valid),            // Strobe de entrada: nuevo dato cada segundo
    .o_filtered (w_freq_filtered),         // Salida: frecuencia suavizada → auto_calibrator
    .o_valid    (w_freq_filt_valid)        // Strobe de salida: dato filtrado listo
  );

  // ── 4b. EMA Filter (derivada): suaviza la derivada de frecuencia ──
  // Misma configuración que el filtro de frecuencia pero operando en modo signed.
  ema_filter #(
    .DATA_WIDTH  (16),                     // Ancho de datos: 16 bits (coincide con freq_counter)
    .SHIFT_BITS  (EMA_SHIFT),              // Mismo factor α que el filtro de frecuencia
    .SIGNED_DATA (1)                       // Derivada puede ser negativa (flujo decreciente)
  ) u_ema_deriv (
    .i_clk      (i_clk_50mhz),            // Reloj del sistema
    .i_rst_n    (i_rst_n),                 // Reset global
    .i_data     (w_deriv_raw),             // Entrada: derivada cruda del freq_counter
    .i_valid    (w_freq_valid),            // Strobe compartido: misma cadencia que la frecuencia
    .o_filtered (w_deriv_filtered),        // Salida: derivada suavizada → auto_calibrator
    .o_valid    (w_deriv_filt_valid)       // Strobe de salida: derivada filtrada lista
  );

  // ── 5. Auto Calibrator: convierte frecuencia a caudal ──
  // Nodo central del sistema: recibe datos del pipeline de adquisición, calcula
  // el caudal Q8.8, computa el error vs setpoint, y genera señales de diagnóstico.
  // Nota: i_correction se fuerza a 0 ya que la corrección difusa ahora sintoniza el FOPID.
  auto_calibrator #(
    .BUBBLE_THRESHOLD (50),                // Umbral de |dFreq/dt| para detección de burbuja de aire
    .FLOW_SCALE       (34)                 // Factor Q8.8: ≈ 256/7.5 según ecuación del YF-S201
  ) u_auto_cal (
    .i_clk          (i_clk_50mhz),         // Reloj del sistema
    .i_rst_n        (i_rst_n),             // Reset global
    .i_freq         (w_freq_filtered),     // Frecuencia suavizada del filtro EMA
    .i_deriv        ($signed(w_deriv_filtered)),// Derivada suavizada (cast a signed para aritmética)
    .i_valid        (w_freq_filt_valid),   // Strobe: nuevos datos disponibles del filtro
    .i_correction   (16'sd0),              // Sin corrección de caudal aditiva
    .i_setpoint     (w_setpoint),          // Setpoint configurado por los switches del panel
    .o_flow_raw     (w_flow_raw),          // Caudal bruto sin corrección (para diagnóstico)
    .o_flow_cal     (w_flow_cal),          // Caudal calibrado → display 7-seg + UART
    .o_error        (w_error),             // Error de lazo → fuzzy_supervisor y fopid_core
    .o_deriv_out    (w_deriv_fb),          // Derivada → fuzzy_supervisor
    .o_valid        (w_cal_valid),         // Strobe: datos de salida válidos
    .o_status_ok    (w_status_ok),         // Flag OK → led_status
    .o_status_warn  (w_status_warn),       // Flag WARN → led_status
    .o_status_alert (w_status_alert)       // Flag ALERT → led_status
  );

  // ── 6. Fuzzy Supervisor: sintonizador de ganancias FOPID ──
  fuzzy_supervisor u_fuzzy_sup (
    .i_clk        (i_clk_50mhz),
    .i_rst_n      (i_rst_n),
    .i_error      (w_error),
    .i_deriv      (w_deriv_fb),
    .i_valid      (w_cal_valid),
    .o_delta_kp   (w_delta_kp),
    .o_delta_ki   (w_delta_ki),
    .o_delta_kd   (w_delta_kd),
    .o_valid      (w_fuzzy_valid)
  );

  // ── 6b. FOPID Core: núcleo del lazo de control fraccional ──
  fopid_core u_fopid_core (
    .clk          (i_clk_50mhz),
    .rst_n        (i_rst_n),
    .i_start      (w_fuzzy_valid),
    .i_error      (w_error),
    .i_kp_base    (KP_BASE),
    .i_ki_base    (KI_BASE),
    .i_kd_base    (KD_BASE),
    .i_delta_kp   (w_delta_kp),
    .i_delta_ki   (w_delta_ki),
    .i_delta_kd   (w_delta_kd),
    .o_control    (w_fopid_control),
    .o_kp_eff     (w_kp_eff),
    .o_ki_eff     (w_ki_eff),
    .o_kd_eff     (w_kd_eff),
    .o_done       (w_fopid_done)
  );

  // Mapear de Q8.8 control output (0..100% PWM -> 0..25600) a i_control del PWM (0..65535)
  // Factor de escala: 65535 / 25600 = 2.55996
  // 2.55996 * 65536 = 167770
  always_comb begin
    if (w_fopid_control[15]) begin
      w_pwm_input = 16'd0;
    end
    else if (w_fopid_control >= 16'sd25600) begin
      w_pwm_input = 16'hFFFF;
    end
    else begin
      w_pwm_input = 16'((32'(w_fopid_control) * 32'd167770) >> 16);
    end
  end

  // ── 6c. PWM Generator: control de la bomba DC ──
  // Periodos PWM derivados de CLK_FREQ para que el duty ratio (0..100%) y el
  // escalado en simulacion acelerada coincidan con el hardware real.
  localparam int PWM_FREQ_HZ   = 1000;                 // 1 kHz para bomba DC
  localparam int PWM_MAX_DUTY  = int'(CLK_FREQ / PWM_FREQ_HZ);  // Ticks de 100% duty
  pwm_generator #(
    .CLK_FREQ     (CLK_FREQ),
    .PWM_FREQ     (PWM_FREQ_HZ),
    .MIN_DUTY     (0),                          // 0% PWM
    .MAX_DUTY     (PWM_MAX_DUTY)                // 100% PWM (CLK_FREQ / PWM_FREQ ticks)
  ) u_pwm_gen (
    .clk          (i_clk_50mhz),
    .rst_n        (i_rst_n),
    .i_control    (w_pwm_input),
    .o_pwm        (o_valve_pwm)
  );

  // ════════════════════════════════════════════════════════════════════════
  //  SUBSISTEMA DE TEMPERATURA — ADS1115 (I2C) + PT100 + Kalman
  // ════════════════════════════════════════════════════════════════════════

  // ── 6d. Maestro I2C: transporte byte-level hacia ADS1115 ──
  i2c_master #(
    .CLK_FREQ (CLK_FREQ),
    .SCL_FREQ (I2C_SCL_FREQ)
  ) u_i2c_master (
    .i_clk          (i_clk_50mhz),
    .i_rst_n        (i_rst_n),
    .i_valid        (w_i2c_valid),
    .i_start        (w_i2c_start),
    .i_stop         (w_i2c_stop),
    .i_rw           (w_i2c_rw),
    .i_data         (w_i2c_data_tx),
    .o_busy         (w_i2c_busy),
    .o_ack          (w_i2c_ack),
    .o_data         (w_i2c_data_rx),
    .o_byte_valid   (w_i2c_byte_valid),
    .io_scl         (io_adc_scl),
    .io_sda         (io_adc_sda)
  );

  // ── 6e. Controlador ADS1115: secuencia INIT + READ a TEMP_SAMPLE_HZ ──
  ads1115_ctrl #(
    .CLK_FREQ    (CLK_FREQ),
    .SAMPLE_RATE (TEMP_SAMPLE_HZ),
    .ADS_ADDR    (7'h48)           // ADDR pin a GND
  ) u_ads1115 (
    .i_clk            (i_clk_50mhz),
    .i_rst_n          (i_rst_n),
    .o_adc_raw        (w_adc_raw),
    .o_valid          (w_adc_valid),
    .o_i2c_valid      (w_i2c_valid),
    .o_i2c_start      (w_i2c_start),
    .o_i2c_stop       (w_i2c_stop),
    .o_i2c_rw         (w_i2c_rw),
    .o_i2c_data       (w_i2c_data_tx),
    .i_i2c_busy       (w_i2c_busy),
    .i_i2c_ack        (w_i2c_ack),
    .i_i2c_data       (w_i2c_data_rx),
    .i_i2c_byte_valid (w_i2c_byte_valid)
  );

  // ── 6f. Calibración Dinámica PT100: código ADC → temperatura Q8.8 ──
  pt100_calibrator #(
    .WIDTH (16),
    .ALPHA_SHIFT (4)
  ) u_pt100_calib (
    .clk        (i_clk_50mhz),
    .rst_n      (i_rst_n),
    .valid_in   (w_adc_valid),
    .adc_raw_in (w_adc_raw),
    .cal_offset (r_cal_offset),
    .cal_gain   (r_cal_gain),
    .temp_out   (w_temp_linear),
    .valid_out  (w_temp_lin_valid)
  );

  // ── 6g. Filtro de Kalman: estimación óptima de temperatura ──
  kalman_temp #(
    .Q_FIXED  (32'sd3277),    // 0.05  × 65536 = varianza proceso
    .R_FIXED  (32'sd26214),   // 0.40  × 65536 = varianza medición ADC
    .X0_FIXED (32'sd1638400)  // 25.0°C inicial (25 × 65536)
  ) u_kalman_temp (
    .i_clk       (i_clk_50mhz),
    .i_rst_n     (i_rst_n),
    .i_temp_q88  (w_temp_linear),
    .i_valid     (w_temp_lin_valid),
    .o_temp_filt (w_temp_kalman),
    .o_valid     (w_temp_kal_valid)
  );

  // ── 7. Seven Segment Display: muestra caudal calibrado en formato XX.XX ──
  // Multiplexación a 1 kHz de 4 dígitos con punto decimal entre dígito 2 y 1.
  seven_seg_driver #(
    .CLK_FREQ   (CLK_FREQ),                // Frecuencia del sistema para calcular divisor de mux
    .REFRESH_HZ (1000),                    // Frecuencia de multiplexación: 1 kHz (sin parpadeo visible)
    .NUM_DIGITS (4)                        // 4 dígitos: decenas, unidades, décimas, centésimas
  ) u_7seg (
    .i_clk      (i_clk_50mhz),            // Reloj del sistema
    .i_rst_n    (i_rst_n),                 // Reset global
    .i_value    (w_display_val),           // MUX de visualización (Caudal, Temp, SP, Control)
    .o_segments (o_seg),                   // Segmentos {dp,g,f,e,d,c,b,a} → pines del display
    .o_digit_en (o_dig)                    // Habilitación de dígito activo bajo → transistores del mux
  );

  // ── 8. LED Status: indicadores visuales de diagnóstico ──
  // Nota: La placa FPGA Init no tiene LEDs discretos accesibles.
  // Las señales se mantienen internas para depuración futura o conexión a GPIO de expansión.
  logic [3:0] w_led_internal;              // Bus interno de 4 LEDs (OK, WARN, ALERT, HEARTBEAT)

  led_status #(
    .CLK_FREQ (CLK_FREQ)                   // Para calcular frecuencias de parpadeo internas
  ) u_led_status (
    .i_clk           (i_clk_50mhz),        // Reloj del sistema
    .i_rst_n         (i_rst_n),            // Reset global
    .i_status_ok     (w_status_ok),        // Flag OK del auto_calibrator
    .i_status_warn   (w_status_warn),      // Flag WARN del auto_calibrator
    .i_status_alert  (w_status_alert),     // Flag ALERT del auto_calibrator
    .i_tick_1hz      (w_tick_1hz),         // Tick de 1 Hz para patrones de parpadeo
    .o_led_ok        (w_led_internal[0]),   // LED verde: sólido cuando OK
    .o_led_warn      (w_led_internal[1]),   // LED amarillo: parpadeo lento cuando WARN
    .o_led_alert     (w_led_internal[2]),   // LED rojo: parpadeo rápido cuando ALERT
    .o_led_heartbeat (w_led_internal[3])    // LED azul: parpadeo constante (señal de vida)
  );

  // ═══════════════════════════════════════════════════════════════════════
  //  MÓDULO 9: UART TX — Pasarela de comunicación serial con ESP32
  // ═══════════════════════════════════════════════════════════════════════
  //
  //  Envía el caudal calibrado (w_flow_cal, 16 bits Q8.8) como 2 bytes
  //  UART (MSB primero) cada segundo (sincronizado con w_tick_1hz).
  //  El ESP32 recibe estos bytes, los empaqueta en JSON y los publica
  //  vía MQTT hacia la nube para telemetría IoT.

  logic        w_uart_start;               // Pulso de inicio de transmisión UART
  logic [7:0]  w_uart_data;                // Byte actual a transmitir por UART
  logic        w_uart_busy;                // Flag: transmisor UART ocupado

  uart_tx #(
    .CLK_FREQ  (CLK_FREQ),                 // Frecuencia del sistema para calcular BIT_TICKS
    .BAUD_RATE (115200)                    // Velocidad estándar compatible con ESP32 (115200-8N1)
  ) u_uart (
    .i_clk   (i_clk_50mhz),               // Reloj del sistema
    .i_rst_n (i_rst_n),                    // Reset global
    .i_data  (w_uart_data),                // Byte a transmitir (controlado por la FSM de envío)
    .i_start (w_uart_start),               // Pulso de inicio (generado por la FSM de envío)
    .o_tx    (o_uart_tx),                  // Línea serial → PIN_118 → cable → ESP32 RX
    .o_busy  (w_uart_busy)                 // Feedback: 1 mientras transmite un byte
  );

  // ── FSM de envío periódico UART v3 (15 bytes con CRC8/MAXIM) ──
  //
  //  Mapa del paquete (15 bytes totales):
  //   [0]      = 0xAA             Cabecera de sincronización
  //   [1:2]    = w_flow_cal       Caudal calibrado Q8.8  (MSB primero)
  //   [3:4]    = w_kp_eff         Kp efectivo Q8.8
  //   [5:6]    = w_ki_eff         Ki efectivo Q8.8
  //   [7:8]    = w_kd_eff         Kd efectivo Q8.8
  //   [9:10]   = w_fopid_control  Salida FOPID Q8.8
  //   [11:12]  = w_temp_kalman    Temperatura filtrada Q8.8 (°C × 256)
  //   [13]     = status           {5'b0, ALERT, WARN, OK}
  //   [14]     = CRC8/MAXIM       Sobre bytes [0..13] (14 bytes)
  //
  typedef enum logic [1:0] {
    U_IDLE      = 2'b00,
    U_SEND      = 2'b01,
    U_WAIT      = 2'b10,
    U_WAIT_DONE = 2'b11
  } uart_st_t;

  uart_st_t r_uart_st;
  logic [3:0] r_byte_idx;
  logic [7:0] r_pkt [15];

  // Función CRC-8/MAXIM (Reflejada)
  function automatic logic [7:0] crc8_maxim(input logic [7:0] data_in, input logic [7:0] crc_in);
    logic [7:0] crc;
    logic [7:0] data;
    crc = crc_in;
    data = data_in;
    for (int i = 0; i < 8; i = i + 1) begin
      if ((crc[0] ^ data[0]) != 1'b0) begin
        crc = {1'b0, crc[7:1]} ^ 8'h8C;
      end else begin
        crc = {1'b0, crc[7:1]};
      end
      data = {1'b0, data[7:1]};
    end
    return crc;
  endfunction

  // Función para calcular CRC de los 14 bytes de datos (paquete v3, sin el propio CRC)
  function automatic logic [7:0] calc_packet_crc(input logic [7:0] pkt [15]);
    logic [7:0] crc;
    crc = 8'h00;
    for (int b = 0; b < 14; b++) begin
      crc = crc8_maxim(pkt[b], crc);
    end
    return crc;
  endfunction

  // CRC-8/MAXIM sobre el paquete de setpoint de nube: {0xCC, MSB, LSB}
  function automatic logic [7:0] crc8_setpoint(input logic [23:0] pkt);
    logic [7:0] crc;
    crc = 8'h00;
    crc = crc8_maxim(pkt[23:16], crc);
    crc = crc8_maxim(pkt[15:8], crc);
    crc = crc8_maxim(pkt[7:0], crc);
    return crc;
  endfunction

  // CRC-8/MAXIM sobre el paquete de calibración PT100: {0x55, 0xAA, G_LSB, G_MSB, O_LSB, O_MSB}
  function automatic logic [7:0] crc8_calib(input logic [47:0] pkt);
    logic [7:0] crc;
    crc = 8'h00;
    for (int b = 5; b >= 0; b--)
      crc = crc8_maxim(pkt[b*8 +: 8], crc);
    return crc;
  endfunction

  always_ff @(posedge i_clk_50mhz or negedge i_rst_n) begin
    if (!i_rst_n) begin
      r_uart_st    <= U_IDLE;
      r_byte_idx   <= '0;
      w_uart_start <= 1'b0;
      w_uart_data  <= '0;
      for (int i = 0; i < 15; i++) r_pkt[i] <= '0;  // Paquete v3: 15 bytes
    end else begin
      w_uart_start <= 1'b0;

      case (r_uart_st)
        U_IDLE: begin
          if (w_tick_1hz && !w_uart_busy) begin
            // ── Construir paquete v3 (15 bytes) ──
            r_pkt[0]  <= 8'hAA;                                               // Cabecera
            r_pkt[1]  <= w_flow_cal[15:8];                                    // Caudal MSB
            r_pkt[2]  <= w_flow_cal[7:0];                                     // Caudal LSB
            r_pkt[3]  <= w_kp_eff[15:8];                                      // Kp MSB
            r_pkt[4]  <= w_kp_eff[7:0];                                       // Kp LSB
            r_pkt[5]  <= w_ki_eff[15:8];                                      // Ki MSB
            r_pkt[6]  <= w_ki_eff[7:0];                                       // Ki LSB
            r_pkt[7]  <= w_kd_eff[15:8];                                      // Kd MSB
            r_pkt[8]  <= w_kd_eff[7:0];                                       // Kd LSB
            r_pkt[9]  <= w_fopid_control[15:8];                               // Control MSB
            r_pkt[10] <= w_fopid_control[7:0];                                // Control LSB
            r_pkt[11] <= w_temp_kalman[15:8];                                 // Temperatura MSB
            r_pkt[12] <= w_temp_kalman[7:0];                                  // Temperatura LSB
            r_pkt[13] <= {5'b0, w_status_alert, w_status_warn, w_status_ok}; // Status

            // ── Cálculo CRC8/MAXIM sobre 14 bytes de datos [0..13] ──
            begin
              logic [7:0] tmp_pkt [15];
              tmp_pkt[0]  = 8'hAA;
              tmp_pkt[1]  = w_flow_cal[15:8];
              tmp_pkt[2]  = w_flow_cal[7:0];
              tmp_pkt[3]  = w_kp_eff[15:8];
              tmp_pkt[4]  = w_kp_eff[7:0];
              tmp_pkt[5]  = w_ki_eff[15:8];
              tmp_pkt[6]  = w_ki_eff[7:0];
              tmp_pkt[7]  = w_kd_eff[15:8];
              tmp_pkt[8]  = w_kd_eff[7:0];
              tmp_pkt[9]  = w_fopid_control[15:8];
              tmp_pkt[10] = w_fopid_control[7:0];
              tmp_pkt[11] = w_temp_kalman[15:8];
              tmp_pkt[12] = w_temp_kalman[7:0];
              tmp_pkt[13] = {5'b0, w_status_alert, w_status_warn, w_status_ok};
              tmp_pkt[14] = 8'h00;  // Placeholder (CRC no entra en su propio cálculo)
              r_pkt[14]   <= calc_packet_crc(tmp_pkt);
            end

            r_byte_idx <= '0;
            r_uart_st  <= U_SEND;
          end
        end

        U_SEND: begin
          w_uart_data  <= r_pkt[r_byte_idx];
          w_uart_start <= 1'b1;
          r_uart_st    <= U_WAIT;
        end

        U_WAIT: begin
          if (w_uart_busy)
            r_uart_st <= U_WAIT_DONE;
        end

        U_WAIT_DONE: begin
          if (!w_uart_busy) begin
            if (r_byte_idx == 4'd14) begin  // Paquete v3: 15 bytes (índice 0..14)
              r_uart_st <= U_IDLE;
            end else begin
              r_byte_idx <= r_byte_idx + 1'b1;
              r_uart_st  <= U_SEND;
            end
          end
        end

        default: r_uart_st <= U_IDLE;
      endcase
    end
  end
  // ── 12. Recepción UART (Control de Setpoint desde la Nube) ──
  logic [7:0] w_rx_data;
  logic       w_rx_valid;
  
  uart_rx #(
    .CLK_FREQ  (CLK_FREQ),
    .BAUD_RATE (115200)
  ) u_uart_rx (
    .i_clk   (i_clk_50mhz),
    .i_rst_n (i_rst_n),
    .i_rx    (i_uart_rx),
    .o_data  (w_rx_data),
    .o_valid (w_rx_valid)
  );

  logic [3:0] r_rx_state;
  logic [7:0] r_rx_buf [7:0];

  // ── Watchdog de enlace Nube→FPGA ──
  // Si el ESP32 no refresca el setpoint de nube en CLOUD_LINK_TIMEOUT ticks de 1 Hz,
  // se invalida el setpoint de nube y el control vuelve a los switches (fail-safe).
  // Evita que una pérdida de enlace WiFi/HTTP deje el setpoint fijo indefinidamente.
  localparam int CLOUD_LINK_TIMEOUT = 30;   // ~30 s sin refresco → volver a switches
  logic [7:0] r_cloud_link_cnt;

  always_ff @(posedge i_clk_50mhz or negedge i_rst_n) begin
    if (!i_rst_n) begin
      r_cloud_setpoint_valid <= 1'b0;
      r_cloud_link_cnt       <= '0;
    end else begin
      if (w_rx_valid && r_rx_state == 4'd3 && w_rx_data == crc8_setpoint({8'hCC, r_rx_buf[1], r_rx_buf[2]})) begin
        // Setpoint de nube válido recibido → activar y refrescar watchdog
        r_cloud_setpoint_valid <= 1'b1;
        r_cloud_link_cnt       <= '0;
      end else if (r_cloud_setpoint_valid && w_tick_1hz) begin
        // Enlace activo: contar ticks; si se agota el tiempo, degradar a switches
        if (r_cloud_link_cnt >= CLOUD_LINK_TIMEOUT[7:0] - 8'd1) begin
          r_cloud_setpoint_valid <= 1'b0;
          r_cloud_link_cnt       <= '0;
        end else begin
          r_cloud_link_cnt <= r_cloud_link_cnt + 1'b1;
        end
      end
    end
  end

  always_ff @(posedge i_clk_50mhz or negedge i_rst_n) begin
    if (!i_rst_n) begin
      r_rx_state <= 0;
      r_cloud_setpoint <= 0;

      // Valores por defecto seguros post-calibración (Pendiente=0.0107, Intercept=70)
      r_cal_gain   <= 16'd44;     // Ganancia Q4.12
      r_cal_offset <= 16'd17920;  // Offset Q8.8 (70 * 256)
    end else begin
      if (w_rx_valid) begin
        case (r_rx_state)
          0: begin
            if (w_rx_data == 8'hCC) r_rx_state <= 1; // Header Setpoint
            else if (w_rx_data == 8'h55) begin
                r_rx_buf[0] <= w_rx_data;
                r_rx_state <= 10; // Header Calibración HIL
            end
          end
          // --- RUTINA SETPOINT (NUBE) ---
          1: begin r_rx_buf[1] <= w_rx_data; r_rx_state <= 2; end
          2: begin r_rx_buf[2] <= w_rx_data; r_rx_state <= 3; end
          3: begin
            // Validar CRC-8/MAXIM sobre {0xCC, D1, D0} antes de aplicar el setpoint.
            // Evita que una trama corrupta (ruido, interrupción) altere el control.
            if (w_rx_data == crc8_setpoint({8'hCC, r_rx_buf[1], r_rx_buf[2]})) begin
              r_cloud_setpoint        <= {r_rx_buf[1], r_rx_buf[2]};
            end
            // Si el CRC no coincide, se descarta la trama (se mantiene el setpoint previo).
            // r_cloud_setpoint_valid lo gestiona el watchdog de enlace (único driver).
            r_rx_state <= 0;
          end
          
          // --- RUTINA CALIBRACIÓN PT100 (ESP32 HIL) ---
          10: begin 
            if (w_rx_data == 8'hAA) begin
                r_rx_buf[1] <= w_rx_data;
                r_rx_state <= 11;
            end else r_rx_state <= 0;
          end
          11: begin r_rx_buf[2] <= w_rx_data; r_rx_state <= 12; end // Gain LSB
          12: begin r_rx_buf[3] <= w_rx_data; r_rx_state <= 13; end // Gain MSB
          13: begin r_rx_buf[4] <= w_rx_data; r_rx_state <= 14; end // Offset LSB
          14: begin r_rx_buf[5] <= w_rx_data; r_rx_state <= 15; end // Offset MSB
          15: begin r_rx_buf[6] <= w_rx_data; r_rx_state <= 16; end // CRC
          16: begin 
            r_rx_buf[7] <= w_rx_data; // Padding
            // Validar CRC-8/MAXIM sobre {0x55, 0xAA, G_LSB, G_MSB, O_LSB, O_MSB}
            // antes de aplicar los coeficientes de calibración PT100. Una trama
            // corrupta no debe alterar la corrección metrológica activa.
            if (r_rx_buf[6] == crc8_calib({8'h55, 8'hAA, r_rx_buf[2], r_rx_buf[3], r_rx_buf[4], r_rx_buf[5]})) begin
              // Reconstrucción Little Endian (ESP32)
              r_cal_gain   <= {r_rx_buf[3], r_rx_buf[2]};
              r_cal_offset <= {r_rx_buf[5], r_rx_buf[4]};
            end
            // Si el CRC no coincide, se descartan los coeficientes (se mantienen los activos).
            r_rx_state <= 0;
          end
          default: r_rx_state <= 0;
        endcase
      end
    end
  end

endmodule : caudal_system_top

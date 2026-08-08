#include <Arduino.h>

// Pines UART inter-chip (ESP32 <-> FPGA)
#define RXD2 16
#define TXD2 17
#define FPGA_START_PIN 4 // GPIO para iniciar la calibración en FPGA

// Parámetros de la calibración
#define NUM_CALIB_STEPS 20
#define SAMPLES_PER_STEP 100

// Estructura de paquete recibido de la FPGA (16 bytes)
struct __attribute__((__packed__)) FPGA_Packet {
    uint8_t  header1;       // 0xAA
    uint8_t  header2;       // 0x55
    uint8_t  step;          // Paso actual
    uint16_t sample_count;  // Muestras acumuladas
    uint64_t sum_adc;       // Suma de lecturas ADC (64 bits)
    uint8_t  padding[2];
    uint8_t  crc;           // Chequeo CRC8
};

// Estructura de paquete a enviar a la FPGA (8 bytes)
struct __attribute__((__packed__)) Calib_Coeffs_Packet {
    uint8_t  header1;       // 0x55
    uint8_t  header2;       // 0xAA
    int16_t  gain_q4_12;    // Ganancia en Q4.12 (Metrología de alta precisión)
    int16_t  offset;        // Offset
    uint8_t  crc;           // CRC8
    uint8_t  padding;
};

// Variables globales para almacenamiento de datos
double adc_means[NUM_CALIB_STEPS];
double theoretical_temps[NUM_CALIB_STEPS]; // Temperaturas teóricas correspondientes a la resistencia inyectada

// Algoritmo CRC8 (DOW-CRC)
uint8_t calculate_crc8(const uint8_t *data, size_t len) {
    uint8_t crc = 0x00;
    for (size_t i = 0; i < len; i++) {
        uint8_t inbyte = data[i];
        for (uint8_t mix = 8; mix > 0; mix--) {
            uint8_t temp = (crc ^ inbyte) & 0x01;
            crc >>= 1;
            if (temp) {
                crc ^= 0x8C;
            }
            inbyte >>= 1;
        }
    }
    return crc;
}

// Relación resistencia PT100 a Temperatura (Callendar-Van Dusen simplificada para T >= 0 °C)
// R(T) = R0 * (1 + A*T) => T = (R - R0) / (R0 * A)
// R0 = 100 Ohm, A = 3.9083e-3
double r_to_temp(double r) {
    return (r - 100.0) / (100.0 * 3.9083e-3);
}

// Obtener resistencia simulada por paso en el DPOT (Coincide con FSM FPGA)
double get_simulated_resistance(uint8_t step) {
    // FSM mapea linealmente: dac_code = 2000 + step * 100
    // Asumiendo que 1 LSB del DPOT = 0.05 Ohm y offset base = 50 Ohm:
    uint16_t dac_code = 2000 + (step * 100);
    return 50.0 + (dac_code * 0.05);
}

// Tarea de calibración principal
void calibration_task(void *pvParameters) {
    vTaskDelay(pdMS_TO_TICKS(2000));
    Serial.println("[ESP32] Iniciando tarea de calibración automática...");

    // Inicializar variables de temperatura teórica
    for (int i = 0; i < NUM_CALIB_STEPS; i++) {
        double r = get_simulated_resistance(i);
        theoretical_temps[i] = r_to_temp(r);
    }

    // Limpiar buffer UART de cualquier paquete residual de ejecuciones previas
    while (Serial2.available()) {
        Serial2.read();
    }

    // Disparar FPGA start pin
    digitalWrite(FPGA_START_PIN, HIGH);
    vTaskDelay(pdMS_TO_TICKS(10));
    digitalWrite(FPGA_START_PIN, LOW);
    Serial.println("[ESP32] Señal START enviada a FPGA.");

    int received_steps = 0;
    while (received_steps < NUM_CALIB_STEPS) {
        if (Serial2.available() >= sizeof(FPGA_Packet)) {
            FPGA_Packet pkt;
            Serial2.readBytes((char*)&pkt, sizeof(FPGA_Packet));

            // Validar cabecera y CRC
            uint8_t calculated_crc = calculate_crc8((uint8_t*)&pkt, sizeof(FPGA_Packet) - 1);
            if (pkt.header1 == 0xAA && pkt.header2 == 0x55 && pkt.crc == calculated_crc) {
                
                double mean_adc = (double)pkt.sum_adc / pkt.sample_count;
                adc_means[pkt.step] = mean_adc;

                Serial.printf("[ESP32] Paso %d/%d - ADC Promedio: %.2f - Temp Teórica: %.2f °C\n", 
                              pkt.step + 1, NUM_CALIB_STEPS, mean_adc, theoretical_temps[pkt.step]);
                
                received_steps++;
            } else {
                Serial.println("[ESP32] Error: Paquete corrupto o fallo de CRC.");
                // Limpiar buffer UART
                while(Serial2.available()) Serial2.read();
            }
        }
        vTaskDelay(pdMS_TO_TICKS(10));
    }

    // Regresión lineal por Mínimos Cuadrados: Temp = Gain * ADC + Offset
    Serial.println("[ESP32] Ejecutando regresión lineal...");
    double sum_x = 0, sum_y = 0, sum_xy = 0, sum_xx = 0;
    for (int i = 0; i < NUM_CALIB_STEPS; i++) {
        sum_x += adc_means[i];
        sum_y += theoretical_temps[i];
        sum_xy += adc_means[i] * theoretical_temps[i];
        sum_xx += adc_means[i] * adc_means[i];
    }

    double denominator = (NUM_CALIB_STEPS * sum_xx) - (sum_x * sum_x);
    if (denominator == 0) {
        Serial.println("[ESP32] Error: Denominador cero en regresión.");
        vTaskDelete(NULL);
    }

    double slope = ((NUM_CALIB_STEPS * sum_xy) - (sum_x * sum_y)) / denominator;
    double intercept = (sum_y - (slope * sum_x)) / NUM_CALIB_STEPS;

    // Convertir a punto fijo Q4.12 para la FPGA (mayor resolución que Q8.8)
    int16_t gain_q4_12 = round(slope * 4096.0);
    int16_t offset_fpga = round(intercept * 256.0); // Offset DEBE estar en Q8.8 para la FPGA

    Serial.printf("[ESP32] Resultados de regresión: Slope=%.6f, Intercept=%.2f\n", slope, intercept);
    Serial.printf("[ESP32] Coeficientes finales -> Gain(Q4.12): %d, Offset(Q8.8): %d\n", gain_q4_12, offset_fpga);

    // Enviar coeficientes de vuelta a la FPGA
    Calib_Coeffs_Packet out_pkt;
    out_pkt.header1 = 0x55;
    out_pkt.header2 = 0xAA;
    out_pkt.gain_q4_12 = gain_q4_12;
    out_pkt.offset = offset_fpga;
    out_pkt.crc = calculate_crc8((uint8_t*)&out_pkt, sizeof(Calib_Coeffs_Packet) - 2);

    Serial2.write((uint8_t*)&out_pkt, sizeof(Calib_Coeffs_Packet));
    Serial.println("[ESP32] Coeficientes de calibración transmitidos a la FPGA.");

    vTaskDelete(NULL);
}

void setup() {
    Serial.begin(115200);
    // Configurar UART2 con FPGA
    Serial2.begin(115200, SERIAL_8N1, RXD2, TXD2);

    pinMode(FPGA_START_PIN, OUTPUT);
    digitalWrite(FPGA_START_PIN, LOW);

    // Crear tarea en FreeRTOS
    xTaskCreatePinnedToCore(
        calibration_task,
        "calib_task",
        4096,
        NULL,
        1,
        NULL,
        1
    );
}

void loop() {
    // Vacío - Lógica administrada por FreeRTOS
    vTaskDelay(pdMS_TO_TICKS(1000));
}

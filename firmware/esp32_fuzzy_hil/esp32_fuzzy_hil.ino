#include <Arduino.h>

#define RXD2 16 // GPIO RX UART2 (FPGA TX)
#define TXD2 17 // GPIO TX UART2 (FPGA RX)

const uint8_t RX_BUF_SZ = 64;
char pc_rx_buf[RX_BUF_SZ];
uint8_t pc_rx_len = 0;

void setup() {
    Serial.begin(115200);
    Serial2.begin(115200, SERIAL_8N1, RXD2, TXD2);
    Serial.println("[ESP32] HIL Standalone: FUZZY + FOPID");
    Serial.println("Comando: E <error> <derivada>");
    Serial.println("Ejemplo: E 2.5 -0.5  -> Simula un error de +2.5 L/min cayendo a -0.5 L/min/s");
}

void loop() {
    // 1. Recepción de UART2 (Desde FPGA)
    static uint8_t fpga_buf[6];
    static uint8_t fpga_idx = 0;
    
    while (Serial2.available() > 0) {
        uint8_t b = Serial2.read();
        
        if (fpga_idx == 0) {
            if (b == 0xAA) fpga_buf[fpga_idx++] = b;
        } else {
            fpga_buf[fpga_idx++] = b;
            if (fpga_idx == 6) {
                if (fpga_buf[5] == 0x55) {
                    uint16_t raw_pwm = (fpga_buf[1] << 8) | fpga_buf[2];
                    int16_t raw_dkp  = (fpga_buf[3] << 8) | fpga_buf[4];
                    
                    float pwm_pct = (raw_pwm / 50000.0f) * 100.0f;
                    float dkp_real = raw_dkp / 256.0f; // Q8.8
                    
                    Serial.printf("[FPGA] PWM Out: %.1f%% | Fuzzy dKp: %+.3f\n", 
                                  pwm_pct, dkp_real);
                }
                fpga_idx = 0;
            }
        }
    }

    // 2. Recepción de Serial PC (Hacia FPGA)
    while (Serial.available() > 0) {
        char c = Serial.read();
        if (c == '\n' || c == '\r') {
            if (pc_rx_len > 0) {
                pc_rx_buf[pc_rx_len] = '\0';
                
                if (pc_rx_buf[0] == 'E' || pc_rx_buf[0] == 'e') {
                    // Parse "E <err> <deriv>"
                    float err_val = 0, deriv_val = 0;
                    if (sscanf(pc_rx_buf + 1, "%f %f", &err_val, &deriv_val) == 2) {
                        
                        // Convertir a Q8.8
                        int16_t err_q88   = (int16_t)(err_val * 256.0f);
                        int16_t deriv_q88 = (int16_t)(deriv_val * 256.0f);
                        
                        uint8_t pkt[6] = {
                            0xBB, 
                            (uint8_t)(err_q88 >> 8), 
                            (uint8_t)(err_q88 & 0xFF), 
                            (uint8_t)(deriv_q88 >> 8), 
                            (uint8_t)(deriv_q88 & 0xFF), 
                            0x55
                        };
                        Serial2.write(pkt, 6);
                        Serial.printf("[PC] Inyectando Error: %.2f | Derivada: %.2f\n", err_val, deriv_val);
                    } else {
                        Serial.println("[PC] Formato incorrecto. Uso: E 2.5 -0.5");
                    }
                }
                pc_rx_len = 0;
            }
        } else if (pc_rx_len < RX_BUF_SZ - 1) {
            pc_rx_buf[pc_rx_len++] = c;
        }
    }
}

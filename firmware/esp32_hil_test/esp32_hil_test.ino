#include <Arduino.h>

#define RXD2 16 // GPIO RX UART2 (FPGA TX)
#define TXD2 17 // GPIO TX UART2 (FPGA RX)

const uint8_t RX_BUF_SZ = 32;
char pc_rx_buf[RX_BUF_SZ];
uint8_t pc_rx_len = 0;

void setup() {
    Serial.begin(115200);
    Serial2.begin(115200, SERIAL_8N1, RXD2, TXD2);
    Serial.println("[ESP32] HIL Standalone Test (No Firebase/WiFi)");
    Serial.println("Comandos: S<val> (ej. S 3.5), <val> (ej. 4.0), X (Parada)");
}

void loop() {
    static bool csv_mode = false;
    static uint32_t start_time = 0;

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
                    uint16_t raw_pwm  = (fpga_buf[1] << 8) | fpga_buf[2];
                    uint16_t raw_freq = (fpga_buf[3] << 8) | fpga_buf[4];
                    
                    // En flow_uart_test el FPGA manda el PWM de 16 bits crudo (0 a 50000)
                    float pwm_pct = (raw_pwm / 50000.0f) * 100.0f;
                    if (pwm_pct > 100.0f) pwm_pct = 100.0f; // Limitar al 100%
                    
                    float flow_lmin = raw_freq / 7.5f;
                    
                    if (csv_mode) {
                        Serial.printf("%u,%.1f,%.2f\n", millis() - start_time, pwm_pct, flow_lmin);
                    } else {
                        Serial.printf("[FPGA] Freq: %d Hz -> Caudal: %.2f L/min | PWM: %.1f%%\n",
                                      raw_freq, flow_lmin, pwm_pct);
                    }
                } else {
                    Serial.println("[ERR] Trama FPGA inválida (Falta 0x55)");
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
                
                char *ptr = pc_rx_buf;
                while (*ptr == ' ') ptr++;
                
                char cmd = *ptr;
                float val = 0.0f;
                bool valid_cmd = false;
                bool is_pwm_cmd = false;

                if (cmd == 'S' || cmd == 's') {
                    ptr++; while (*ptr == ' ') ptr++;
                    val = atof(ptr); valid_cmd = true;
                } else if (cmd == 'P' || cmd == 'p') {
                    ptr++; while (*ptr == ' ') ptr++;
                    val = atof(ptr); valid_cmd = true; is_pwm_cmd = true;
                } else if (cmd == 'C' || cmd == 'c') {
                    csv_mode = !csv_mode;
                    start_time = millis();
                    if (csv_mode) Serial.println("Time_ms,PWM_pct,Flow_Lmin");
                    else Serial.println("[PC] >>> MODO TEXTO RESTAURADO");
                    pc_rx_len = 0; continue;
                } else if (cmd == 'X' || cmd == 'x') {
                    val = 0.0f; valid_cmd = true; is_pwm_cmd = true;
                    if (!csv_mode) Serial.println("[PC] >>> PARADA DE EMERGENCIA");
                } else if ((cmd >= '0' && cmd <= '9') || cmd == '.') {
                    val = atof(ptr); valid_cmd = true;
                }

                if (valid_cmd) {
                    uint16_t sp_q88 = 0;
                    if (is_pwm_cmd) {
                        // val es porcentaje PWM (0 - 100)
                        if (val < 0.0f) val = 0.0f;
                        if (val > 100.0f) val = 100.0f;
                        // En FPGA: w_pwm_ctrl = sp_q88 * 32. Máximo es 50000.
                        // target_ticks = val * 500.0
                        // sp_q88 = target_ticks / 32
                        float target_ticks = val * 500.0f;
                        sp_q88 = (uint16_t)(target_ticks / 32.0f);
                        if (!csv_mode) Serial.printf("[PC] >>> PWM ENVIADO: %.1f%%\n", val);
                    } else {
                        // val es Setpoint L/min (asumiendo mapeo lineal previo)
                        if (val < 0.0f) val = 0.0f;
                        if (val > 7.8f) val = 7.8f;
                        sp_q88 = (uint16_t)(val * 256.0f);
                        if (!csv_mode) Serial.printf("[PC] >>> SETPOINT ENVIADO: %.2f L/min\n", val);
                    }
                    
                    uint8_t pkt[4] = {0xBB, (uint8_t)(sp_q88 >> 8), (uint8_t)(sp_q88 & 0xFF), 0x55};
                    Serial2.write(pkt, 4);
                }
                pc_rx_len = 0;
            }
        } else if (pc_rx_len < RX_BUF_SZ - 1) {
            pc_rx_buf[pc_rx_len++] = c;
        }
    }
}

#include <WiFi.h>
#include <HTTPClient.h>
#include <WiFiClientSecure.h>
#include "math_derivatives.h"
#include "hil_leak_emulator.h"

// Pines de Hardware
#define VALVE_PIN 13         // GPIO para controlar la electroválvula (Relé/Servo)
#define RXD2 16              // GPIO RX de UART2 (Conectar al PIN_118 de FPGA)
#define TXD2 17              // GPIO TX de UART2 (Conectar al pin RX de FPGA si aplica)

// Configuración Wi-Fi
const char* STA_SSID = "Samsung A52S";  // Red local
const char* STA_PASS = "Cahuana-98";

// Configuración Firebase REST API
const char* FIREBASE_HOST = "https://caudalimetro-tesis-553d4-default-rtdb.firebaseio.com/";
const char* FIREBASE_AUTH = "firebase_db_secret_key_placeholder"; // Opcional (Database Secret/Token)
const char* METER_ID = "meter_01";

// Instancias de cliente HTTPS
WiFiClientSecure client;
HTTPClient http;

// Variables de estado compartidas
volatile double g_flow_rate = 0.0;    // Caudal calibrado (L/min) de FPGA
volatile double g_kp_eff = 0.0;       // Kp efectivo
volatile double g_ki_eff = 0.0;       // Ki efectivo
volatile double g_kd_eff = 0.0;       // Kd efectivo
volatile double g_u_control = 0.0;    // Control FOPID
volatile uint8_t g_fpga_status = 0;   // Status byte de FPGA
float g_temperature = 20.0;           // Temperatura (°C) de DS18B20
double g_total_volume = 0.0;          // Volumen acumulado (L)
bool g_valve_open = true;             // Estado de la válvula (control local/remoto)
String g_error_state = "OK";          // Estado de diagnóstico: OK, WARN, ALERT

// Mutex para proteger acceso a variables UART en FreeRTOS
portMUX_TYPE flowMux = portMUX_INITIALIZER_UNLOCKED;

// Función CRC-8/MAXIM (Reflejada)
uint8_t crc8_maxim(uint8_t data_in, uint8_t crc_in) {
    uint8_t crc = crc_in;
    uint8_t data = data_in;
    for (int i = 0; i < 8; i++) {
        if ((crc & 0x01) ^ (data & 0x01)) {
            crc = (crc >> 1) ^ 0x8C;
        } else {
            crc = crc >> 1;
        }
        data = data >> 1;
    }
    return crc;
}

// Calcular CRC de los primeros 14 bytes del paquete (paquete v3 de 15 bytes)
uint8_t calc_packet_crc(const uint8_t* pkt) {
    uint8_t crc = 0x00;
    for (int b = 0; b < 14; b++) {
        crc = crc8_maxim(pkt[b], crc);
    }
    return crc;
}

// Tarea FreeRTOS para lectura de UART (Caudal de FPGA)
void TaskUART(void *pvParameters) {
    Serial2.begin(115200, SERIAL_8N1, RXD2, TXD2);
    
    uint8_t buffer[15];
    uint8_t buf_index = 0;
    uint32_t last_byte_time = 0;
    
    for (;;) {
        while (Serial2.available() > 0) {
            uint8_t b = Serial2.read();
            uint32_t now = millis();
            
            if (buf_index > 0 && (now - last_byte_time > 100)) {
                buf_index = 0;
            }
            last_byte_time = now;
            
            if (buf_index == 0) {
                if (b == 0xAA) {
                    buffer[buf_index++] = b;
                }
            } else {
                buffer[buf_index++] = b;
                if (buf_index == 15) {
                    uint8_t calc_crc = calc_packet_crc(buffer);
                    if (calc_crc == buffer[14]) {
                        int16_t raw_flow = (int16_t)((buffer[1] << 8) | buffer[2]);
                        int16_t raw_kp   = (int16_t)((buffer[3] << 8) | buffer[4]);
                        int16_t raw_ki   = (int16_t)((buffer[5] << 8) | buffer[6]);
                        int16_t raw_kd   = (int16_t)((buffer[7] << 8) | buffer[8]);
                        int16_t raw_u    = (int16_t)((buffer[9] << 8) | buffer[10]);
                        int16_t raw_temp = (int16_t)((buffer[11] << 8) | buffer[12]);
                        uint8_t status   = buffer[13];
                        
                        double temp_flow_rate = raw_flow / 256.0;
                        double temp_kp_eff    = raw_kp / 256.0;
                        double temp_ki_eff    = raw_ki / 256.0;
                        double temp_kd_eff    = raw_kd / 256.0;
                        double temp_u_control = raw_u / 256.0;
                        double temp_temp_pt100 = raw_temp / 256.0;
                        
                        portENTER_CRITICAL(&flowMux);
                        g_flow_rate   = temp_flow_rate;
                        g_kp_eff      = temp_kp_eff;
                        g_ki_eff      = temp_ki_eff;
                        g_kd_eff      = temp_kd_eff;
                        g_u_control   = temp_u_control;
                        g_temperature = temp_temp_pt100;
                        g_fpga_status = status;
                        portEXIT_CRITICAL(&flowMux);

                        // Imprimir telemetría decodificada en Monitor Serie para depuración
                        Serial.printf("[FPGA UART] Caudal: %.3f L/min | Temp: %.2f °C | Kp: %.2f | Ki: %.2f | Kd: %.2f | U: %.2f | Status: 0x%02X\n",
                                      temp_flow_rate, temp_temp_pt100, temp_kp_eff, temp_ki_eff, temp_kd_eff, temp_u_control, status);
                    } else {
                        Serial.printf("UART CRC Mismatch! Calc: 0x%02X, Recv: 0x%02X\n", calc_crc, buffer[14]);
                    }
                    buf_index = 0;
                }
            }
        }
        vTaskDelay(pdMS_TO_TICKS(5));
    }
}

// Tarea FreeRTOS para sensores, cálculos fluidodinámicos e integracion con Firebase (1 Hz)
void TaskFirebase(void *pvParameters) {
    client.setInsecure(); // Omitir verificación SSL para velocidad y ahorro de RAM
    http.setReuse(true); // Persistencia de conexión HTTP para evitar memory leaks y TLS handshake timeout
    
    uint32_t last_time = millis();
    
    for (;;) {
        // 1. Obtener datos UART de FPGA (incluyendo PT100 Kalman)
        double current_flow;
        double current_kp;
        double current_ki;
        double current_kd;
        double current_u;
        uint8_t current_status;
        
        portENTER_CRITICAL(&flowMux);
        current_flow   = g_flow_rate;
        current_kp     = g_kp_eff;
        current_ki     = g_ki_eff;
        current_kd     = g_kd_eff;
        current_u      = g_u_control;
        current_status = g_fpga_status;
        portEXIT_CRITICAL(&flowMux);
        
        uint32_t now = millis();
        double dt = (now - last_time) / 1000.0;
        last_time = now;
        
        if (current_flow > 0.0) {
            g_total_volume += (current_flow / 60.0) * dt;
        }
        
        // 3. Evaluar estado de alerta
        bool fpga_ok = current_status & 0x01;
        bool fpga_warn = current_status & 0x02;
        bool fpga_alert = current_status & 0x04;
        
        if (current_flow > 25.0 || fpga_alert) {
            g_error_state = "ALERT_SYSTEM";
        } else if ((current_flow > 0.0 && g_temperature < 4.0) || fpga_warn) {
            g_error_state = "WARN_SYSTEM";
        } else {
            g_error_state = "OK";
        }
        
        if (WiFi.status() == WL_CONNECTED) {
            
            // 4. Calcular derivados
            FluidDerivatives fd = compute_derivatives(current_flow, g_temperature);
            
            // 5. Enviar telemetría a Firebase RTDB (HTTPS PATCH)
            String url = String(FIREBASE_HOST) + "meters/" + String(METER_ID) + "/telemetry.json";
            if (strlen(FIREBASE_AUTH) > 0 && strcmp(FIREBASE_AUTH, "firebase_db_secret_key_placeholder") != 0) {
                url += "?auth=" + String(FIREBASE_AUTH);
            }
            
            char json[1024];
            snprintf(json, sizeof(json),
                "{\"flow_lmin\":%.3f,\"kp\":%.3f,\"ki\":%.3f,\"kd\":%.3f,\"u_control\":%.3f,\"fpga_status\":%u,\"temperature\":%.2f,\"volume\":%.3f,\"error_state\":\"%s\",\"density\":%.3f,\"dynamic_visc\":%.8f,\"kinematic_visc\":%.8f,\"velocity\":%.4f,\"reynolds\":%.1f,\"friction_factor\":%.5f,\"pressure_drop\":%.3f,\"timestamp\":%u}",
                current_flow, current_kp, current_ki, current_kd, current_u, current_status, g_temperature, g_total_volume, g_error_state.c_str(), fd.density, fd.dynamic_visc, fd.kinematic_visc, fd.velocity, fd.reynolds, fd.friction_factor, fd.pressure_drop, now
            );
            
            http.begin(client, url);
            http.addHeader("Content-Type", "application/json");
            int httpCode = http.PATCH(json);
            http.end();
            
            // 6. Consultar Control de Válvula desde Firebase (HTTPS GET)
            String controlUrl = String(FIREBASE_HOST) + "meters/" + String(METER_ID) + "/control/valve.json";
            if (strlen(FIREBASE_AUTH) > 0 && strcmp(FIREBASE_AUTH, "firebase_db_secret_key_placeholder") != 0) {
                controlUrl += "?auth=" + String(FIREBASE_AUTH);
            }
            
            http.begin(client, controlUrl);
            int getCode = http.GET();
            if (getCode == HTTP_CODE_OK) {
                String payload = http.getString();
                payload.trim();
                if (payload == "true") {
                    g_valve_open = true;
                    digitalWrite(VALVE_PIN, HIGH);
                } else if (payload == "false") {
                    g_valve_open = false;
                    digitalWrite(VALVE_PIN, LOW);
                }
            }
            http.end();

            // 7. Consultar Setpoint desde Firebase y enviarlo al FPGA
            String setpointUrl = String(FIREBASE_HOST) + "meters/" + String(METER_ID) + "/control/setpoint.json";
            if (strlen(FIREBASE_AUTH) > 0 && strcmp(FIREBASE_AUTH, "firebase_db_secret_key_placeholder") != 0) {
                setpointUrl += "?auth=" + String(FIREBASE_AUTH);
            }
            http.begin(client, setpointUrl);
            int getCodeSp = http.GET();
            if (getCodeSp == HTTP_CODE_OK) {
                String payload = http.getString();
                payload.trim();
                if (payload != "null") {
                    float sp_val = payload.toFloat();
                    // Limitar entre 0 y 30 L/min
                    if (sp_val < 0.0) sp_val = 0.0;
                    if (sp_val > 30.0) sp_val = 30.0;
                    
                    uint16_t sp_q88 = (uint16_t)(sp_val * 256.0);
                    uint8_t pkt[4];
                    pkt[0] = 0xCC;
                    pkt[1] = (sp_q88 >> 8) & 0xFF;
                    pkt[2] = sp_q88 & 0xFF;
                    
                    // Calcular CRC-8 de los primeros 3 bytes
                    uint8_t crc = 0x00;
                    crc = crc8_maxim(pkt[0], crc);
                    crc = crc8_maxim(pkt[1], crc);
                    crc = crc8_maxim(pkt[2], crc);
                    pkt[3] = crc;
                    
                    Serial2.write(pkt, 4);
                }
            }
            http.end();
        } else {
            // Intentar reconectar si la red se cayó (no bloqueante)
            static uint32_t last_wifi_retry = 0;
            if (now - last_wifi_retry > 15000) {
                last_wifi_retry = now;
                Serial.println("[WIFI] Desconectado, intentando reconectar...");
                WiFi.disconnect();
                WiFi.begin(STA_SSID, STA_PASS);
            }
        }
        
        vTaskDelay(pdMS_TO_TICKS(1000)); // Repetir a 1 Hz
    }
}

void setup() {
    Serial.begin(115200);
    pinMode(VALVE_PIN, OUTPUT);
    digitalWrite(VALVE_PIN, g_valve_open ? HIGH : LOW);
    
    // Inicializar emulador de fugas HIL (Intercepción PWM FPGA -> Bomba)
    init_hil_leak_emulator();
    
    // Configuración robusta Wi-Fi para Hotspots móviles (2.4 GHz)
    WiFi.mode(WIFI_STA);
    WiFi.setSleep(false);
    WiFi.setAutoReconnect(true);
    WiFi.begin(STA_SSID, STA_PASS);
    Serial.print("Conectando a Wi-Fi");
    int attempts = 0;
    while (WiFi.status() != WL_CONNECTED && attempts < 20) {
        delay(500);
        Serial.print(".");
        attempts++;
    }
    
    if (WiFi.status() == WL_CONNECTED) {
        Serial.println("\nWi-Fi Conectado. IP: ");
        Serial.println(WiFi.localIP());
    } else {
        Serial.println("\n[WIFI] No se pudo conectar a Wi-Fi. Iniciando en modo Offline/Serial.");
    }
    
    // Crear tareas en FreeRTOS
    xTaskCreatePinnedToCore(TaskUART, "UART_Task", 4096, NULL, 3, NULL, 0);       // Núcleo 0
    xTaskCreatePinnedToCore(TaskFirebase, "Firebase_Task", 8192, NULL, 2, NULL, 1); // Núcleo 1
}

void loop() {
    // Actualización rápida de la salida PWM a la bomba (HIL)
    update_hil_pump_output();
    vTaskDelay(pdMS_TO_TICKS(10));
}

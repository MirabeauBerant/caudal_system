//=============================================================================
// arduino_fpga_emulator.ino — Emulador de FPGA (MAX 10) para pruebas HIL/IoT
//
// Proyecto : Caudalímetro Difuso Embebido en FPGA (Tesis)
// Módulo   : Emulador HIL de Hardware
//
// Descripción:
//   Simula el comportamiento de la FPGA en el caudalímetro híbrido Fuzzy-FOPID.
//   Calcula dinámicamente la respuesta del caudal y la sintonización de ganancias,
//   y envía tramas UART de 13 bytes a la ESP32 a 115200 baudios.
//
// Conexión:
//   Arduino TX (Pin 1 / TX1) ──> ESP32 RX2 (GPIO16)
//   Arduino GND             ──> ESP32 GND
//=============================================================================

#include <Arduino.h>

// Parámetros base del controlador FOPID
const float KP_BASE = 1.50f;
const float KI_BASE = 0.80f;
const float KD_BASE = 0.30f;

// Variables de estado del sistema (Simuladas en punto flotante)
float sim_flow = 0.0f;       // Caudal simulado (L/min)
float sim_setpoint = 5.0f;   // Setpoint activo (L/min)
float sim_kp = KP_BASE;      // Ganancia Kp efectiva
float sim_ki = KI_BASE;      // Ganancia Ki efectiva
float sim_kd = KD_BASE;      // Ganancia Kd efectiva
float sim_u = 0.0f;          // Acción de control FOPID
uint8_t sim_status = 0x01;   // Status byte: 0x01=OK, 0x02=WARN, 0x04=ALERT

// Variables de tiempo
unsigned long last_transmission_ms = 0;
unsigned long last_setpoint_change_ms = 0;
int setpoint_stage = 0;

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

// Convertir flotante a punto fijo Q8.8 (16 bits con/sin signo)
int16_t float_to_q88(float val) {
    return (int16_t)(val * 256.0f);
}

void setup() {
    // Iniciar comunicación UART a 115200 (coincide con la ESP32)
    Serial.begin(115200);
}

void loop() {
    unsigned long now = millis();

    // 1. Ciclo de cambios del Setpoint cada 30 segundos
    if (now - last_setpoint_change_ms >= 30000) {
        last_setpoint_change_ms = now;
        setpoint_stage = (setpoint_stage + 1) % 5;
        
        switch (setpoint_stage) {
            case 0: sim_setpoint = 5.0f;  break;
            case 1: sim_setpoint = 12.0f; break;
            case 2: sim_setpoint = 25.0f; break; // Caudal alto
            case 3: sim_setpoint = 0.0f;  break; // Apagado
            case 4: sim_setpoint = 8.0f;  break;
        }
    }

    // 2. Modelo dinámico de la Planta (Planta hidráulica + Válvula)
    // El caudal simula una convergencia lenta (primer orden) al setpoint
    // Agregar un poco de ruido de alta frecuencia para emular el sensor real
    float noise = (random(-100, 100) / 1000.0f);
    
    if (sim_setpoint > 0.1f) {
        // Dinámica de llenado/convergencia (filtro de primer orden)
        sim_flow += 0.08f * (sim_setpoint - sim_flow) + noise;
        if (sim_flow < 0.0f) sim_flow = 0.0f;
    } else {
        // Dinámica de apagado
        sim_flow += 0.15f * (0.0f - sim_flow) + noise;
        if (sim_flow < 0.05f) sim_flow = 0.0f;
    }

    // 3. Simulación del Lazo de Control (Fuzzy-FOPID)
    float error = sim_setpoint - sim_flow;
    float abs_error = abs(error);

    // Ajuste de ganancias simulando el Supervisor Difuso (Gain Scheduler)
    if (abs_error > 5.0f) {
        // Error grande: Incrementa Kp y Ki para acelerar la respuesta
        sim_kp = KP_BASE + 0.8f;
        sim_ki = KI_BASE + 0.4f;
        sim_kd = KD_BASE - 0.1f;
    } else if (abs_error > 1.5f) {
        // Error moderado
        sim_kp = KP_BASE + 0.3f;
        sim_ki = KI_BASE + 0.15f;
        sim_kd = KD_BASE + 0.05f;
    } else {
        // Error pequeño (Régimen estable): Retorna a base
        sim_kp = KP_BASE + (error * 0.1f);
        sim_ki = KI_BASE;
        sim_kd = KD_BASE;
    }

    // Calcular la acción de control U simulada
    sim_u = (sim_kp * error) + (sim_ki * error * 0.5f); // PID simplificado
    
    // Limitar control u a rangos lógicos
    if (sim_u > 30.0f) sim_u = 30.0f;
    if (sim_u < -10.0f) sim_u = -10.0f;

    // 4. Diagnóstico y Estado
    if (sim_flow > 24.0f) {
        sim_status = 0x04; // ALERT (Sobreflujo)
    } else if (abs_error > 4.0f && sim_setpoint > 0.0f) {
        sim_status = 0x02; // WARN (Error de seguimiento alto)
    } else {
        sim_status = 0x01; // OK
    }

    // 5. Enviar telemetría UART cada 1 segundo (1 Hz)
    if (now - last_transmission_ms >= 1000) {
        last_transmission_ms = now;

        // Construir paquete de 13 bytes
        uint8_t pkt[13];
        
        // Conversión a Q8.8
        int16_t q_flow = float_to_q88(sim_flow);
        int16_t q_kp   = float_to_q88(sim_kp);
        int16_t q_ki   = float_to_q88(sim_ki);
        int16_t q_kd   = float_to_q88(sim_kd);
        int16_t q_u    = float_to_q88(sim_u);

        pkt[0]  = 0xAA;                   // Cabecera
        pkt[1]  = (q_flow >> 8) & 0xFF;   // Caudal MSB
        pkt[2]  = q_flow & 0xFF;          // Caudal LSB
        pkt[3]  = (q_kp >> 8) & 0xFF;     // Kp MSB
        pkt[4]  = q_kp & 0xFF;            // Kp LSB
        pkt[5]  = (q_ki >> 8) & 0xFF;     // Ki MSB
        pkt[6]  = q_ki & 0xFF;            // Ki LSB
        pkt[7]  = (q_kd >> 8) & 0xFF;     // Kd MSB
        pkt[8]  = q_kd & 0xFF;            // Kd LSB
        pkt[9]  = (q_u >> 8) & 0xFF;      // U MSB
        pkt[10] = q_u & 0xFF;             // U LSB
        pkt[11] = sim_status;             // Status byte
        
        // Calcular CRC de los primeros 12 bytes
        uint8_t crc = 0x00;
        for (int b = 0; b < 12; b++) {
            crc = crc8_maxim(pkt[b], crc);
        }
        pkt[12] = crc;                    // CRC8

        // Transmitir trama por puerto serial
        Serial.write(pkt, 13);
    }

    delay(10); // Breve espera para estabilidad del loop
}

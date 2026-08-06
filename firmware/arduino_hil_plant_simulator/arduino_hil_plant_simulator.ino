//=============================================================================
// arduino_hil_plant_simulator.ino — Simulador HIL Físico de Planta Hidráulica
//
// Proyecto : Caudalímetro Difuso Embebido en FPGA (Tesis)
// Módulo   : Simulador de Planta en Lazo Cerrado
//
// Descripción:
//   Simula el comportamiento físico de la electroválvula de bola y del sensor
//   de caudal YF-S201. Lee la señal PWM del controlador de la FPGA y genera
//   los pulsos de frecuencia correspondientes hacia la entrada de la FPGA.
//
// Conexiones:
//   Arduino Pin 2 (INT0)  <── Conectar a FPGA PIN_114 (o_valve_pwm)
//   Arduino Pin 9 (Out)   ──> Conectar a FPGA PIN_119 (i_sensor)
//   Arduino GND           ─── Conectar a FPGA GND
//=============================================================================

#include <Arduino.h>

// Definición de Pines
const int PWM_INPUT_PIN = 2;   // Entrada de señal PWM de FPGA (con interrupción)
const int PULSE_OUT_PIN = 9;   // Salida de pulsos del sensor YF-S201 simulado

// Constantes físicas del sensor YF-S201
// Frecuencia (Hz) = 7.5 * Q (L/min) - 3 (para Q > 0.4 L/min)
const float SENSOR_K = 7.5f;
const float SENSOR_OFFSET = 3.0f;
const float MAX_FLOW_LMIN = 30.0f;

// Variables de medición de PWM (Mapeo de la electroválvula)
volatile unsigned long pulse_start_us = 0;
volatile unsigned long pulse_high_us = 1500; // Por defecto a la mitad (1.5 ms)
volatile bool new_pwm_flag = false;

// Variables de estado del modelo físico
float valve_opening = 0.0f;   // Apertura de la válvula (0.0 a 1.0)
float flow_actual = 0.0f;     // Caudal simulado de la tubería (L/min)
float sensor_freq = 0.0f;     // Frecuencia resultante (Hz)

// Variables de temporización
unsigned long last_model_update_ms = 0;
unsigned long last_toggle_us = 0;
unsigned long last_debug_print_ms = 0;
bool pulse_state = false;

// ISR (Interrupt Service Routine) para leer el PWM de la FPGA sin bloqueo
void pwm_interrupt_handler() {
    if (digitalRead(PWM_INPUT_PIN) == HIGH) {
        pulse_start_us = micros();
    } else {
        pulse_high_us = micros() - pulse_start_us;
        new_pwm_flag = true;
    }
}

void setup() {
    Serial.begin(115200); // Para monitoreo del simulador vía USB
    
    pinMode(PWM_INPUT_PIN, INPUT_PULLUP);
    pinMode(PULSE_OUT_PIN, OUTPUT);
    digitalWrite(PULSE_OUT_PIN, LOW);
    
    // Configurar interrupción en cambio de estado del pin PWM
    attachInterrupt(digitalPinToInterrupt(PWM_INPUT_PIN), pwm_interrupt_handler, CHANGE);
    
    Serial.println("[HIL] Simulador de Planta Hidráulica YF-S201 iniciado.");
    Serial.println("[HIL] Conecta Pin 2 a FPGA PIN_114 y Pin 9 a FPGA PIN_119.");
}

void loop() {
    unsigned long now_ms = millis();
    unsigned long now_us = micros();

    // 1. Actualización del modelo físico de la planta (Cada 10 ms -> 100 Hz)
    if (now_ms - last_model_update_ms >= 10) {
        last_model_update_ms = now_ms;
        
        // Convertir ancho de pulso PWM a apertura de la válvula (0.0 a 1.0)
        // El PWM estándar de servo SG90 va de 1000 us (0º, cerrado) a 2000 us (180º, abierto)
        long current_pulse = pulse_high_us;
        
        // Filtrar ruidos espurios o faltas de señal
        if (current_pulse < 800 || current_pulse > 2200) {
            valve_opening = 0.0f; // Válvula cerrada ante fallos
        } else {
            valve_opening = (current_pulse - 1000) / 1000.0f;
            if (valve_opening < 0.0f) valve_opening = 0.0f;
            if (valve_opening > 1.0f) valve_opening = 1.0f;
        }

        // Dinámica del sistema hidráulico (Filtro de primer orden / Inercia de fluido)
        // El caudal responde gradualmente a la apertura de la válvula
        float flow_target = valve_opening * MAX_FLOW_LMIN;
        
        // Constante de tiempo de la tubería: ~0.8 segundos de asentamiento
        flow_actual += 0.04f * (flow_target - flow_actual);
        if (flow_actual < 0.05f) flow_actual = 0.0f;

        // Calcular la frecuencia según la ecuación real del YF-S201
        if (flow_actual > 0.4f) {
            sensor_freq = (SENSOR_K * flow_actual) - SENSOR_OFFSET;
        } else {
            sensor_freq = 0.0f;
        }
    }

    // 2. Generación del tren de pulsos (Frecuencia YF-S201) de manera no bloqueante
    if (sensor_freq > 0.5f) {
        // Calcular medio periodo en microsegundos
        unsigned long half_period_us = 500000.0f / sensor_freq;
        
        if (now_us - last_toggle_us >= half_period_us) {
            last_toggle_us = now_us;
            pulse_state = !pulse_state;
            digitalWrite(PULSE_OUT_PIN, pulse_state ? HIGH : LOW);
        }
    } else {
        digitalWrite(PULSE_OUT_PIN, LOW);
    }

    // 3. Impresión de diagnóstico USB (Cada 500 ms)
    if (now_ms - last_debug_print_ms >= 500) {
        last_debug_print_ms = now_ms;
        
        Serial.print("PWM FPGA (us): ");
        Serial.print(pulse_high_us);
        Serial.print(" | Apertura Válvula: ");
        Serial.print(valve_opening * 100.0f, 1);
        Serial.print("% | Caudal Sim (L/min): ");
        Serial.print(flow_actual, 2);
        Serial.print(" | Freq Out (Hz): ");
        Serial.println(sensor_freq, 1);
    }
}

/*
 * hil_leak_emulator.h — Módulo de Emulación de Fugas y Perturbaciones HIL para ESP32
 * 
 * Propósito: 
 * Intercepta la salida PWM enviada por la FPGA (sin consumir LUTs en la FPGA)
 * y la aplica a la bomba real aplicando un factor de atenuación (alpha) para simular
 * fugas/pérdidas de presión en el lazo hidráulico.
 */

#ifndef HIL_LEAK_EMULATOR_H
#define HIL_LEAK_EMULATOR_H

#include <Arduino.h>

// Definición de Pines para Intercepción HIL
#define FPGA_PWM_IN_PIN   34    // Entrada GPIO (Input Only) que lee el PWM de la FPGA
#define PUMP_PWM_OUT_PIN  13    // Salida PWM del ESP32 hacia el MOSFET/Driver de la Bomba

// Configuración LEDC (PWM Output en ESP32)
#define LEDC_CHANNEL_0    0
#define LEDC_TIMER_13_BIT 13    // Resolución 0..8191
#define LEDC_BASE_FREQ    50    // 50 Hz para bomba/servo

// Variables Globales HIL
static volatile bool g_hil_leak_active = false;
static volatile float g_hil_attenuation_factor = 0.60; // 40% de pérdida por defecto

static volatile uint32_t g_last_high_us = 0;
static volatile uint32_t g_last_period_us = 20000; // 20 ms nominal
static volatile uint32_t g_rise_timestamp = 0;

// Interrupt Service Routine para medir ciclo de trabajo de la FPGA
static void IRAM_ATTR fpga_pwm_isr() {
    uint32_t now = micros();
    if (digitalRead(FPGA_PWM_IN_PIN) == HIGH) {
        g_last_period_us = now - g_rise_timestamp;
        g_rise_timestamp = now;
    } else {
        g_last_high_us = now - g_rise_timestamp;
    }
}

inline void init_hil_leak_emulator() {
    pinMode(FPGA_PWM_IN_PIN, INPUT);
    attachInterrupt(digitalPinToInterrupt(FPGA_PWM_IN_PIN), fpga_pwm_isr, CHANGE);

    // Configurar canal PWM de salida del ESP32 (API v3.x)
    ledcAttach(PUMP_PWM_OUT_PIN, LEDC_BASE_FREQ, LEDC_TIMER_13_BIT);
}

// Tarea periódica de actualización HIL (ejecutar a 50 Hz o en loop)
inline void update_hil_pump_output() {
    if (g_last_period_us == 0) return;

    float duty_cycle = (float)g_last_high_us / (float)g_last_period_us;
    if (duty_cycle < 0.0f) duty_cycle = 0.0f;
    if (duty_cycle > 1.0f) duty_cycle = 1.0f;

    // Si la emulación de fuga está activa, aplicamos atenuación
    if (g_hil_leak_active) {
        duty_cycle *= g_hil_attenuation_factor;
    }

    uint32_t duty_raw = (uint32_t)(duty_cycle * 8191.0f);
    ledcWrite(PUMP_PWM_OUT_PIN, duty_raw);
}

// Funciones de control de pruebas HIL
inline void set_hil_leak(bool enable, float attenuation = 0.60f) {
    g_hil_leak_active = enable;
    g_hil_attenuation_factor = attenuation;
}

#endif // HIL_LEAK_EMULATOR_H

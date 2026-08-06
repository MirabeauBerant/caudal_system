//=============================================================================
// fpga_comm.cpp — Implementación de la comunicación UART con FPGA
//=============================================================================

#include "fpga_comm.h"
#include "pulse_gen.h"
#include <math.h>

void FpgaComm::begin(HardwareSerial& serial, int rxPin, int txPin, uint32_t baud) {
    m_serial = &serial;
    m_serial->begin(baud, SERIAL_8N1, rxPin, txPin);
    m_rxCount      = 0;
    m_lastByteMs   = 0;
    m_historyHead  = 0;
    m_historyCount = 0;
    m_totalReadings = 0;
}

uint8_t FpgaComm::crc8_maxim(uint8_t data_in, uint8_t crc_in) {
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

uint8_t FpgaComm::calc_packet_crc(const uint8_t* pkt) {
    uint8_t crc = 0x00;
    for (int b = 0; b < 12; b++) {
        crc = crc8_maxim(pkt[b], crc);
    }
    return crc;
}

void FpgaComm::update() {
    if (!m_serial) return;

    while (m_serial->available()) {
        uint8_t b = m_serial->read();

        // Sincronización por timeout: si pasan >100 ms entre bytes,
        // el byte probablemente pertenece a otra trama → reiniciar.
        if (millis() - m_lastByteMs > 100) {
            m_rxCount = 0;
        }
        m_lastByteMs = millis();

        if (m_rxCount == 0) {
            if (b == 0xAA) {
                m_rxBuffer[m_rxCount++] = b;
            }
        } else {
            m_rxBuffer[m_rxCount++] = b;

            if (m_rxCount == 13) {
                uint8_t calc_crc = calc_packet_crc(m_rxBuffer);
                if (calc_crc == m_rxBuffer[12]) {
                    FpgaReading r;
                    r.raw       = ((uint16_t)m_rxBuffer[1] << 8) | m_rxBuffer[2];
                    r.kp_raw    = ((uint16_t)m_rxBuffer[3] << 8) | m_rxBuffer[4];
                    r.ki_raw    = ((uint16_t)m_rxBuffer[5] << 8) | m_rxBuffer[6];
                    r.kd_raw    = ((uint16_t)m_rxBuffer[7] << 8) | m_rxBuffer[8];
                    r.u_raw     = (int16_t)(((uint16_t)m_rxBuffer[9] << 8) | m_rxBuffer[10]);
                    r.status    = m_rxBuffer[11];
                    r.flowLmin  = q88ToFloat(r.raw);
                    r.timestampMs = millis();
                    r.valid     = true;

                    pushReading(r);
                }
                m_rxCount = 0;
            }
        }
    }
}

FpgaReading FpgaComm::getLatest() const {
    if (m_historyCount == 0) {
        return {0, 0.0f, 0, 0, 0, 0, 0, 0, false};
    }
    int idx = (m_historyHead - 1 + HISTORY_SIZE) % HISTORY_SIZE;
    return m_history[idx];
}

FpgaReading FpgaComm::getHistory(int index) const {
    if (index < 0 || index >= m_historyCount) {
        return {0, 0.0f, 0, 0, 0, 0, 0, 0, false};
    }
    int idx = (m_historyHead - 1 - index + HISTORY_SIZE * 2) % HISTORY_SIZE;
    return m_history[idx];
}

void FpgaComm::clearHistory() {
    m_historyHead  = 0;
    m_historyCount = 0;
    m_rxCount      = 0;
}

bool FpgaComm::waitForReading(uint32_t timeoutMs) {
    uint32_t countBefore = m_totalReadings;
    uint32_t start = millis();
    while ((millis() - start) < timeoutMs) {
        update();
        if (m_totalReadings > countBefore) {
            return true;
        }
        delay(1);  // Ceder CPU brevemente.
    }
    return false;
}

bool FpgaComm::waitForReadingWithPulses(PulseGenerator& gen, uint32_t timeoutMs) {
    uint32_t countBefore = m_totalReadings;
    uint32_t start = millis();
    while ((millis() - start) < timeoutMs) {
        gen.update();
        update();
        if (m_totalReadings > countBefore) {
            return true;
        }
    }
    return false;
}

float FpgaComm::getAverage(int numSamples) const {
    int count = min(numSamples, m_historyCount);
    if (count == 0) return 0.0f;

    float sum = 0.0f;
    for (int i = 0; i < count; i++) {
        sum += getHistory(i).flowLmin;
    }
    return sum / (float)count;
}

float FpgaComm::getStdDev(int numSamples) const {
    int count = min(numSamples, m_historyCount);
    if (count < 2) return 0.0f;

    float avg = getAverage(count);
    float sumSq = 0.0f;
    for (int i = 0; i < count; i++) {
        float diff = getHistory(i).flowLmin - avg;
        sumSq += diff * diff;
    }
    return sqrtf(sumSq / (float)(count - 1));
}

void FpgaComm::pushReading(const FpgaReading& reading) {
    m_history[m_historyHead] = reading;
    m_historyHead = (m_historyHead + 1) % HISTORY_SIZE;
    if (m_historyCount < HISTORY_SIZE) {
        m_historyCount++;
    }
    m_totalReadings++;
}

#include <Arduino.h>

#define RXD2 16
#define TXD2 17

uint8_t crc8(uint8_t crc, uint8_t data) {
    uint8_t n_crc = crc ^ data;
    for (int i = 0; i < 8; i++) {
        if (n_crc & 0x80)
            n_crc = (n_crc << 1) ^ 0x31;
        else
            n_crc = n_crc << 1;
    }
    return n_crc;
}

enum State { IDLE, WAIT_D0, WAIT_D1, WAIT_D2, WAIT_D3, WAIT_CRC };
State state = IDLE;
uint8_t buffer[4];
uint8_t packet_crc = 0;

void setup() {
    Serial.begin(115200);
    Serial2.begin(19200, SERIAL_8N1, RXD2, TXD2);
}

void loop() {
    while (Serial2.available() > 0) {
        uint8_t r = Serial2.read();
        switch (state) {
            case IDLE:
                if (r == 0xAA) {
                    state = WAIT_D0;
                    packet_crc = crc8(0, 0xAA);
                }
                break;
            case WAIT_D0:
                buffer[0] = r;
                packet_crc = crc8(packet_crc, r);
                state = WAIT_D1;
                break;
            case WAIT_D1:
                buffer[1] = r;
                packet_crc = crc8(packet_crc, r);
                state = WAIT_D2;
                break;
            case WAIT_D2:
                buffer[2] = r;
                packet_crc = crc8(packet_crc, r);
                state = WAIT_D3;
                break;
            case WAIT_D3:
                buffer[3] = r;
                packet_crc = crc8(packet_crc, r);
                state = WAIT_CRC;
                break;
            case WAIT_CRC:
                if (r == packet_crc) {
                    int32_t temp_q16 = ((int32_t)buffer[3] << 24) |
                                       ((int32_t)buffer[2] << 16) |
                                       ((int32_t)buffer[1] << 8)  |
                                       buffer[0];
                    float temp = (float)temp_q16 / 65536.0;
                    Serial.printf("Temp: %.2f C\n", temp);
                } else {
                    Serial.println("CRC Error");
                }
                state = IDLE;
                break;
        }
    }
}

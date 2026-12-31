#include <stdint.h>

int main(void) {
    volatile uint8_t msg[32];
    for (int i = 0; i < 32; i++) {
        msg[i] = (uint8_t)((i * 17 + 5) & 0xFF);
    }
    uint32_t crc = 0xFFFFFFFFu;
    for (int i = 0; i < 32; i++) {
        crc ^= msg[i];
        for (int b = 0; b < 8; b++) {
            if (crc & 1u)
                crc = (crc >> 1) ^ 0xEDB88320u;
            else
                crc = (crc >> 1);
        }
    }
    return (int)(~crc & 0xFFFF);
}

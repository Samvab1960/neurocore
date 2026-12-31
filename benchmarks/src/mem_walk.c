#include <stdint.h>

#define SZ 128

int main(void) {
    volatile int buf[SZ];
    for (int i = 0; i < SZ; i++) {
        buf[i] = (i * 3) ^ 0x5A;
    }
    int sum = 0;
    for (int pass = 0; pass < 4; pass++) {
        for (int i = 0; i < SZ; i += 2) {
            sum += buf[i];
            buf[i] = buf[i] + pass;
        }
    }
    return sum & 0xFFFF;
}

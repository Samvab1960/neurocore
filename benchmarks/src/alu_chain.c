#include <stdint.h>

int main(void) {
    volatile int x = 13;
    volatile int y = 29;
    int a = x, b = y, c = 7, d = 11;
    for (int i = 0; i < 120; i++) {
        a = (a + b) ^ (c << 2);
        b = (b - d) + (a >> 1);
        c = (c ^ a) + (b & 0xFF);
        d = (d + c) ^ (a + i);
    }
    return (a ^ b ^ c ^ d) & 0xFFFF;
}

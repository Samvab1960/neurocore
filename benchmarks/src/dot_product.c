#include <stdint.h>

#define LEN 64

int main(void) {
    volatile int v1[LEN], v2[LEN];
    for (int i = 0; i < LEN; i++) {
        v1[i] = i + 1;
        v2[i] = (LEN - i);
    }
    int acc = 0;
    for (int r = 0; r < 5; r++) {
        for (int i = 0; i < LEN; i++) {
            acc += v1[i] * v2[i];
        }
    }
    return acc & 0xFFFF;
}

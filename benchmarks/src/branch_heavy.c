#include <stdint.h>

int main(void) {
    volatile int acc = 0;
    for (int i = 0; i < 200; i++) {
        if ((i & 3) == 0) {
            acc += i;
        } else if ((i % 5) == 0) {
            acc -= (i >> 1);
        } else {
            acc += 3;
        }
    }
    return acc;
}

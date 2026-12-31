#include <stdint.h>

#define N 20

int main(void) {
    volatile int a[N] = {20, 3, 15, 8, 19, 1, 14, 7, 18, 2, 13, 6, 17, 4, 12, 9, 16, 5, 11, 10};
    for (int i = 0; i < N - 1; i++) {
        for (int j = 0; j < N - 1 - i; j++) {
            if (a[j] > a[j + 1]) {
                int t = a[j];
                a[j] = a[j + 1];
                a[j + 1] = t;
            }
        }
    }
    return a[0] + a[N - 1]; /* Expected: 1 + 20 = 21 */
}

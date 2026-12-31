#include <stdint.h>

#define N 4

int main(void) {
    int A[N][N] = {
        {1, 2, 3, 4},
        {5, 6, 7, 8},
        {9, 10, 11, 12},
        {13, 14, 15, 16}
    };
    int B[N][N] = {
        {2, 0, 1, 3},
        {1, 2, 0, 4},
        {3, 1, 2, 0},
        {0, 4, 3, 2}
    };
    volatile int C[N][N];
    int checksum = 0;

    for (int i = 0; i < N; i++) {
        for (int j = 0; j < N; j++) {
            int sum = 0;
            for (int k = 0; k < N; k++) {
                sum += A[i][k] * B[k][j];
            }
            C[i][j] = sum;
            checksum += C[i][j];
        }
    }
    return checksum;
}

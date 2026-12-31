#include <stdint.h>

static void swap(volatile int *a, volatile int *b) {
    int t = *a;
    *a = *b;
    *b = t;
}

static int partition(volatile int arr[], int low, int high) {
    int pivot = arr[high];
    int i = low - 1;
    for (int j = low; j < high; j++) {
        if (arr[j] <= pivot) {
            i++;
            swap(&arr[i], &arr[j]);
        }
    }
    swap(&arr[i + 1], &arr[high]);
    return i + 1;
}

static void qsort_rec(volatile int arr[], int low, int high) {
    if (low < high) {
        int pi = partition(arr, low, high);
        qsort_rec(arr, low, pi - 1);
        qsort_rec(arr, pi + 1, high);
    }
}

int main(void) {
    volatile int arr[24] = {
        42, 7, 19, 88, 3, 55, 12, 91, 34, 16, 67, 25,
        8, 73, 49, 2, 61, 14, 99, 27, 5, 38, 77, 11
    };
    qsort_rec(arr, 0, 23);
    return arr[0] * 100 + arr[23]; /* Expected: 2*100 + 99 = 299 */
}

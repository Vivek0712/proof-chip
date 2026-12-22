/* Bubble-sorts 12 numbers in place and returns how many swaps it made. */
#define N 12

unsigned int out[N] = {42, 7, 19, 88, 3, 61, 25, 14, 99, 1, 56, 33};

int main(void)
{
    int swaps = 0;
    for (int i = 0; i < N - 1; i++)
        for (int j = 0; j < N - 1 - i; j++)
            if (out[j] > out[j + 1]) {
                unsigned int t = out[j];
                out[j] = out[j + 1];
                out[j + 1] = t;
                swaps++;
            }
    return swaps;
}

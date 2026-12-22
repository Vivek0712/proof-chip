/* Fills fib[] with fib(0..19) and returns a checksum of the stored values.
 * sim/tb_prog.v computes the same values on its own and compares them. */
#define N 20

unsigned int fib[N];

/* Rotate left by one, then xor, so the order of the values matters too. */
static unsigned int checksum(const unsigned int *v, int n)
{
    unsigned int c = 0;
    for (int i = 0; i < n; i++)
        c = ((c << 1) | (c >> 31)) ^ v[i];
    return c;
}

int main(void)
{
    fib[0] = 0;
    fib[1] = 1;
    for (int i = 2; i < N; i++)
        fib[i] = fib[i - 1] + fib[i - 2];
    return (int)checksum(fib, N);
}

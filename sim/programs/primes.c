/* Sieve of Eratosthenes up to 100, with additions only (RV32I has no multiply).
 * Writes the primes to out[] and returns how many it found. */
#define LIMIT 100

static unsigned char composite[LIMIT + 1];
unsigned int out[30];

int main(void)
{
    int count = 0;
    for (int p = 2; p <= LIMIT; p++) {
        if (composite[p])
            continue;
        out[count++] = p;
        for (int m = p + p; m <= LIMIT; m += p)
            composite[m] = 1;
    }
    return count;
}

/* Suite firmware for the Tang Nano 4K: runs fib, sort and primes in turn,
 * prints each program's M2 report text, checks the results and returns the
 * LED code (docs/gowin.md section 4):
 *   0 = all passed, 1 = fib, 2 = sort, 3 = primes failed first.
 * crt0.S writes the code to LEDS, sets DONE and halts.
 *
 * The programs and reports are the unchanged files in sim/programs/ and
 * sim/fpga/report_*.c, compiled with -Dmain=NAME_main, -Dreport=report_NAME
 * and, for sort and primes, -Dout=NAME_out (build.sh).
 *
 * SUITE_TRAP: after the summary line, execute an illegal instruction instead
 * of returning, so the SoC reports fault (LED: 4 pulses). Negative test. */
#include "uart.h"
#include "expected.h"

extern unsigned int fib[FIB_N];
extern unsigned int sort_out[SORT_N];
extern unsigned int primes_out[30];

int  fib_main(void);
int  sort_main(void);
int  primes_main(void);
void report_fib(int result);
void report_sort(int result);
void report_primes(int result);

static const unsigned int fib_want[FIB_N]     = FIB_OUT;
static const unsigned int sort_want[SORT_N]   = SORT_OUT;
static const unsigned int primes_want[]       = PRIMES_OUT;

static int same(const unsigned int *a, const unsigned int *b, int n)
{
    for (int i = 0; i < n; i++)
        if (a[i] != b[i])
            return 0;
    return 1;
}

int suite_main(void)
{
    int code = 0;
    int r;

    r = fib_main();
    report_fib(r);
    if (!((unsigned int)r == FIB_A0 && same(fib, fib_want, FIB_N)) && !code)
        code = 1;

    r = sort_main();
    report_sort(r);
    if (!((unsigned int)r == SORT_SWAPS && same(sort_out, sort_want, SORT_N)) && !code)
        code = 2;

    r = primes_main();
    report_primes(r);
    if (!((unsigned int)r == PRIMES_COUNT &&
          same(primes_out, primes_want, sizeof primes_want / sizeof primes_want[0])) &&
        !code)
        code = 3;

    static const char *const names[] = {"", "fib", "sort", "primes"};
    if (code == 0) {
        uart_puts("suite PASS\r\n");
    } else {
        uart_puts("suite FAIL ");
        uart_puts(names[code]);
        uart_puts("\r\n");
    }
#ifdef SUITE_TRAP
    __asm__ volatile (".word 0");       /* illegal instruction */
#endif
    return code;
}

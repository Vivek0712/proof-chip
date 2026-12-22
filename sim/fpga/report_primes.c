#include "uart.h"

extern unsigned int out[30];            /* sim/programs/primes.c */

void report(int result)
{
    uart_puts("primes count=");
    uart_put_unsigned(result);
    uart_puts("\r\n");
    uart_put_list("primes out=", out, result);
}

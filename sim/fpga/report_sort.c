#include "uart.h"

extern unsigned int out[12];            /* sim/programs/sort.c */

void report(int result)
{
    uart_puts("sort swaps=");
    uart_put_unsigned(result);
    uart_puts("\r\n");
    uart_put_list("sort out=", out, 12);
}

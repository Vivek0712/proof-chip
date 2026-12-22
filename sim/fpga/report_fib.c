#include "uart.h"

void report(int result)
{
    uart_puts("fib a0=");
    uart_put_unsigned(result);
    uart_puts("\r\n");
}

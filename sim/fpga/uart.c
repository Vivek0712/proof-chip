#include "uart.h"

#define UART_DATA   (*(volatile unsigned int *)0x10000000)
#define UART_STATUS (*(volatile unsigned int *)0x10000004)
#define TX_BUSY     1u

void uart_putc(char c)
{
    while (UART_STATUS & TX_BUSY)       /* a write while busy would be lost */
        ;
    UART_DATA = (unsigned char)c;
}

void uart_puts(const char *s)
{
    while (*s)
        uart_putc(*s++);
}

/* RV32I has no divide, so count how often each power of ten fits. */
void uart_put_unsigned(unsigned int value)
{
    static const unsigned int powers[] = {
        1000000000, 100000000, 10000000, 1000000, 100000, 10000, 1000, 100, 10
    };
    int started = 0;

    for (unsigned int i = 0; i < sizeof powers / sizeof powers[0]; i++) {
        char digit = '0';
        while (value >= powers[i]) {
            value -= powers[i];
            digit++;
        }
        if (digit != '0')
            started = 1;
        if (started)
            uart_putc(digit);
    }
    uart_putc((char)('0' + value));
}

void uart_put_list(const char *name, const unsigned int *values, int count)
{
    uart_puts(name);
    for (int i = 0; i < count; i++) {
        if (i > 0)
            uart_putc(' ');
        uart_put_unsigned(values[i]);
    }
    uart_puts("\r\n");
}

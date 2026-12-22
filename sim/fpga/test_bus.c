/* Hardware test, not a demo program: checks the register map of proofchip_soc
 * (docs/fpga.md section 4) and ends with a bus error. The testbench expects
 * "bus errors=0", the LED pattern 01101, the red LED on and the green LED off. */
#include "uart.h"

#define REG(addr)   (*(volatile unsigned int *)(addr))
#define REG8(addr)  (*(volatile unsigned char *)(addr))

#define UART_DATA   0x10000000
#define UART_STATUS 0x10000004
#define LEDS        0x10000008
#define DONE        0x1000000c

static volatile unsigned int word;

int main(void)
{
    int errors = 0;

    /* Byte lanes in RAM */
    word = 0x11223344;
    ((volatile unsigned char *)&word)[2] = 0xab;
    errors += word != 0x11ab3344;
    ((volatile unsigned short *)&word)[0] = 0xcdef;
    errors += word != 0x11abcdef;

    /* LEDS: only bits [4:0], only byte lane 0 */
    errors += REG(LEDS) != 0;
    REG(LEDS) = 0xffffffed;
    errors += REG(LEDS) != 0x0d;
    REG8(LEDS + 1) = 0xff;
    errors += REG(LEDS) != 0x0d;

    /* DONE: reads back, and writing 0 has no effect */
    errors += REG(DONE) != 0;
    REG(DONE) = 0;
    errors += REG(DONE) != 0;

    /* A lane 1 write to UART_DATA sends nothing; a write while busy is lost */
    REG8(UART_DATA + 1) = '?';
    errors += REG(UART_STATUS) != 0;
    REG(UART_DATA) = '>';
    errors += REG(UART_STATUS) != 1;
    REG(UART_DATA) = '?';
    errors += REG(UART_DATA) != 0;
    REG(UART_STATUS) = 0;
    errors += REG(UART_STATUS) != 1;
    return errors;
}

void report(int result)
{
    unsigned int first = REG(0);

    /* Unmapped: reads 0, ignores writes, and does not alias RAM or I/O. */
    REG(0x00002000) = 0x12345678;
    REG(0x10000018) = 0;
    result += REG(0x00002000) != 0;
    result += REG(0x10000018) != 0;
    result += REG(0x80000000) != 0;
    result += REG(0) != first;
    result += REG(LEDS) != 0x0d;

    uart_puts("bus errors=");
    uart_put_unsigned(result);
    uart_puts("\r\n");
}

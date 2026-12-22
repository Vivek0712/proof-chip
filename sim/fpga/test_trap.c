/* Hardware test, not a demo program: traps before crt0.S sets DONE. The
 * testbench expects the text, then the red LED on and the green LED off. */
#include "uart.h"

int main(void)
{
    return 0;
}

void report(int result)
{
    uart_puts("trap next\r\n");
    (void)result;
    __asm__ volatile (".word 0");       /* illegal instruction */
}

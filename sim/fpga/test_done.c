/* Hardware test, not a demo program: sets DONE and keeps running. The green LED
 * must stay off until the core halts, so the testbench must see the whole text
 * before the program counts as finished. */
#include "uart.h"

#define DONE (*(volatile unsigned int *)0x1000000c)

int main(void)
{
    return 0;
}

void report(int result)
{
    (void)result;
    DONE = 1;
    uart_puts("done set, still running\r\n");
}

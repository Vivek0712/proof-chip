/* Console output on the UART of proofchip_soc (docs/fpga.md section 4). */
#ifndef PROOFCHIP_UART_H
#define PROOFCHIP_UART_H

void uart_putc(char c);
void uart_puts(const char *s);
void uart_put_unsigned(unsigned int value);     /* decimal, no leading zeros */

/* Prints name, then values[0..count-1] separated by spaces, then CR LF. */
void uart_put_list(const char *name, const unsigned int *values, int count);

/* Each program provides this. crt0.S calls it with the result of main(). */
void report(int result);

#endif

# Startup code for the suite firmware (suite.c) on proofchip_soc. The core
# resets to address 0. As sim/fpga/crt0.S, but calls suite_main once and
# writes its result code to LEDS before setting DONE (docs/gowin.md section 4).
    .equ IO_BASE,     0x10000000
    .equ UART_STATUS, 4
    .equ LEDS,        8
    .equ DONE,        12

    .section .text.start, "ax"
    .globl _start
_start:
    la   sp, __stack_top

    # Copy .data from its load image. A KEY1 reset does not reload the RAM.
    la   t0, __data_load
    la   t1, __data_start
    la   t2, __data_end
1:  bgeu t1, t2, 2f
    lw   t3, 0(t0)
    sw   t3, 0(t1)
    addi t0, t0, 4
    addi t1, t1, 4
    j    1b

    # Clear .bss.
2:  la   t1, __bss_start
    la   t2, __bss_end
3:  bgeu t1, t2, 4f
    sw   zero, 0(t1)
    addi t1, t1, 4
    j    3b

4:  call suite_main             # a0 = LED code, 0 = PASS

    li   t0, IO_BASE
    sw   a0, LEDS(t0)
    # Let the last byte leave the UART before reporting done.
5:  lw   t1, UART_STATUS(t0)
    andi t1, t1, 1
    bnez t1, 5b
    li   t1, 1
    sw   t1, DONE(t0)
    .globl _halt
_halt:
    ebreak

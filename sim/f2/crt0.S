# Startup code for programs on proofchip_f2. The core resets to address 0.
# Runs main, stores its result in RESULT, sets DONE and halts.
# The host loads the whole image before every run, so .data needs no copy.
    .equ IO_BASE, 0x10000000
    .equ DONE,    0x0C
    .equ RESULT,  0x10

    .section .text.start, "ax"
    .globl _start
_start:
    la   sp, __stack_top
    la   t0, __bss_start
    la   t1, __bss_end
1:  bgeu t0, t1, 2f
    sw   zero, 0(t0)
    addi t0, t0, 4
    j    1b
2:  call main
    li   t0, IO_BASE
    sw   a0, RESULT(t0)
    li   t1, 1
    sw   t1, DONE(t0)
    .globl _halt
_halt:
    ebreak

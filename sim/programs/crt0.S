# Startup code for proofchip_core. The core resets to address 0.
# Sets the stack, clears .bss, calls main, then halts with main's result in a0.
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
    .globl _halt
_halt:
    ebreak

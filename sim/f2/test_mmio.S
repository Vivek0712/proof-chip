# Checks the memory map seen by the core (docs/f2.md section 4).
# Returns 0, or one bit for each failed check. BUS_ERR is expected to be set.
    .equ IO_BASE, 0x10000000
    .equ DONE,    0x0C
    .equ RESULT,  0x10

    .text
    .globl main
main:
    li   a0, 0
    li   t0, IO_BASE

    # RESULT honours byte enables and can be read back.
    li   t1, 0x11223344
    sw   t1, RESULT(t0)
    li   t1, 0xAA
    sb   t1, RESULT+1(t0)
    lw   t2, RESULT(t0)
    li   t3, 0x1122AA44
    beq  t2, t3, 1f
    ori  a0, a0, 1
1:  lbu  t2, RESULT+3(t0)
    li   t3, 0x11
    beq  t2, t3, 1f
    ori  a0, a0, 2

    # DONE is set only by bit 0 written with byte lane 0.
1:  li   t1, 1
    sb   t1, DONE+1(t0)
    lw   t2, DONE(t0)
    beqz t2, 1f
    ori  a0, a0, 4
1:  li   t1, 2
    sw   t1, DONE(t0)
    lw   t2, DONE(t0)
    beqz t2, 1f
    ori  a0, a0, 8

    # Just past the RAM: reads 0, and a write does not wrap to address 0.
1:  li   t4, 0x10000
    lw   t2, 0(t4)
    beqz t2, 1f
    ori  a0, a0, 16
1:  lw   t5, 0(zero)
    li   t1, -1
    sw   t1, 0(t4)
    lw   t2, 0(zero)
    beq  t2, t5, 1f
    ori  a0, a0, 32

    # Addresses that differ from DONE only in high bits do not alias it.
1:  li   t4, 0x30000000
    li   t1, 1
    sw   t1, DONE(t4)
    lw   t2, DONE(t0)
    beqz t2, 1f
    ori  a0, a0, 64

    # The next free I/O word reads 0.
1:  lw   t2, RESULT+4(t0)
    beqz t2, 1f
    ori  a0, a0, 128
1:  ret

# sort4: sorts four unsigned 32-bit words, without branches (docs/m4.md, section 7).
#   inputs   0x100, 0x104, 0x108, 0x10c
#   outputs  0x110, 0x114, 0x118, 0x11c, in ascending order
# Ends with EBREAK at _halt. Reads no register that it has not written.
# With memory that is always ready the core is halted 2 * 39 = 78 cycles after reset is released.
#
# The BUG_* macros plant one bug each. proofs/spec-twice/run.sh checks that the proof rejects them.

#ifdef BUG_SIGNED
#define SLTU slt                /* compares as signed */
#else
#define SLTU sltu
#endif

        .option norvc
        .text
        .globl _start, _halt

# After cas a, b: a = min(a, b) and b = max(a, b).
        .macro cas a, b
        SLTU    t0, \b, \a      # t0 = b < a
        sub     t0, x0, t0      # t0 = all ones if b < a, else 0
        xor     t1, \a, \b
        and     t1, t1, t0
        xor     \a, \a, t1
        xor     \b, \b, t1
        .endm

_start:
        lw      a0, 0x100(x0)
        lw      a1, 0x104(x0)
        lw      a2, 0x108(x0)
        lw      a3, 0x10c(x0)

        cas     a0, a1
        cas     a2, a3
        cas     a0, a2
        cas     a1, a3
#ifndef BUG_NETWORK             /* the last step of the network is missing */
        cas     a1, a2
#endif

        sw      a0, 0x110(x0)
        sw      a1, 0x114(x0)
        sw      a2, 0x118(x0)
#if defined(BUG_LOST)           /* a2 is stored twice and a3 is lost: still ascending */
        sw      a2, 0x11c(x0)
#elif defined(BUG_ADDRESS)      /* the last output overwrites an input */
        sw      a3, 0x10c(x0)
#else
        sw      a3, 0x11c(x0)
#endif
_halt:
        ebreak

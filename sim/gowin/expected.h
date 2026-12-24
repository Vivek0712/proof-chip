/* Expected results of fib, sort and primes, copied by hand from docs/fpga.md
 * section 8.2 (computed in Python, not on the core). fib[] is fib(0..19);
 * its checksum is the fib a0 value. The gate-level testbench keeps its own
 * copy of the text and does not read this file.
 *
 * SUITE_BREAK=n (1 = fib, 2 = sort, 3 = primes) changes one expected value of
 * program n, so that the suite reports FAIL for it: the negative test of the
 * FAIL path at the LED pin. */
#ifndef PROOFCHIP_EXPECTED_H
#define PROOFCHIP_EXPECTED_H

#ifndef SUITE_BREAK
#define SUITE_BREAK 0
#endif

#define FIB_N        20
#define FIB_A0       (359945u + (SUITE_BREAK == 1))
#define FIB_OUT      {0, 1, 1, 2, 3, 5, 8, 13, 21, 34, 55, 89, 144, 233, 377, \
                      610, 987, 1597, 2584, 4181}

#define SORT_N       12
#define SORT_SWAPS   (32u + (SUITE_BREAK == 2))
#define SORT_OUT     {1, 3, 7, 14, 19, 25, 33, 42, 56, 61, 88, 99}

#define PRIMES_COUNT (25u + (SUITE_BREAK == 3))
#define PRIMES_OUT   {2, 3, 5, 7, 11, 13, 17, 19, 23, 29, 31, 37, 41, 43, 47, \
                      53, 59, 61, 67, 71, 73, 79, 83, 89, 97}

#endif

# Running a compiled C program

`sim/run-program.sh` compiles `sim/programs/fib.c` for RV32I, loads it into a
simulated memory and runs it on `proofchip_core` until EBREAK halts the core.

## Run it

You need Icarus Verilog and a bare-metal RISC-V GCC:

- macOS: `brew install icarus-verilog riscv64-elf-gcc`
- Debian: `apt-get install iverilog gcc-riscv64-unknown-elf binutils-riscv64-unknown-elf`

Then, from any directory:

```
sim/run-program.sh
```

The output lists the cycles, retired instructions (including the final EBREAK),
the 20 array values and the checksum. The script exits 0 only if the last check
prints `PROGRAM PASS`. Build output, including the disassembly `fib.dis`, goes
to `sim/build/`. The linker may warn about an RWX segment; that is expected,
because code and data share one memory.

## What is checked

`sim/tb_prog.v` prints `PROGRAM PASS` only when all of these hold:

- the core halted before the 100,000-cycle timeout, on the EBREAK at `_halt`
  and not on some other trap;
- every fetch and data transfer was inside the 64 KiB memory;
- all 20 array values equal fib(0..19), computed separately in the testbench;
- `main`'s return value (register `a0`) equals the checksum of those values.

Both ports use the valid/ready handshake with random stalls, as in
`sim/tb_core.v`, so the cycle count includes stalls and is not a performance
figure. Memory starts filled with junk, so the program must clear `.bss` itself.

## Check that it can fail

`+corrupt=N` makes one expected value wrong: 0 to 19 select fib(N), 20 selects
the checksum. The run must then print `PROGRAM FAIL` and exit non-zero:

```
sim/run-program.sh +corrupt=7
```

## Files

| File | Purpose |
|---|---|
| `sim/programs/crt0.S` | Sets the stack, clears `.bss`, calls `main`, then EBREAK |
| `sim/programs/link.ld` | 64 KiB of memory at address 0, the core's reset address |
| `sim/programs/fib.c` | The program |
| `sim/tb_prog.v` | Memory, stalls and checks |
| `sim/run-program.sh` | Build and run |

This is one directed test. The evidence that the core implements RV32I is the
riscv-formal run described in `docs/proofs.md`.

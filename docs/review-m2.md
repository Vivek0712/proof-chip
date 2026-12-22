# Independent review: M2 FPGA (fpga-sim at 643f672)

Date: 2026-12-22. The reviewer wrote none of this code. No board is attached, so nothing here is a hardware result.

**Verdict: one blocking finding, in the build script's error handling. It does not change any current result.** The design, the simulations and the equivalence claim held up in every check below.

## Findings

1. **BLOCKING: `build.sh` ignores a failure of `report.py`.** The report is written by `{ ...; } > report.txt || { ...; exit 1; }` (`sim/fpga/build.sh:96-112`). Bash turns `set -e` off inside such a group, so only the last command (`gcc --version | head`) decides the result. The exit status of `report.py` is lost.
   - Observed: with a 20 MHz limit, `report.py` alone exits 1. The same block taken from `build.sh` exits 0 and leaves a report with an empty table.
   - Effect: the script can exit 0 without resource or Fmax figures. Its header promises a non-zero exit "if any step fails", and criterion 1 relies on that report.
   - Limit of the effect: missed timing still fails the build. At 20 MHz, `nextpnr-ice40` and `icetime -c` each exit 1, and both run outside this block.
   - Suggested fix: add `|| exit 1` after the `report.py` line, then check that a forced failure stops the build.

2. **NIT: no test shows that `done` needs `halted`.** With `done = done_q && !bus_err`, the fib, bus and trap tests all still pass. The RTL is correct by reading. A program that sets `DONE` and keeps running would test it.

3. **NIT: the testbench does not check the length of the power-on reset.** A netlist with one inverted LUT in the reset counter passes fib and bus. The real design is fine (see Reset below).

4. **NIT: stale text in `docs/fpga.md`.** Section 3 says "Fmax has not been measured" and estimates about 2000 LUTs; section 12.1 has the figures. Section 13 says "three programs"; five are run.

5. **NIT: `TX` is low before the first clock edge** in the synthesised and routed simulations, and high after it. That is at most about one 83 ns cycle, against a bit time of 8.7 us, so a receiver should ignore it. The testbench skips the first four cycles, and the docs do not mention this.

6. **NIT: a wrong netlist is reported as `UNKNOWN`, not `FAIL`,** by `run-equiv.sh`, because the base case is only 2 steps deep. The exit status is still 1. A sentence in section 12.3 would prevent a misreading.

Still open, not a code finding: criterion 6. No pull request from `fpga-sim` exists yet. Number 6 on GitHub is an issue.

## What was run

| Command | Observed |
|---|---|
| `sim/fpga/run-gatesim.sh` (runs `build.sh` first, from clean) | exit 0; 15 of 15 runs pass, 3 of 3 negative tests fail as intended |
| Build report | 1572 LUT4, 147 FF, 20/30 block RAM, 0/4 SPRAM; Fmax 16.48 MHz (nextpnr), 16.34 MHz (icetime) |
| nextpnr with seeds 2, 3, 4 (fib) | 16.43, 16.61, 15.92 MHz; all meet 12 MHz |
| `run-equiv.sh --netlist build/fpga/fib.json --negative` | proof PASS, cover PASS, 11 of 11 broken copies rejected |
| `run-equiv.sh --negative` | the same |
| `run-equiv.sh --netlist build/fpga/fib.synth.v` | proof PASS, cover PASS |
| `contracts/run-proofs.sh 8 bitwuzla` | 44/44 PASS, at the pinned riscv-formal commit, on the current core |

The build figures and proof results match `docs/fpga.md` section 12.

## Checks by topic

**UART.** 12 MHz / 104 = 115,385 baud, 0.16 % fast. In RTL simulation every low pulse on `TX` was a multiple of 104 cycles. The testbench samples at the nominal 115,200 baud, independently of the design's divider. It rejects dividers of 98 and 110.

**Reset.** `rst` is high for the first 257 clock edges in the RTL. The synthesised and routed runs end at exactly the same simulated time as the RTL runs, so their reset has the same length. The docs list a button press during a running program as not simulated. I tried 8 such presses with fib on the RTL, and each time the full text was printed again.

**Pins.** All 10 pins match `icebreaker.pcf` in the public icebreaker-verilog-examples repository. The polarity of LED1 to LED5 was not checked against a schematic.

**Does the testbench check results?** Yes. It compares the exact text, framing, extra bytes, LEDs and a second run after reset. I planted bugs of my own (fib and bus tests; trap as well for the RTL bugs):

| Planted bugs | Caught | Missed |
|---|---|---|
| 9 in the SoC RTL | 8 | 1 (finding 2) |
| 12 inverted LUTs in the netlist outside the core, picked at random | 11 | 1 (finding 3) |

**Does the equivalence claim match the script?** Yes. The claim covers all outputs after the first clock edge, for all inputs, by 2-induction, under A1 to A3. `miter.sv` asserts exactly that, and its only assumptions are A1 to A3. The core has the same cells and connections in all five build JSON files, and each `.asc` file has exactly 4 all-zero block RAMs, as stated.

I also changed one truth-table bit in each of 6 core LUTs. The script rejected 3 and accepted 3. ABC `cec`, used without SBY, Bitwuzla or the miter, agreed on all 6: the 3 accepted changes have no effect on any output or next state. They are not holes in the proof.

**Protected files.** `contracts/`, `.github/` and `rtl/proofchip_core.v` are identical to `main`.

**Copied RTL.** I compared the RTL with PicoSoC (`picosoc.v`, `simpleuart.v`, `icebreaker.v`) by shared 12-token sequences. The only notable overlap is `soc_ram.v`: the four byte-enable write lines, a standard way to describe such a memory. The rest of that module differs. I found no sign of copying, but this is not a search of all public code.

## Not checked

- Anything on hardware, and any simulation with delays.
- A fetch from outside RAM.
- Button presses during a run on the netlists, or with programs other than fib.
- Yosys, its cell models and the solvers, which are trusted.

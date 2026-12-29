# End to end: one proof per program, from source text to gates

Status: **81 of the 82 board programs proved end to end, on the RTL and on the Gowin gate netlist; 041 open (section 3).** Run on 24 December 2026.

M4 and M5b join a Rattle program to the FPGA link by link ([m5b.md](m5b.md), figure). The weakest link there is a test: this project's own RV32I model, written in AnTT, and the core agree on 60,000 random programs, but no theorem joins them. This document adds what that chain lacks for 81 of the 82 programs that ran on the board: **one proof per program that goes straight from the source text to the core's gates**, with no ISA model in between.

<img src="img/e2e.svg" alt="The end-to-end proof: the source expression is turned into its meaning in Verilog by gen.py; rvcc's machine code runs unchanged on the Gowin gate netlist of the core; SymbiYosys proves, for every input value, that RESULT equals the meaning, the core halts on the EBREAK at the right address, with the exact instruction count and no stray store." width="100%">

## 1. The statement

For one program `P` (one line of `sim/m4/exprs.txt`, compiled by `rvcc` into `sim/m4/images/NNN.hex`):

> The core, started from reset with memory holding `P`'s image as rvcc wrote it, **for every value of every input `P` reads**, halts within `2 * RETIRED + 1` cycles on the `EBREAK` at `HALT_PC`, has stored exactly once to `RESULT` the value the expression has for those inputs, has stored `1` exactly once to `DONE`, has made no other store and no load outside the image, and has fetched exactly `RETIRED` instructions.

- "The core" is either `rtl/proofchip_core.v` or the **Gowin gate netlist of the core in the bitstream that ran on the board** (`sim/build/gowin-rvcc/b0.json`, extracted as in P1 by `proofs/equiv-gowin/equiv-core.sh`).
- The inputs are free 32-bit constants (`anyconst`): the solver considers all 2^32 values of each one together, not samples.
- The initial register file and every other internal state of the core are free too. Only `rst` is fixed, high in cycle 0.
- The code is straight-line and the core's halt is final, so the proof covers the **complete run**. It is not a bounded window of a longer run.

## 2. How it is built

| Part | File | Role |
|---|---|---|
| Case generator | [`proofs/e2e/gen.py`](../proofs/e2e/gen.py) | Reads the expression from `exprs.txt` and writes its meaning as Verilog wires (`want`), one wire per operator. It reads the machine code from the image, unchanged. It shares no code with `rvcc` or with `eval.py`. |
| Harness | [`proofs/e2e/e2e.sv`](../proofs/e2e/e2e.sv) | Memory as in M4: prologue and code from the image, the inputs as free constants, `a5a5a5a5` past the image. It holds the six assertions and a cover of the halt. |
| Runner | [`proofs/e2e/run.sh`](../proofs/e2e/run.sh) | For each program it runs a simulation check, the proof (SBY, Bitwuzla) and the cover. `--core gate` runs on the netlist, `--negatives` runs the checks that must fail. |

The meaning of each operator is the one in [m4.md](m4.md), section 2: `+ - & | ^` wrap at 32 bits, and `<< >> >>s` use the low 5 bits of the shift amount. `>>s` is written as `$signed(a) >>> b[4:0]` on a wire of its own, so Verilog's sign rules cannot turn it into a logical shift.

**Simulation check.** Before each proof, iverilog evaluates `want` with the image's own input values and compares it with `eval.py`'s expected value. This catches a wrong translation in `gen.py`: it passed for all 82 programs.

## 3. Results

| Run | Command | Result |
|---|---|---|
| RTL core | `proofs/e2e/run.sh` | **81 of 82 PROVED**, 0 failed. Prove time 1 to 27 s each, 553 s in total. |
| Gowin gate netlist of the core | `proofs/e2e/run.sh --core gate` | **81 of 82 PROVED**, 0 failed. Prove time 16 to 194 s each, 3,286 s in total. |
| Planted bugs in the spec (last operator changed) | `proofs/e2e/run.sh --negatives` | **3 of 3 rejected** (`a_result`), on programs 014, 060 and 080 |
| Planted bugs in the code (bit 7 of the first compiled word flipped) | same | **3 of 3 rejected** (`a_result`) |
| A core with `SRA` computed as `SRL` | same | rejected by **34 of the 41** programs run that use `>>s` (42 use it; 041 was not run). The other 7 cannot see the bug: they shift by 0 (`x0 0 >>s`, `x0 32 >>s`, a shift by `0x1000`), or the shifted value is used only as a shift amount or under a mask. The proof itself shows this: each of the 7 is PROVED on the buggy core ([`evidence/e2e/negatives.txt`](evidence/e2e/negatives.txt)). [`proofs/e2e/sra-survivors.py`](../proofs/e2e/sra-survivors.py) adds a plain check: each of the 7 evaluated both ways on 200,000 random inputs gives the same value ([`evidence/e2e/sra-survivors.txt`](evidence/e2e/sra-survivors.txt)). |

The covers pass for every proved program: in each one the solver finds a run that reaches the halt, so no proof is vacuous. The simulation check passed for all 82 programs.

**The netlist that was proved is the one on the board.** The `proofchip_core` module is textually identical (same sha256) in the synthesised netlists of all five rvcc bitstreams ([`evidence/e2e/core-netlist-sha256.txt`](evidence/e2e/core-netlist-sha256.txt)). The proof ran on the netlist extracted from batch 0's, so it covers the core in each of them.

**Program 041 is open.** It has 568 instructions, five times the next longest (111). On this 24 GB Mac its proof did not finish: the first attempt ran about 80 minutes alongside other jobs and was stopped when the machine ran short of memory; a second attempt alone is recorded in [`evidence/e2e/rtl.txt`](evidence/e2e/rtl.txt). 041 passed on the board and in simulation, and the link-by-link chain covers it. It is not counted as proved end to end.

Per-program results: [`evidence/e2e/rtl.txt`](evidence/e2e/rtl.txt), [`evidence/e2e/gate.txt`](evidence/e2e/gate.txt), [`evidence/e2e/negatives.txt`](evidence/e2e/negatives.txt).

## 4. What it adds, and what is still trusted

**Added.** For the 81 proved programs, the result no longer depends on the cross-check between this project's RV32I model and the core (link A3), on the bounded riscv-formal proof or its three gaps, or on the netlist equivalence proof P1 (the gate runs prove the netlist directly). The trusted 7-word prologue and epilogue are now inside the proof, because they are part of the image.

**Still trusted or not covered:**

- `gen.py`'s reading of the expression. It is short, shares no code with `rvcc` and is checked against `eval.py` on every program, but it is not proved.
- The memory model. The proof uses always-ready memory, as Track B does. The board's memory answers one cycle later, which the core's handshake allows. The riscv-formal proof covers every memory timing, but this end-to-end proof does not.
- The meaning of the gate netlist: the extraction of the core by `proofs/equiv-gowin/equiv-core.sh`, and the Gowin cell and block-RAM simulation models (`cells.v`, `bsram_models.v`) it uses, as in P1.
- Place and route, the bitstream, the loader and the silicon, as in [m5b.md](m5b.md).
- The `--stall` mode of `run.sh` (both ready signals free in every cycle) exists, but it has not been run for this record.
- **It covers these programs only.** A proof for *every* expression still needs a theorem that joins this project's RV32I model to riscv-formal's. That is research, and it is the next step. Here the compiler proof (A1) covers every expression with `need e ≤ 21`, on this project's RV32I model, and this proof covers each program that ran. The two meet on the 81 proved programs.

## 5. Reproduce

```bash
proofs/equiv-gowin/equiv-core.sh --netlist sim/build/gowin-rvcc/b0.json --out sim/build/equiv-gowin/rvcc-m5b   # extracts the gate core (and proves P1)
proofs/e2e/run.sh                 # all programs on the RTL
proofs/e2e/run.sh --core gate     # all programs on the gate netlist
proofs/e2e/run.sh --negatives     # checks that must fail
proofs/e2e/run.sh 007.hex 080.hex # selected programs
```

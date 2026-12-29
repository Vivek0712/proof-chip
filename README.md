<div align="center">

<img src="docs/img/hero.png" alt="Proof chip: a RISC-V processor written by Claude Opus 5.6 and proved against the RISC-V specification. 44 of 44 riscv-formal checks pass, 5 of 5 planted bugs caught, 34-minute final agent run." width="100%">

# Proof chip

**A RISC-V processor written by Claude Opus 5.6 and formally proved against the RISC-V specification.**

[![proofs](https://github.com/Vivek0712/proof-chip/actions/workflows/proofs.yml/badge.svg)](https://github.com/Vivek0712/proof-chip/actions/workflows/proofs.yml)
![ISA](https://img.shields.io/badge/ISA-RISC--V%20RV32I-D97757)
![checks](https://img.shields.io/badge/riscv--formal-44%2F44%20pass-788C5D)
![built with](https://img.shields.io/badge/built%20with-Claude%20Opus%205.6-141413)
![language](https://img.shields.io/badge/HDL-Verilog--2005-5E5D59)

[Rattle to FPGA](#from-rattle-to-a-real-fpga) | [On a board](#on-a-real-board) | [End to end](#proved-end-to-end) | [Why this exists](#why-this-exists) | [What is proved](#what-is-proved) | [Evidence](#evidence) | [How Claude built it](#how-claude-opus-56-built-it) | [Quick start](#quick-start) | [Limits](#limits-and-roadmap)

</div>

---

## Showcase submission

This project was submitted to the Claude community showcase on 22 December 2026. The repository as submitted is
tagged [`showcase-submission`](https://github.com/Vivek0712/proof-chip/tree/showcase-submission) (commit `b88c008`):
the RV32I core, its 44 riscv-formal proofs and the README. Everything merged after that tag was added later: the
iCE40 netlist equivalence proofs (M2), the AWS F2 build (M3), the Rattle-proven RV32I compiler (M4), the
Tang Nano 4K board work (M5), the first hardware run (M5b) and the end-to-end proofs.

## From Rattle to a real FPGA

<img src="docs/img/journey.svg" alt="Six steps, December 2026: 1 Rattle tested hands-on; 2 a proved RISC-V core, 44 of 44 checks; 3 gate netlists proved equal to the core; 4 rvcc, a compiler written in Rattle, running on the core; 5 82 of 82 programs correct on a real Tang Nano 4K; 6 one proof per program from source text to the gates." width="100%">

This repository follows one question all the way down. Part 1 tested Anthropic's Rattle hands-on: its proofs reach the machine code, and then stop at a model of the chip. Part 2 carries Rattle's idea one level down. It builds a RISC-V core, proves it against the RISC-V specification and proves its FPGA netlists equal to it. Then programs from a compiler written in Rattle run on that core, first in simulation and then on a real FPGA board. The last step proves 81 of those 82 programs, each from its source text to the gates that ran on the board.

## On a real board

<img src="docs/img/board-run.gif" alt="Tang Nano 4K running the core's C self-test: KEY1 pressed, the user LED does its lamp test (on, off), then stays on: PASS." width="220" align="right">

On 24 December 2026 the proved core ran on a Sipeed Tang Nano 4K (Gowin GW1NSR-4C), powered and loaded over USB-C only:

- **82 of 82 programs compiled by `rvcc` gave the expected value**, checked on the chip itself. Each batch was confirmed by eye on its own and again in one full run. `rvcc` is a compiler written in Rattle, with a proof that its code computes each expression on this project's own RV32I model, written in AnTT ([M4](docs/m4.md)).
- **A bitstream with one corrupted instruction was caught** both times it was loaded, with error code 1, wrong result.
- **The core's C self-test passed:** Fibonacci, bubble sort and prime sieve.
- **The bitstreams are reproducible:** rebuilt after the runs, all five are byte-identical.

The animation shows the core's C self-test. The rvcc batches give the same pattern. The LED tells the story: after a reset it lights, goes dark, then stays lit if every check passed. A failure blinks its code over and over instead.

<br clear="right">

<img src="docs/img/chain.svg" alt="The chain from a Rattle-proven compiler to an LED on a real FPGA, link by link: proven, tested, trusted, and observed on hardware." width="100%">

Link by link, every step from the compiled expression to the LED is proved, tested or trusted, as labelled. Details, evidence and how to reproduce it: [docs/m5b.md](docs/m5b.md).

## Proved end to end

<img src="docs/img/e2e.svg" alt="The end-to-end proof: the source expression's meaning in Verilog, and rvcc's machine code running unchanged on the Gowin gate netlist of the core, joined by one SymbiYosys proof for every input value." width="100%">

The chain above has one tested link at its heart: this project's own RV32I model, written in AnTT, and the core agree on 60,000 random programs, but no theorem joins them. So each program that ran on the board also gets **one proof that goes straight from its source text to the gates**:

- **The statement.** With memory always ready, for every value of every input, the core runs `rvcc`'s machine code, unchanged, and halts on the right instruction. It stores exactly the value the source expression means, it fetches exactly the expected number of instructions, and it makes no stray store. The proof covers the whole run, not a window of it.
- **On the gates that ran.** The proof runs on the Gowin gate netlist of the core, which is identical in all five rvcc bitstreams, and on the RTL.
- **Result: 81 of 82 programs proved on the gate netlist, and 81 of 82 on the RTL, with 0 failures.** Program 041, at 568 instructions, did not finish on this Mac and is not counted.
- **It bites.** A planted bug in the spec or in the code was rejected 6 times out of 6. A core with one planted shift bug was rejected by 34 of the 41 programs run that use that shift (041 was not run); the other 7 cannot see that bug.

This is a proof for each of these programs, not for every program: a theorem for every expression still needs this project's RV32I model joined to riscv-formal's. Details: [docs/e2e.md](docs/e2e.md).

## Beyond the processor: a pre-trade risk check

The same method on a different kind of hardware: the check that sits between a trading strategy and the market and rejects any order that is too large, priced outside a band, or past the desk's credit line. Five plain rules are proved for every sequence of orders, with no depth limit. Five planted bugs are each rejected by a rule; ordinary random tests miss four of them. One is a value kept in 32 bits, which lets a single order worth 5.2 times the credit line through. A research demo, not used to trade. Details and limits: [docs/m6.md](docs/m6.md). Rerun: `apps/risk-check/run.sh`.

## In short

- **The chip.** `proofchip_core` is a small 32-bit RISC-V processor (RV32I base integer instruction set) in 320 lines of Verilog-2005. It runs C programs compiled with GCC.
- **The proof.** [riscv-formal](https://github.com/YosysHQ/riscv-formal), the community's formal checker for RISC-V cores, turns the RISC-V specification into 44 checks. A solver searches every input and every reachable state, up to 20 to 30 cycles from reset, for a case where the chip disagrees with the specification. All 44 pass, on macOS, on Linux and in GitHub Actions on every pull request.
- **The evidence that the proof bites.** We planted five realistic one-line bugs. Three C programs (Fibonacci, bubble sort, a prime sieve) caught 2. The proof caught all 5 and named the broken instruction each time.
- **Who wrote it.** Claude Opus 5.6, working in Claude Code, wrote the design, the Verilog, the proof setup and an independent review. The owner is responsible for the frozen proof contract and for merges.
- **Why.** It is Part 2 of a series. Part 1 evaluated Anthropic's [Rattle](#part-1-rattle), a language whose compiler proves programs down to machine code. Rattle's proofs stop at a model of the chip. Proof chip asks the next question: can the chip itself be proved?

---

## Why this exists

<img src="docs/img/story.png" alt="Layer diagram: Rattle proves your code and the machine code; it relies on a formal x86 model of the chip, which is tested but not proved; Proof chip proves the processor itself against the RISC-V specification." width="100%">

### Part 1: Rattle

On 17 December 2026 Anthropic released [Rattle](https://github.com/anthropics/rattle) as an open-source research preview. Rattle is a Rust-like language in which a function carries a contract: what it `requires` from callers and what it `ensures` in return. The compiler turns every risky step (an addition that could overflow, an array index that could be out of range) and every promise into a proof obligation, and its built-in proof checker, AnTT, must close all of them. If one stays open, the compiler produces no executable. The proof reaches the machine code: Rattle's backend proves that its translation is faithful against a formal model of an x86-64 processor and Linux, written in Lean.

We evaluated it hands-on, with Claude Code (Opus 5.5) driving a 16-core AWS machine:

| What we did | Result |
|---|---|
| Built the compiler from source. It is written in Rattle, so it bootstraps itself in five stages | 2 h 15 min (Anthropic estimates 4 to 6 hours on 12 cores); the last two optimised builds match byte for byte |
| A tour of small functions: `a + b` on two bytes, an unchecked array index, a `max` with a flipped comparison | Each unsafe or wrong version refused (for `a + b`: counterexample `a = 255`); each fixed version proved. 7 of 7 verdicts as expected |
| Booted Linux 7.0 on Rattle's formal x86 model, on four model processors | 52 million instructions; the kernel reports "Lean model of Sapphire Rapids" |
| Ran an unmodified nginx on the model | It served a page over HTTP/2 and TLS 1.3 |
| Wrote our own proof in AnTT: a run-length compressor where `decode(encode(xs)) = xs` for every input | Proved in 1.3 s; a deliberately wrong version was rejected |

Rattle's own documentation is candid about where its guarantees end. The most important limit for us: the x86 model is **tested** against real processors, and that match is **not proved**. Every Rattle proof assumes the chip behaves like the model.

### Part 2: the chip

That limit is the reason for this repository. Rattle closes the gap between source code and machine code. The next gap down is between machine code and silicon: does the processor really execute each instruction the way its specification says?

Proving a full x86 processor is far beyond a small project. RISC-V makes the question tractable: its base instruction set is small and open, its specification is public, and riscv-formal already encodes that specification as checks any core can be run against. So Proof chip applies Rattle's idea one level down: write the processor, prove it against its instruction-set specification, and refuse to merge anything that does not prove.

Proof chip is not built with Rattle and is not part of Rattle's proof chain: Rattle's own backend targets x86, and this core is RISC-V. It carries the same idea one level down. Since M4, programs from `rvcc`, a small compiler written in Rattle for RISC-V, run on the core.

---

## What is proved

<img src="docs/img/test-vs-proof.png" alt="A test checks a few chosen inputs; a formal proof checks every input and every reachable state within its bound." width="100%">

The core exposes the **RISC-V Formal Interface (RVFI)**: for each instruction it retires, it reports the instruction, the registers it read and wrote, any memory access, and the next program counter. riscv-formal compares those reports with its own model of the specification. The proof engine is [SymbiYosys](https://github.com/YosysHQ/sby) with the Bitwuzla or Z3 solver.

| Checks | Count | What they establish |
|---|---|---|
| `insn_*` | 37 | Every RV32I instruction except FENCE, ECALL and EBREAK computes the right result, writes the right register, makes the right memory access and goes to the right next PC |
| `reg` | 1 | A register read returns the value last written to it |
| `pc_fwd`, `pc_bwd` | 2 | Consecutive instructions agree on the program counter |
| `causal`, `unique` | 2 | Instructions retire in order, each exactly once |
| `liveness` | 1 | The core keeps making progress when memory answers |
| `cover` | 1 | The checks are reachable (the core can retire instructions at all) |

**Bounds.** These are bounded proofs from reset: instruction checks examine retirements in cycle 20, `reg` in cycle 25, the rest in cycle 30. Within that window the solver covers every program, every memory content and every memory timing.

**The frozen contract.** [`contracts/checks.cfg`](contracts/checks.cfg) and [`contracts/run-proofs.sh`](contracts/run-proofs.sh) define the proof, with riscv-formal pinned to one commit. Changing them is the owner's decision: a policy on the build machine was set to refuse agents' edits to them. GitHub requires the `proofs` check on every pull request to `main`, but it does not require a review for changes to `contracts/`, so any such change has to be read before it is merged.

---

## Evidence

### The proof passes, three times, on three machines

| Where | Solver | Result |
|---|---|---|
| macOS (Apple silicon) | Bitwuzla | 44/44 PASS, about 12 s with 8 jobs |
| Linux (Debian, in Docker) | Z3 | 44/44 PASS |
| GitHub Actions, required on every pull request | Bitwuzla | `proofs` check passes |

### The proof does fire

A check that can never fire passes trivially. Claude checked for that itself, with [`proofs/sanity.py`](proofs/sanity.py):

- **Coverage:** 43 of 44 checks can genuinely fire. The exception, `pc_bwd`, only compares instructions that retire out of order, which an in-order core never does; `pc_fwd` covers the same link.
- **Mutation:** 12 of 12 injected bugs were caught, each by the checks you would expect (for example, "writes to x31 are lost" fails `reg`; "the core stops after a store" fails `liveness`).

### Tests miss bugs that the proof catches

<img src="docs/img/planted-bugs.png" alt="Five planted bugs. C programs caught 2, the formal proof caught 5, naming the failing instructions each time." width="100%">

We then planted five more bugs, one line each, in copies of the merged core, and ran both the full proof and three C programs on every broken chip:

| Planted bug | C programs | Proof | Failing checks |
|---|---|---|---|
| Arithmetic right shift loses the sign bit | all pass | **caught** | `insn_sra`, `insn_srai` |
| Signed comparison done unsigned | all pass | **caught** | `insn_blt`, `insn_bge` |
| Byte load forgets sign extension | all pass | **caught** | `insn_lb` |
| XOR computes OR | Fibonacci fails | **caught** | `insn_xor`, `insn_xori` |
| Program counter advances by 8 | all fail | **caught** | 37 of 44 |

The three bugs the programs missed only show up with negative numbers, which ordinary test programs rarely exercise. The proof found each one and pointed at the exact instruction.

### It runs real programs

In a cycle-accurate simulation with random memory stalls, the core ran three freestanding C programs compiled with `riscv64-elf-gcc -march=rv32i`. Every result matched an independent calculation:

| Program | Instructions retired | Cycles | Result |
|---|---|---|---|
| Fibonacci, fib(0..19) | 345 | 1,176 | all 20 values correct |
| Bubble sort of 12 numbers | 514 | 1,778 | sorted correctly, 32 swaps |
| Prime sieve up to 100 | 1,750 | 5,536 | all 25 primes found |

---

## How Claude Opus 5.6 built it

<img src="docs/img/roles.svg" alt="Four Claude Opus 5.6 sessions: architect wrote the design, builder wrote the Verilog, prover set up and ran the proofs, reviewer reviewed independently. The owner is responsible for the proof contract and for merges." width="100%">

The design, the Verilog, the proof setup, the tests and the review in this repository were written by **Claude Opus 5.6** (`claude-opus-5-6`) in Claude Code. Each role was a separate session with its own instructions, and the sessions coordinated through written posts:

| Role | What Claude wrote | Where |
|---|---|---|
| Architect | The microarchitecture: ports and handshakes, a two-phase FETCH/EXEC design, the RVFI mapping, the work split | [`docs/design.md`](docs/design.md) |
| RTL builder | The processor in original Verilog-2005, and a directed testbench for what the proof does not cover (traps, FENCE, reset, stalls) | [`rtl/proofchip_core.v`](rtl/proofchip_core.v), [`sim/tb_core.v`](sim/tb_core.v) |
| Proof engineer | The RVFI wrapper, the proof runs, the vacuity and mutation checks, and a written list of what the proof misses | [`proofs/`](proofs/), [`docs/proofs.md`](docs/proofs.md) |
| Reviewer | A separate session reviewed everything from scratch: 1 blocking finding (fixed) and 8 minor ones, plus extra formal properties | [`docs/review-m1.md`](docs/review-m1.md), [`tests/review/`](tests/review/) |

What made this work:

- **A contract Claude was not allowed to edit.** The proof definition and the CI workflow belong to the owner, and a policy on the build machine was set to refuse agents' edits to them. Claude's job was to make the chip satisfy the contract and leave the contract alone. The building sessions pushed only to a feature branch; merges are made from the owner's account.
- **Claude checked its own work.** The proof engineer ran mutation and vacuity checks unprompted by any specific bug, and documented three bugs that pass all 44 checks (see [Limits](#limits-and-roadmap)). The architect found a missing section in the owner's own contract before any code was written.
- **Speed.** In the final run, Claude went from design to a 44/44 proof in 34 minutes, passing on the first proof round, including the review and its fix. Claude Code reported about $4.41 of API-equivalent usage for that run.

---

## Quick start

You need [Yosys](https://github.com/YosysHQ/yosys), [SymbiYosys](https://github.com/YosysHQ/sby), a solver ([Bitwuzla](https://bitwuzla.github.io/) or [Z3](https://github.com/Z3Prover/z3)), Python 3 and git. The [OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build) has all of them; on macOS, `brew install yosys sby bitwuzla z3 icarus-verilog`.

```bash
git clone https://github.com/Vivek0712/proof-chip.git && cd proof-chip

# Prove the core against RV32I (clones riscv-formal at the pinned commit)
contracts/run-proofs.sh 8 bitwuzla        # prints "proofs: 44/44 PASS"; details in build/proof-status.txt

# Check that the proof fires, and that injected bugs are caught
python3 proofs/sanity.py cover
python3 proofs/sanity.py mutate

# Directed simulation (Icarus Verilog)
mkdir -p sim/build
iverilog -g2005 -Wall -DRISCV_FORMAL -o sim/build/tb sim/tb_core.v rtl/proofchip_core.v
vvp -n sim/build/tb                       # prints "TB PASS"
```

To try a bug yourself, change one operator in `rtl/proofchip_core.v` (for example `^` to `|` in the XOR line) and run the proof again: the failing checks name the instruction you broke.

---

## The core at a glance

| | |
|---|---|
| ISA | RV32I base integer, one hart, in order |
| Pipeline | Two phases per instruction: FETCH latches the instruction, EXEC does everything else and retires |
| Throughput | Best case one instruction every 2 cycles |
| Memory | Separate instruction and data ports, each with a valid/ready handshake |
| Traps | Any trap (illegal instruction, misaligned access, ECALL, EBREAK) halts the core until reset |
| Not included | CSRs, interrupts, compressed instructions, multiply/divide |

Full details: [`docs/design.md`](docs/design.md).

## Repository layout

| Path | Contents |
|---|---|
| `rtl/` | The processor, `proofchip_core.v`, and its FPGA tops (`rtl/gowin/`, `rtl/fpga/`, `rtl/f2/`) |
| `proofs/` | RVFI wrapper and the proof sanity checks |
| `contracts/` | The frozen proof contract: check configuration and gate script (changes are the owner's decision) |
| `sim/` | Simulation testbenches, FPGA builds and the board scripts (`sim/gowin/`) |
| `tests/review/` | Extra properties written by the reviewer |
| `docs/` | Design, proof status, reviews, one document per milestone, board evidence (`docs/evidence/`) |
| `.github/` | CI: the required `proofs` check |

---

## Limits and roadmap

Like Rattle, Proof chip states plainly what is not proved:

- **Bounded.** The proofs cover 20 to 30 cycles from reset. They are not unbounded proofs.
- **Three known gaps,** each found and written down by Claude's proof engineer: the instruction-fetch address is not compared with the reported PC; illegal and SYSTEM instructions are not checked (ECALL running as a no-op would pass); FENCE has no check. Directed simulation covers these areas, which is weaker than a proof.
- **FPGA, not silicon.** The core runs on a Gowin GW1NSR-4C ([M5b](docs/m5b.md)), with the Gowin netlist proved equal to the RTL. Place and route, the bitstream tools and the chip are tested or trusted, not proved. It has not been made in silicon.
- **Five planted bugs** show the proof catches real bugs. They do not show that every bug is caught.

Next:

1. Strengthen the contract with riscv-formal's `bus_*` and illegal-instruction checks.
2. Run the C program suite in CI next to the proof.
3. ~~Synthesise for an FPGA board and run the same programs on hardware.~~ Done in [M5b](docs/m5b.md). Next: the byte-for-byte UART report from the board, and a proof that joins this project's RV32I model to riscv-formal's.

## Licence

Apache License 2.0; see [LICENSE](LICENSE). Copyright 2026 Vivek Raja.

## Acknowledgements

- [riscv-formal](https://github.com/YosysHQ/riscv-formal) and [SymbiYosys](https://github.com/YosysHQ/sby) by YosysHQ, which do the proving.
- [Rattle](https://github.com/anthropics/rattle) by Anthropic, which inspired the question.
- Claude Opus 5.6 and [Claude Code](https://www.anthropic.com/claude-code), which wrote the design, the core and the proof setup.

Proof chip is an independent community project by Vivek Raja. It is not affiliated with or endorsed by Anthropic, YosysHQ or RISC-V International.

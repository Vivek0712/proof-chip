# Independent review: M4, the Rattle-proven RV32I compiler (m4-rattle at b466601)

Date: 2026-12-23. The reviewer wrote none of this code. Review is against `tasks/m4-rattle-rv.md`. Every build and script below was run again by the reviewer. Box builds used a fresh export of `b466601` in a new folder (`~/work/review-m4/proof-chip`) with its own Bazel output base. Nothing ran on F2 hardware.

**Verdict: no blocking finding.** All acceptance commands pass when re-run. The compile contract is the owner's. Its one precondition is the stated limit `need e ≤ 21` (see finding 1). The RV32I model agrees with the RISC-V manual and with riscv-formal for all 14 instructions. The xcheck compares `pc`, `x1`..`x31` and all memory. The SBY spec and the Rattle `ensures` of Track B say the same thing. The claims in `docs/m4.md` section 10 match what the reviewer saw. Ten planted bugs written by the reviewer were all refused by the proofs.

## Findings

1. **NIT (owner's call): the limit is `need e ≤ 21`, a register-need bound, not literally a size or depth bound.** `compile` has `requires { need expr.now ≤ 21 }` and no other precondition (`proofs/rattle-rv/src/lib.rt:18-19`). `need` is the Sethi–Ullman-style count in `specs/Compile.antt` (`need (Bin _ l r) = max (need l) (1 + need r)`). It is never more than the depth. So "depth ≤ 21" implies the precondition, and the theorem as stated is at least as strong as a depth-limited one. It does not weaken the contract.
   - `docs/m4.md` section 2 says "It is never more than the depth". No AnTT lemma proves that: `depth` appears nowhere in `proofs/rattle-rv`.
   - Suggestion: add `depth : Expr → ℕ` and a lemma `need e ≤ depth e` (a short induction). Then the depth reading is a theorem and not prose.
   - The reviewer's planted bug that raised the limit to 100 was refused, and so was the author's raise to 22. So 21 is tight for this code generator.

2. **NIT: `proofs/spec-twice/.bazelversion` is missing.** The agent could not write it (a Claude Code permission prompt, not the agent policy). `proofs/rattle-rv/.bazelversion` says `9.3.1`. The reviewer's Track B build used `USE_BAZEL_VERSION=9.3.1`. With the box's default Bazel (9.4.0) and no version file, the build also exits 0 (236 s), so this is reproducibility only. Owner: add the one line `9.3.1`.

3. **NIT: the cross-check does not cover traps, decoding of words outside the subset, or addresses above 1 KiB.** `docs/m4.md` section 8 says so, correctly.
   - `gen.py` makes only well-formed, aligned instructions of the subset, so `xstep` treats `Stop` and `Outside` as errors.
   - Agreement on misaligned `LW`/`SW`, on misaligned `pc` and on undecodable words is therefore shown only by reading. The model returns `None` for these. riscv-formal traps on them under `RISCV_FORMAL_ALIGNED_MEM`, which `contracts/checks.cfg` sets. The core halts on any trap.
   - None of this affects the compile contract, which needs a run without traps. But the A2/A3 claim "the model agrees with the core" is tested only on the trap-free subset.
   - Other coverage is good. Each of the 14 instructions occurs at least 11,644 times. `x0` appears as source and destination. Register values include edge values and small values, so shift counts 0 and 31 and counts ≥ 32 all occur. `LW`/`SW` use negative and positive offsets and wrap-around bases. `LW` reads program words. A second seed (4242, 20,000 programs) also gave 0 mismatches.

4. **NIT: `run-rvcc.sh` on the Mac (as the gate runs it) does not run `rvcc`.** It simulates the committed images and prints `PASS (committed images, rvcc not run)`. If `compile`, `rvcc` or the image format changes, the images go stale and the gate still passes. For this commit, the reviewer rebuilt `rvcc` from scratch and ran `RVCC=… run-rvcc.sh --regen`. The 82 images and `expected.txt` came out byte-identical to the committed ones (`diff -r` exit 0), with `rvcc` SHA-256 `fd085845…` as recorded in `docs/m4.md`.

5. **NIT: in `--regen` mode the final `cmp` loop in `run-rvcc.sh` is vacuous.** It compares the new images with copies of themselves made a few lines earlier. The meaningful check is a `git diff` of `sim/m4/images/` afterwards, which the reviewer did (finding 4). Consider having `--regen` print `git status --short sim/m4/images`.

6. **NIT: `xcheck/run.sh` from the Mac moves about 26 MB to and from the box for each run.** The reviewer's run took 8 min (25 s of CPU); the xcheck agent reported 25 s. Over a slow link this could hit a gate timeout. Running all of it on the box (11 s there) avoids that.

7. **NIT: stale text in `docs/m4.md`.** The status line still says "in progress" though every link in section 1 now has an entry in section 10. Section 4, "Plan for the proof", is still written as a plan; it could say "done, see section 10". Section 1's A-numbers (A1–A7 as links) differ from the task's A1–A7 (requirements). Readers who cross-reference the two may be confused.

8. **NIT: `State.pc` is not read modulo 2^32 in `specs/RV32I.antt`.** The file header says "Every read is taken modulo 2^32". `step` reads `s.pc % 4` and fetches at `s.pc / 4` without `word`. Only `next` wraps. This does not matter for `Computes`, which fixes `s.pc ≡ word (4 * b)`, nor for `view`, whose `pc` is a `u32`. But the header overstates.

## Review of the questions in the brief

**Compile contract.** `src/lib.rt` has `#[total] compile(expr: &Expr) -> Vec<u32>`, `requires { need expr.now ≤ 21 }`, `ensures { Computes result expr.now }`. `Computes` in `specs/Compile.antt` quantifies over every `State` `s` (every register state and every memory, inputs included) and every base `b`. Its hypotheses are `s.pc ≡ word (4 * b)` and `Loaded s.mem b code`. These two say "the emitted words are in memory at `base` and execution starts there". They are part of the owner's statement, not extra preconditions. The conclusion is:
- `run (length code) s ≡ Some t`: exactly `len` steps, none of them trapping;
- `reg t 10 ≡ eval e (inputs s.mem)`;
- `t.pc ≡ word (4 * b + 4 * length code)`;
- `t.mem ≡ s.mem`: the scratch region is empty, which is stronger than required.

The inputs may overlap the code, and no hypothesis forbids it. The theorem still holds, because `eval` reads the same memory. `docs/m4.md` section 4 quotes the statement exactly. Verdict: the owner's contract, not weakened, with no added preconditions.

**Escape hatches.** The reviewer grepped `proofs/rattle-rv` and `proofs/spec-twice` (all files) for `proved = False`, `unproved`, `axiom(s)`, `postulate`, `sorry`, `admit`, `extern`, `ffi` and `unsafe`. The only matches are a comment in `sort4_props.sv` ("There are no `assume` statements") and `${!mutants[@]}` in `mutants.sh`. The BUILD files have no `proved`, `axioms` or unproved-module attributes. The fresh build logs print no axiom, and Rattle prints every axiom a crate uses. `#[unconfined]` appears only on I/O functions in `rvcc`, `xstep` and `verdicts`. Per Rattle's GUIDE it allows I/O; it does not skip proofs.

**`specs/RV32I.antt` against the RISC-V manual and riscv-formal** (`build/riscv-formal/insns/insn_{lui,addi,lw,sw,add,sub,sll,slt,sltu,xor,srl,sra,or,and}.v` at the pinned commit):

| Instr. | Decode | Semantics | Agrees |
|---|---|---|---|
| LUI | opcode `0x37`; imm = bits 31:12 | `rd = imm << 12` | yes |
| ADDI | `0x13`, funct3 0; imm = bits 31:20 | `rd = rs1 + sext12(imm)` mod 2^32 | yes |
| LW | `0x03`, funct3 2 | addr = `rs1 + sext12(imm)`; misaligned → `None` (riscv-formal: trap under `ALIGNED_MEM`, which `checks.cfg` sets) | yes |
| SW | `0x23`, funct3 2; imm = `funct7*32 + rd` = bits 31:25 and 11:7 | aligned word store; misaligned → `None` | yes |
| ADD/SUB | `0x33`, funct7 0/32, funct3 0 | mod 2^32 | yes |
| SLL/SRL/SRA | funct3 1/5/5, funct7 0/0/32 | shift count `rs2 % 32`; SRA sign-fills (`sra` checked at k = 0 and k = 31) | yes |
| SLT/SLTU | funct3 2/3 | signed by flipping bit 31, unsigned | yes |
| XOR/OR/AND | funct3 4/6/7 | bitwise | yes |

`x0` reads as 0 even when written. `pc` steps by 4 modulo 2^32. A fetch at a `pc` that is not a multiple of 4 gives `None`. Any other opcode or funct7 gives `None`. `specs/Interpret.antt` (`view`, `StoresBeyond`, `InRange`) is sound. `InRange` appears only in contracts of private functions. The three clauses of `step` cover all three `Outcome` variants, so `step` cannot claim `Outside` or `Stop` falsely.

**xcheck.** `compare.py` requires byte-equal lines of 288 words: `pc`, `x1`..`x31` and all 256 memory words. Then `run.sh` does `cmp` of the whole files. `tb_xcheck.v` also fails the run if the core traps, accesses outside memory, does not retire exactly `n` or fetches more than `n`. Three broken cores are detected. The generator is reviewed under finding 3.

**Track B specs.** Rattle `sort4` has `ensures ascending { specs.Ascending result }` (unsigned `≤` chain over ℕ) and `ensures same { ∀ v. count v result ≡ count v input }`. `sort4_spec.svh` has the same `ascending` (unsigned `[31:0]` compares). It also has `count`, and `sort4_props.sv` asserts count equality for an `anyconst` `v`, which is the same as "for all `v`". The SBY check is BMC to depth 83 (cycle 82). In `rtl/proofchip_core.v`, `HALT` is left only on reset (`default: state <= HALT`), and no memory request is made in `HALT`. With `a_halts` from cycle 79, the bound therefore covers the complete run, as `docs/m4.md` says. `a_at_ebreak`, `a_accesses` (all four outputs written, no other access) and the 3 covers make it non-vacuous. Memory that is always ready is an assumption, stated in the doc.

**`docs/m4.md` claims vs. runs.** Matched: 0 open goals, with `bazel build //...` exit 0 for both modules. Also matched: `rvcc`, `xstep` and `rattle` hashes (`fd085845…`, `9ecc7ffa…`, `f33002fb…`); xcheck counts (165,369 instructions; minimum 11,644 for `AND`); broken-core counts 118, 173 and 241; 82 of 82 end-to-end; Track B times and the verdict split 2105/876/729/290; 4 planted Rattle bugs and 4 planted binaries refused; 44/44 core proofs. One small difference: the reviewer's fresh Track A build took 218 s, not 264 s.

## What was run

Mac: `b466601`, core SHA-256 `dd1e3738a31e…`. Box: fresh export of `b466601`, official `~/rattle/rattle/build/rattle` (`f33002fb…`).

| Command | Where | Observed |
|---|---|---|
| `git diff --stat main...m4-rattle -- rtl contracts .github` | Mac | empty |
| `bazel build --jobs=10 //...` in `proofs/rattle-rv` | box, new folder | exit 0, 218 s, 90 actions; no axiom printed |
| `USE_BAZEL_VERSION=9.3.1 bazel build --jobs=10 //...` in `proofs/spec-twice` | box, new folder | exit 0, 276 s |
| `bazel build //...` in a copy of `proofs/spec-twice`, default Bazel, no `.bazelversion` | box | Bazel 9.4.0: exit 0, 236 s, 81 actions |
| 10 reviewer mutants, `bazel run //:rvc.dev` each (`sim/build/review-m4/mut.sh`, not committed) | box | control passes its trial; **10 of 10 refused**. Mutants: `>>` emitted as `SLL`; `ADDI` low part +1; limit raised to 100; `Var` emitted as `ADDI`; interpreter `SRA` with 4-bit count; `LW` reads next word; `SW` drops imm[4:0]; `SW` also clears `x1`; spec `SRA` with 4-bit count; spec without sign extension |
| `proofs/rattle-rv/xcheck/run.sh` | box | XCHECK PASS: seed 20261223, 10,000 programs, 0 mismatches; 3 of 3 broken cores detected |
| `proofs/rattle-rv/xcheck/run.sh 20000 4242` | box | XCHECK PASS: 20,000 programs, 0 mismatches |
| `proofs/rattle-rv/xcheck/run.sh` (gate path: xstep built and run on the box via `rr.sh`) | Mac | exit 0, 10,000 programs, 0 mismatches, 3 of 3 broken cores detected; 8 min |
| `RVCC=bazel-bin/rvcc/rvcc sim/m4/run-rvcc.sh --regen`, then `diff -r` against the committed images | box | exit 0; 82 of 82 `--eval`/`--len` agree with `eval.py`; 8 of 8 bad inputs refused; images and `expected.txt` byte-identical |
| `sim/m4/run-rvcc.sh` | Mac | exit 0: 82 of 82 on `proofchip_core`, 82 of 82 through the F2 wrapper, 2 of 2 negative runs fail |
| `sim/f2/run-tb.sh` | Mac | exit 0; 3944 checks, 0 errors; 3 of 3 negative runs fail |
| `USE_BAZEL_VERSION=9.3.1 proofs/spec-twice/box.sh` | box | exit 0; `vectors/rattle.txt` regenerated byte-identical to the committed one |
| `USE_BAZEL_VERSION=9.3.1 proofs/spec-twice/box.sh --negative` | box | exit 0; control passes; `network`, `lost`, `swapped`, `strict` rejected |
| `proofs/spec-twice/run.sh` | Mac | exit 0, 9.5 s; all 11 items PASS (Bitwuzla and ABC proofs, 3 covers, 5 planted-bug runs, 4000 vectors agree) |
| `contracts/run-proofs.sh 8 bitwuzla` | Mac | **44/44 PASS**, exit 0 |
| grep for escape hatches (see above) | Mac | none |

Not done by the reviewer: the author's `mutants.sh` (the reviewer used separate mutants instead); any run with wait states for Track B; anything on F2.

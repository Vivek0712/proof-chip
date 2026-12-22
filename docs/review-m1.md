# M1 independent review

Reviewed: branch m1-core at 8d0aab5 (`rtl/proofchip_core.v` SHA-256 `dd1e3738a31e...`), on 2026-12-22 local time. The reviewer did not write the code, and nothing below relies on the builders' results unless it says so.

## Verdict

**No RTL defect found. One BLOCKING finding, in the documentation.** The rest are NITs, some for the owner.

**Gate: 44/44 PASS, exit 0**, observed by the reviewer with `contracts/run-proofs.sh 8 bitwuzla`. The riscv-formal checkout was at the pinned commit, with no modified tracked files.

## Findings

1. **BLOCKING: `docs/design.md` makes false statements about the current state.** Acceptance criterion 2 depends on this file.
   - The status line says "design only. No RTL existed when this was written, and nothing here has been proved."
   - Section 8 has a heading "Blocker: the gate cannot pass as frozen". The owner fixed that in c9fad9b, and the gate passes.
   - Fix: update the status line, replace the blocker text with the current result, and link to `docs/proofs.md`.

2. **NIT (owner): the gate cannot see three classes of bug.** These are a wrong fetch address, SYSTEM or illegal instructions that execute, and FENCE trapping. `docs/proofs.md` says so correctly. This RTL is correct in all three (see "Extra checks"), but CI would not catch a later regression, because it runs neither `sim/tb_core.v` nor `tests/review/`. Suggestion: run both in CI, or add `ill` and `bus_*` checks. The stock `ill` check only tries instruction word 0, so it would not catch an ECALL bug.

3. **NIT: `pc_bwd` passes vacuously.** I confirmed this from the check's source and by re-running `proofs/sanity.py cover` (43/44 non-vacuous). `docs/proofs.md` already discloses it. Quote "44/44, one of them vacuous" in the pull request.

4. **NIT: `halted` is not gated with `rst`** (`rtl/proofchip_core.v:230`). It is unknown before the first reset edge, and stays high in the first reset cycle after a halt. The request and RVFI valid outputs are gated. Either gate it or document it in design section 5.

5. **NIT: `RESET_PC` alignment is only a comment** (`rtl/proofchip_core.v:13`). With a misaligned value, the first instruction that falls through traps, because `pc_plus4` is then misaligned. The comment at line 198 relies on the alignment. The gate proves only the default value, 0.

6. **NIT: `verilator --lint-only -Wall` exits 1**, with two harmless UNUSEDSIGNAL warnings (`jalr_target[0]`, `load_shifted[31:16]`). Waive them in the source so that a new warning stands out.

7. **NIT: `sim/tb_core.v` resets the core only at the start and out of HALT**, never during a fetch or a waiting load or store. The extra checks below cover that case.

8. **NIT (owner): `contracts/run-proofs.sh` reuses `build/riscv-formal` without checking that it is clean.** Local edits to the checker files would survive `git checkout` and could affect a local result. CI is not affected, since it starts from a fresh clone.

9. **NIT (owner): this branch changes `contracts/checks.cfg`** (c9fad9b, adds the `[cover]` section). The change looks right and matches the design's suggestion. All commits use one git identity, so I cannot tell from git who made it. The owner should confirm it when reviewing the pull request.

## What was checked by reading

| Area | Result |
|---|---|
| Decode and immediates | Match RV32I. SLLI, SRLI and SRAI with `shamt[5]` set, and other reserved `funct7`/`funct3` values, trap. FENCE ignores its reserved fields, as the specification asks |
| x0 | No storage, reads 0, never written. A load to x0 still makes its memory access and can still trap |
| Misaligned access | Traps with no request and no register write |
| Misaligned jump | Traps for JAL, JALR and taken branches only. The link register is not written |
| JALR with `rd` = `rs1` | Uses the old `rs1` value |
| Reset | Synchronous. Drops a waiting request. No register write while `rst` is high |
| RVFI | All 21 signals are present and driven from the datapath's own wires. They match `rvfi.rst` |
| Wrapper | Memory inputs are free. The only assumption is the liveness wait limit |

## Extra checks

The harness is `tests/review/review_props.sv`, run with `tests/review/run.sh`. It is not part of the gate. Its list of legal encodings is written separately from the RTL.

| Check | Result |
|---|---|
| Unbounded proof (k-induction), `rst` free in every cycle after the first, `RESET_PC` = 0x80000100 | PASS |
| Register values survive any reset pattern: bounded, 18 cycles, one arbitrary register | PASS |
| Cover: all 7 targeted situations are reachable | PASS |
| 5 injected bugs, including the 3 that the gate misses | All 5 caught |
| `sim/tb_core.v` | TB PASS, 34 tests, 0 errors |
| Yosys synthesis and `check` | 0 problems |

The unbounded proof covers:

- every encoding outside the implemented RV32I list traps, with no register write and no memory request;
- listed non-jump instructions trap only on a misaligned address;
- FENCE is a no-op;
- the fetch address is always the architectural PC, and `rvfi_insn` is the word fetched there;
- data port transfers match RVFI one to one;
- requests stay stable while waiting;
- `rvfi_order` has no gaps, HALT is permanent until reset, and there is no activity during reset.

A first attempt at the register check with 24 cycles was stopped after about 10 minutes. It had found no counterexample up to that point.

## Is any RTL copied?

**No sign of it.** I compared 12-token sequences, ignoring comments, against every `.v` and `.sv` file in `refs/riscv-formal` and `refs/picorv32`.

- `rtl/proofchip_core.v`: the longest match is 18 tokens, the constant assignments to `rvfi_intr`, `rvfi_mode` and `rvfi_ixl` that also appear in VexRiscv. The RVFI signal names force these.
- `proofs/wrapper.sv`: matches of up to 46 tokens with nerv's wrapper, all memory port declarations. This is interface boilerplate, which the task allows, and not RTL.

This compares text only. It would not detect a rewrite with renamed signals. nerv, which I also read in part, has a different interface and structure.

## Not verified

- The 37 `insn_*` results are still bounded, at cycle 20. The unbounded proof does not cover arithmetic results, load and store data values, or branch targets.
- `proofs/sanity.py mutate` was not re-run. Its 12/12 result is the prover's claim.
- The gate was not run from a fresh clone, and CI was not observed.
- Timing, area and FPGA behaviour were not checked.

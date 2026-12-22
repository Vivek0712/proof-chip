# Independent review: compiled C program demo (issue #3)

Reviewed commit: `d6e86c9` on `demo-program`, against `origin/main` at `66b7fa2`.
Date: 2026-12-22. The reviewer did not write the code under review.

## Verdict: PASS

No blocking findings in the demo code. Acceptance criteria 3 and 4 were still
open when this was written; see the table.

| Criterion | Result |
|---|---|
| 1. `PROGRAM PASS` on macOS and Linux | Met; run on both |
| 2. Testbench fails on a wrong expected value | Met; see below |
| 3. `contracts/run-proofs.sh` proves 44/44 on the branch | **Not run in this review.** Its inputs do not differ from `main` |
| 4. Pull request to `main` is open | **Not yet**: `gh pr list --head demo-program` returned none |

## What was run

`sim/run-program.sh`, unmodified:

| Host | GCC | Icarus | Result |
|---|---|---|---|
| macOS | `riscv64-elf-gcc` 16.2.0 | 13.0 | `PROGRAM PASS`, exit 0 |
| Debian 13 aarch64, offline container | `riscv64-unknown-elf-gcc` 14.2.0 | 12.0 | `PROGRAM PASS`, exit 0 |

Both gave cycles=1118, retired=345, checksum `00057e09`. A separate Python
calculation gave the same 20 values and checksum.

`git diff --stat origin/main -- rtl proofs contracts .github` is empty.

## Can it fail?

Each change was made in its own scratch copy under `sim/build/review/`
(git-ignored, not committed). An unchanged control copy passed.

| Change | Output | Exit |
|---|---|---|
| Testbench: expected fib(7) set to 14 | `FAIL fib[7] = 13, want 14` | 1 |
| Program: `fib[1] = 2` | `FAIL fib[1] = 2, want 1`, and further values | 1 |
| Startup: final `ebreak` replaced by an illegal instruction | `FAIL halted by insn 00000000 at pc 00000024, want EBREAK` | 1 |

The built-in `+corrupt=N` option was run with 0, 7, 19 and 20, and with 21,
which is out of range. All five printed `PROGRAM FAIL` and exited 1. On Linux
only `+corrupt=7` was run; it also failed as intended.

## Non-blocking notes

- CI (`.github/workflows/proofs.yml`) runs the proofs on pull requests to
  `main`, but not `sim/run-program.sh`, so later changes could break the demo
  unnoticed. That directory is owner-only.
- The checksum is read from `dut.regs[10]`, an internal signal. Renaming the
  register file in the RTL would break the testbench build, not hide an error.

## Not checked

- `contracts/run-proofs.sh`: it writes to `build/`, outside this task's write
  scope. The proofs run in CI on the pull request should settle criterion 3.
- `sim/tb_core.v` was not rerun.
- The timeout path and the out-of-memory access checks were read, not exercised.
- No bug was injected into the RTL.
- x86-64 Linux was not tested.

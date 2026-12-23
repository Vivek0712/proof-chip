# Proof status

## Gate result

**44/44 PASS** from `contracts/run-proofs.sh 8 bitwuzla` (exit 0), run on 2026-12-22 (local time).

| Item | Value |
|---|---|
| RTL | `rtl/proofchip_core.v` from commit b999bc7, SHA-256 `dd1e3738a31e...` |
| Wrapper | `proofs/wrapper.sv` from commit 1426c92 |
| riscv-formal | c992aa6 (pinned by the gate) |
| Tools | Yosys 0.72+post, SBY 0.72, Bitwuzla 0.11.1 |
| Run time | about 12 s with 8 jobs |

The 44 checks are 37 `insn_*` (one per RV32I instruction, without FENCE, ECALL and EBREAK) plus `reg`, `pc_fwd`, `pc_bwd`, `liveness`, `unique`, `causal` and `cover`.

No check failed on this RTL, so there are no RTL findings from the gate.

**One of the 44 passes is empty: `pc_bwd`.** See below.

**M3 re-run:** 44/44 PASS again (exit 0, 34 s) on 2026-12-23, branch f2-aws at a18cbb5, same tools. `rtl/proofchip_core.v` is unchanged: SHA-256 `dd1e3738a31e39dbe099fe804b0e2930b64cf4a1a50d5c61d20a5ca5405d40d1`. The gate reads only `rtl/*.v`, so it says nothing about `rtl/f2/`.

## Assumptions in the wrapper

- `imem_ready`, `imem_rdata`, `dmem_ready` and `dmem_rdata` are free in every cycle. This covers any memory contents and any ready timing.
- In the `liveness` check only, each port waits at most 3 consecutive cycles. The generator turns this on with `RISCV_FORMAL_FAIRNESS`.
- There are no other assumptions in the wrapper.

## Can the checks fail?

A pass is worthless if the check can never fire. `proofs/sanity.py` tests this. It is not part of the gate, and it works on copies below `build/sanity/`.

### `proofs/sanity.py cover`: 43/44 non-vacuous

Each check is re-run in cover mode.

- For all 37 `insn_*` checks, the instruction can retire without a trap in the check cycle (20).
- For `reg`, `pc_fwd`, `liveness`, `unique` and `causal`, every assertion can be reached with its guard true.
- **`pc_bwd` is vacuous.** It compares PCs only if instruction N+1 retires *before* instruction N. An in-order core with one retirement per cycle never does that. This is a property of the check and not a fault in the wrapper or the RTL. `pc_fwd` proves the same link between consecutive PCs and is not vacuous, so nothing is lost.

### `proofs/sanity.py mutate`: 12/12 injected bugs caught

The unmodified gate script runs on copies of the core with one bug each. An unmodified control copy passes all checks.

| Injected bug | Failing checks |
|---|---|
| SRA shifts logically | `insn_sra`, `insn_srai` |
| BLTU/BGEU compare signed | `insn_bltu`, `insn_bgeu` |
| LB does not sign-extend | `insn_lb` |
| JALR keeps target bit 0 | `insn_jalr` |
| Misaligned halfword access does not trap | `insn_lh`, `insn_lhu`, `insn_sh` |
| Misaligned jump does not trap | `insn_jal`, `insn_jalr`, 6 branch checks |
| Writes to x31 are lost | `reg` |
| PC register gets the wrong value | `pc_fwd` |
| Core stops after a store | `liveness` |
| `rvfi_order` never increments | `unique`, `liveness` |
| `rvfi_order` is swapped in pairs | `causal`, `reg`, `pc_fwd`, `pc_bwd`, `liveness` |
| Core never retires | `cover` (the other 43 end in ERROR: no retirement to check) |

## What the gate does not prove

Three more injected bugs **pass all 44 checks**. They mark real gaps:

| Injected bug | Why the gate misses it |
|---|---|
| Fetch address is inverted | RVFI reports the PC, and no check compares it with `imem_addr`. Needs riscv-formal's `bus_*` checks |
| ECALL runs as a no-op | No check covers illegal or SYSTEM instructions (`ill` has no depth) |
| FENCE traps | riscv-formal generates no `insn_fence` check |

Closing the first two needs a change to `contracts/checks.cfg`, which only the owner can make. Until then these areas rest on review and on the directed simulation in `sim/tb_core.v`, which is not exhaustive.

Other limits:

- All results are bounded, from reset. `insn_*` checks look at retirements in cycle 20 only, `reg` in cycle 25, and `pc_fwd`, `liveness`, `unique` and `causal` in cycle 30. They are not unbounded proofs.
- Request stability while waiting (design section 3, rule 2) is not checked.
- `rvfi_mode` and `rvfi_ixl` are not checked.

## Reproduce

```
contracts/run-proofs.sh 8 bitwuzla   # the gate; results in build/proof-status.txt
python3 proofs/sanity.py cover       # needs the gate's generated checks
python3 proofs/sanity.py mutate
```

## Netlist equivalence (M2)

`proofs/equiv/run-equiv.sh` proves the iCE40 netlist of the core equivalent to the RTL. It is not part of the gate. Results, assumptions and limits are in [fpga.md](fpga.md), section 12.3.

## Gowin netlist equivalence (M5)

`proofs/equiv-gowin/run.sh` (after `sim/gowin/build.sh`) proves the `synth_gowin` netlist of the core equivalent to the RTL (unbounded 2-induction, with a cover check; 13 broken netlists, all rejected on the placed netlist, while on the standalone netlist 12 are rejected and 1 is proven equivalent, so it is not a break). It also proves the routed netlist from nextpnr equal to the synthesised netlist for the whole Tang Nano 4K design: flip-flops and block RAMs are matched one to one, and the logic is proved equal by SAT. It is not part of the gate. Results, assumptions, the trusted Gowin block RAM and routed-cell models, and which layer is proven and which only simulated, are in [gowin.md](gowin.md), section 11.2.

## AXI4-Lite slave of the F2 design (M3)

`proofs/f2/run-axil.sh --negative` checks `rtl/f2/f2_axil_slave.v`. It is not part of the gate. Results, assumptions and limits are in [f2.md](f2.md), section "Formal checks of the AXI slave".

# proof-chip

A small processor whose circuit is proved, not only tested, against a formal specification of its instruction set.

**Status: phase 0 (setup). Nothing is built or proved yet.**

## Goal of milestone 1

A minimal RV32I core (single-issue, in-order) written in Verilog, checked with SymbiYosys against a formal model of the RISC-V base integer instructions. Every instruction the core retires must match the specification; a check that cannot be closed blocks the merge.

## Layout

| Path | What |
|---|---|
| `spec/` | The formal instruction-set specification the core is checked against |
| `rtl/` | The Verilog circuit |
| `proofs/` | SymbiYosys jobs and the properties they prove |
| `contracts/` | Frozen contracts: the properties a change may not weaken. Changes here need the owner's review |
| `docs/` | Design notes and decisions |

Simulations, use cases, factory test tickets and metrics live in the separate `proof-chip-harness` repository, which pins a commit of this one.

## Rules

- `main` is protected. Only the owner merges.
- The proof check is required. A pull request that leaves a proof open, or edits `contracts/` without the owner's review, cannot merge.
- Agents work in sandboxes and never hold merge rights.

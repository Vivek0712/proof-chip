# Contracts (owner-only)

These files define what "proved" means for proof-chip. Agents cannot change them (KrewKal policy rule `frozen-contracts-and-ci`, CODEOWNERS, and the required CI check).

| File | What it fixes |
|---|---|
| `checks.cfg` | ISA (RV32I), one instruction retired per cycle, proof depths, solver |
| `run-proofs.sh` | The gate: pins riscv-formal at commit c992aa6, builds the checks for `rtl/*.v` plus `proofs/wrapper.sv`, and passes only if every generated check is PASS |

The core must expose the RISC-V Formal Interface (RVFI) through `proofs/wrapper.sv`, as riscv-formal documents. The core itself is written for this project; copying another core's RTL is not allowed.

# Contracts (changes are the owner's decision)

These files define what "proved" means for proof-chip. Changing them is the owner's decision. During the build, a policy on the build machine was set to refuse agents' edits to them. GitHub requires the `proofs` check on every pull request to `main`; `CODEOWNERS` names the owner, but GitHub does not require that review, so read any change here before merging it.

| File | What it fixes |
|---|---|
| `checks.cfg` | ISA (RV32I), one instruction retired per cycle, proof depths, solver |
| `run-proofs.sh` | The gate: pins riscv-formal at commit c992aa6, builds the checks for `rtl/*.v` plus `proofs/wrapper.sv`, and passes only if every generated check is PASS |

The core must expose the RISC-V Formal Interface (RVFI) through `proofs/wrapper.sv`, as riscv-formal documents. The core itself is written for this project; copying another core's RTL is not allowed.

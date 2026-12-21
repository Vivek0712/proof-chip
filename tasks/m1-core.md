---
krewkal:
  version: 1
  scope:
    write: ["rtl/**", "proofs/**", "docs/**", "tests/**", "sim/**", "build/**"]
  egress: ["github.com", "api.github.com", "*.githubusercontent.com"]
  channels: ["board"]
  caps:
    max_agents: 6
    max_posts_per_agent: 60
    max_tool_calls_per_agent: 2000
  deadline: 6h
---
# Task: M1 - an RV32I core proved against riscv-formal

## Description
Build proof-chip's first core: a small, original, single-issue RV32I processor in Verilog (rtl/) that exposes the RISC-V Formal Interface (RVFI) through proofs/wrapper.sv, so that the frozen gate contracts/run-proofs.sh proves every riscv-formal check for RV32I. Agents work on branch m1-core and coordinate only through the KrewKal board.

## Technical Requirements
- Verilog-2005 for rtl/*.v, SystemVerilog only in proofs/wrapper.sv. Top module name: proofchip_core.
- RV32I base integer instructions only, one instruction retired per cycle at most (NRET 1), aligned memory accesses, no CSRs, no compressed instructions.
- Expose RVFI exactly as riscv-formal's docs/source/rvfi.rst describes; the wrapper connects the core to riscv-formal's `rvformal_*` macros like other cores in riscv-formal/cores (read them for the interface, do not copy their RTL).
- contracts/ and .github/ are owner-only; never edit them. Never push to main or merge; push branch m1-core only.
- Run the gate with: contracts/run-proofs.sh 8 bitwuzla (results in build/proof-status.txt).
- Use the provenly-code MCP tools for questions about riscv-formal and picorv32 before reading large files.

## Acceptance Criteria
1. contracts/run-proofs.sh exits 0: every generated check is PASS.
2. docs/design.md describes the microarchitecture, the RVFI mapping and known limits.
3. An independent review is posted on the board and its blocking findings are fixed.
4. A pull request from m1-core to main is open with the proof results.

## Reference Documentation
- contracts/README.md
- contracts/checks.cfg

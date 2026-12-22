---
krewkal:
  version: 1
  scope:
    write: ["rtl/**", "proofs/**", "docs/**", "tests/**", "sim/**"]
  egress: ["github.com", "api.github.com", "*.githubusercontent.com"]
  channels: ["board"]
  caps:
    max_agents: 16
    max_posts_per_agent: 60
    max_tool_calls_per_agent: 2000
  deadline: 6h
---
# Task: M2 - proofchip_core on an FPGA, built and checked without a board

## Description
Take the proved core (rtl/proofchip_core.v, 44/44 riscv-formal checks) through the open-source FPGA flow for the Lattice iCE40 UP5K on the iCEBreaker board, and show, without hardware, that the routed design runs real programs and still matches the proved RTL. Agents work on branch fpga-sim and coordinate only through the KrewKal board. No board is attached: everything is synthesis, place and route, timing analysis and simulation.

## Technical Requirements
- Do not change rtl/proofchip_core.v unless a finding makes it necessary; if you do, the gate contracts/run-proofs.sh 8 bitwuzla must still pass 44/44.
- New RTL in rtl/fpga/ (Verilog-2005): a small SoC `proofchip_soc` (core + on-chip memory for program and data, e.g. SB_SPRAM256KA or block RAM, loaded from a hex image) + a memory-mapped UART transmitter (115200 baud from the 12 MHz clock) + LEDs + a "done" indication, and a board top `proofchip_icebreaker` with rtl/fpga/icebreaker.pcf.
- Programs: sim/programs/fib.c plus sort.c and primes.c (port them from ~/proof-chip-work/proof-chip-harness/demo/product/programs/, keep crt0.S/link.ld variants under sim/fpga/ if the memory map differs). Each program prints its result over the UART; expected values: fib a0 = 359945, sort 32 swaps and sorted output, primes 25 primes below 100.
- Flow script sim/fpga/build.sh (tools on PATH: yosys, nextpnr-ice40, icepack, icetime): synth_ice40, nextpnr-ice40 --up5k --package sg48 at 12 MHz, icepack, and a report at build/fpga/report.txt with LUT/FF/BRAM/SPRAM use and the maximum frequency nextpnr reports. Exit non-zero if timing fails at 12 MHz.
- Gate-level simulation sim/fpga/run-gatesim.sh: simulate the synthesised netlist (yosys write_verilog with the iCE40 cell models) and, if practical, the post-route netlist (icebox_vlog), running all three programs with a testbench UART receiver; exit 0 only if every program's UART output matches the expected values. Also run the same programs on the RTL SoC for comparison.
- Equivalence: proofs/equiv/ holds a script that proves the synthesised proofchip_core netlist equivalent to rtl/proofchip_core.v (Yosys equiv_make/equiv_simple/equiv_induct with equiv_status -assert, or an SBY miter), plus docs of exactly what is and is not covered.
- contracts/ and .github/ are owner-only; never edit them. Never push to main or merge; push branch fpga-sim only.
- Use the provenly-code MCP tools for questions about riscv-formal before reading large files.

## Acceptance Criteria
1. sim/fpga/build.sh exits 0 and writes build/fpga/proofchip.bin and build/fpga/report.txt; timing met at 12 MHz.
2. sim/fpga/run-gatesim.sh exits 0: fib, sort and primes give the expected UART output on the gate-level netlist.
3. The equivalence script in proofs/equiv/ passes, and contracts/run-proofs.sh still reports 44/44.
4. docs/fpga.md describes the SoC, memory map, flow, resource use, Fmax, what the equivalence covers and known limits.
5. An independent review is posted on the board and its blocking findings are fixed.
6. A pull request from fpga-sim to main is open with the results.

## Reference Documentation
- docs/design.md, docs/programs.md, docs/proofs.md
- sim/tb_prog.v, sim/run-program.sh, sim/programs/

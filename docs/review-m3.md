# Independent review: M3 F2 Custom Logic (f2-aws at c1c6048)

Date: 2026-12-23. The reviewer wrote none of this code. There is no Vivado or F2 instance here, so nothing below is an XSIM, timing or hardware result.

**Verdict: no blocking finding. The branch is ready for the owner's XSIM run and Vivado build.** One of two gate runs reported a false failure; see finding 1.

## Findings

1. **NIT (gate, not the design): one gate run ended 43/44, exit 1. The failure was false.** `reg_ch0` returned a counterexample; a full second run gave 44/44, exit 0. Evidence that the core is not at fault:
   - The core, wrapper, `checks.cfg` and riscv-formal commit are the expected ones.
   - A rebuilt solver model is byte-identical to the failing one. It passes with Bitwuzla (2 runs) and Yices (1 run).
   - The failing trace contradicts itself: `x19` holds `fffffff8` up to step 24 and reads `47d877fa` at step 25, with no write between.
   - The same inputs on the RTL in Icarus read `fffffff8`, which is correct.

   The cause of the wrong solver answer is unknown. The machine had a load average of about 35 and almost full swap; that is a circumstance, not a proven cause. Suggestion for the owner: treat a single FAIL as real until its trace is replayed on the RTL, and record this event in `docs/proofs.md`. A wrong answer in the other direction would not be visible, so a second solver on the gate is worth considering.

2. **NIT (timing risk): the core's late `dmem_valid` drives the clock enable of the 69 capture registers.** `start` includes `dmem_valid` and enables `fetch_q`, `addr_q`, `wmask_q` and `wdata_q` (`rtl/f2/proofchip_f2.v:123`, `:143-150`). `dmem_valid` depends on the register read, the address adder and the branch or jump target check. `docs/f2.md` section 7 says that nothing may be added to such paths.
   - Not measured. The Vivado report decides whether it matters.
   - If this path fails: enable the capture with `!s1 && !s2 && !ack` alone, and use the valid signals only for `s1`. A capture without a request is harmless, because `s1` stays 0.

3. **NIT: stale text in `docs/f2.md`.** The status line says that nothing has been simulated or run. Section 7 gives `imem_ready = ack && imem_valid`; the RTL uses `ack && fetch_q`. Section 14 says that the slave "is to be checked formally"; it has been. Section 13 has no testbench results yet.

4. **NIT: the `comb_path` negative test cannot tell a rejection from a tool error.** `comb_check` in `proofs/f2/run-axil.sh:44-50` writes FAIL for any Yosys error, and FAIL is the expected result for that broken copy. The other 12 broken copies report which assertion caught them.

## What was run

All on c1c6048, core SHA-256 `dd1e3738a31e...`.

| Command | Observed |
|---|---|
| `sim/f2/run-tb.sh` | exit 0; 3944 checks, 0 errors; fib 359945, sort 32, primes 25; 3 of 3 negative runs fail as intended |
| `sim/f2/check-tb.py` | 19 of 19 broken RTL copies caught |
| `proofs/f2/run-axil.sh --negative` | exit 0; unbounded proof, 25-cycle check, covers and structural check PASS; 13 of 13 broken copies rejected |
| `contracts/run-proofs.sh 8 bitwuzla`, run 1 | **43/44, exit 1** (finding 1) |
| `contracts/run-proofs.sh 8 bitwuzla`, run 2 | 44/44, exit 0 |
| `make -C sim/f2/host test` | 19 of 19 cases pass, simulated device |
| `sim/f2/run-hdk-check.sh` | lint clean; HDK test passes with the builder's stub |
| HDK test with the HDK's own `axil_bfm.sv` in Verilator (reviewer's bench) | passes; A0 359945, 2039 cycles, 349 retired |
| `proofchip_run.c` against the real SDK headers | compiles with `-Wall -Wextra -Werror`; not linked |
| `fib_image.svh` against a fresh build | identical |
| Yosys structural check of `proofchip_f2` | no latches, asynchronous resets or multiple drivers |

The reviewer's BFM bench matters because the builder's stub sends AW and W together, while the HDK model sends W 20 ns after AW. It has no AXI protocol checker, so XSIM is still needed.

## What was compared by reading

- **Ports and tie-offs.** `cl_proofchip.sv` was compared with `CL_TEMPLATE.sv` by `diff`. The differences are the module name, a comment and the OCL section. The port list is the same `cl_ports.vh`, all 17 OCL connections go to the right signals, and the ID values are the template's. The two OCL `user` inputs are unused, as in the template.
- **Clock and reset.** There is one clock, `clk_main_a0`. `rst_main_n` is synchronous to it according to `cl_ports.vh`, and it is registered once before use. There is no clock crossing.
- **AXI4-Lite.** Reading agrees with the proof: AW and W in any order, one outstanding request per direction, stable responses, no input-to-output path.
- **Core bus.** Using `fetch_q` for the ready signals is equivalent to the design text, because the core holds a request until `ready`. A stop during an access suppresses the RAM write.
- **Register map.** The offsets, `STATUS` bits, `CONTROL` values, ID and version agree between the RTL, `docs/f2.md`, `proofchip_run.c` and the HDK test.
- **HDK test.** It uses the template's structure and the HDK's task names and arguments. Polling is limited, every mismatch is counted, and the result comes from `report_pass_fail_status()`.
- **HDK flow.** The build scripts copy and read both `.v` and `.sv` files, so all five RTL files reach synthesis and XSIM. `make-cl-dir.sh` was read, not run.

## Not verified

- XSIM, the Shell model as a whole and its protocol checker.
- Vivado synthesis, timing, and the block RAM result. Yosys maps `f2_ram` to 16 RAMB36, but to 32 when it flattens the whole design first. The Vivado utilisation report should show 16.
- The SDK library, PCIe and a real F2 instance.
- The register decode, RAM and core bus are tested, not proved.

Acceptance criteria 2, 3 and 6 are still open: the XSIM log, the Vivado build and the pull request. Criterion 4 needs the build figures.

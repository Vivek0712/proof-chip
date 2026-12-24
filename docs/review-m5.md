# Independent review: M5 Gowin port (m5-gowin at 08a3fa1)

Date: 2026-12-23. The reviewer wrote none of the reviewed code. **No board is attached. Nothing here is a hardware result.** Every result below comes from tools, run by the reviewer in fresh clones of `origin/m5-gowin` at `08a3fa1`, on one 14-core Apple-silicon Mac shared with other jobs (load average 15 to 58), and in the container built from `proofs/repro/Dockerfile`.

**Verdict: no BLOCKING findings.** Every acceptance item that can be checked without a board was re-run and passed. Notes 1 and 2 are documentation that is now out of date, because this review ran what the docs say was not run. The other notes are citation details and small robustness points. None of them changes a result.

## What was run

Native runs: Homebrew yosys 0.72, nextpnr-himbaechel 0.11.1, apicula 0.36, icarus-verilog 13.0, verilator 5.054, sby 0.72, bitwuzla 0.11.1, openFPGALoader 1.2.0, riscv64-elf-gcc 16.2.0. Container runs: image built from the HEAD `Dockerfile` (oss-cad-suite 2026-12-22, xPack GCC 15.2.0). The build reused the cached download layer of the image `bdf8854fd3ed`; the pinned URLs and sha256s are unchanged. Each run used its own fresh clone: `git clone` for the native runs, and the image's entrypoint for the container runs.

| Command | Where | Observed |
|---|---|---|
| `sim/gowin/build.sh` | native, main checkout | exit 0, 31 s. LUT4 2749/4608, DFF 183, ALU 370, BSRAM 6/10, IOB 7/124. Fmax 36.54 MHz at 27 MHz (seed 1); the variants reach 38.90 MHz. `proofchip.fs` sha256 `2da6b9f0ab97c0f1...`, the same as gowin.md 11.5. `proofchip.pnr.json` `2586c39c...`, the same as 11.5. |
| `proofs/equiv-gowin/run.sh` (the whole entry point, on that build) | native | `equiv-gowin: PASS`, exit 0, 37 min. **P1**: structure check, 2-induction PASS, cover (7 targets) PASS, **13 of 13** broken netlists rejected with a counterexample from reset (steps 1 to 3). **P1s**: 2-induction PASS, cover PASS, 12 of 13 rejected, `mux_swap` proven equivalent by 2-induction (as gowin.md says). **P2**: 183 FF and 6 BSRAM matched, 943 pins compared by SAT, PASS. **4 of 4** broken routed netlists rejected. |
| `proofs/repro/reproduce.sh m5` | native, fresh clone | `REPRODUCE PASS`, 5971 s. m5-build PASS (36.54 MHz), **m5-gatesim PASS, 20 of 20** (3694 s), m5-equiv PASS, 3 of 3 items (2170 s), m5-repeat PASS (the same 3 hashes: `2da6b9f0...`, `5e38b8d8...`, `6c5a98ee...`) |
| `proofs/repro/reproduce.sh m2` | native, fresh clone | `REPRODUCE PASS`, 851 s. Gatesim 21 of 21; equiv: prove PASS, cover PASS, 11 of 11 rejected; repeat PASS. The 7 iCE40 hashes are those of reproduce.md 5.1. |
| `proofs/repro/reproduce.sh rvf` | native, fresh clone | `proofs: 44/44 PASS` |
| `docker run ... proofchip-repro m5` | container | `REPRODUCE PASS`, 8221 s. m5-build PASS (31.31 MHz with the container's tool versions), **m5-gatesim 20 of 20** (4298 s), **m5-equiv 3 of 3** (3803 s), m5-repeat PASS. Gowin hashes `052b61d0...` (proofchip), `c72d6c19...`, `2981ca35...` |
| `docker run ... proofchip-repro m2` | container | `REPRODUCE PASS`, 4058 s. The 7 iCE40 hashes are those of reproduce.md 5.2. |
| `docker run ... proofchip-repro rvf` | container | `proofs: 44/44 PASS` |
| `sim/gowin/board-run.sh`, and again with `--flash` | native, no board | exit 2. It prints openFPGALoader's `unable to open ftdi device: -3 (device not found)`, then `board-run: NO BOARD: no Tang Nano 4K was found on USB ... Nothing was loaded.` |
| `sim/gowin/test-board-run.sh` | native | 23 of 23 PASS |
| `git diff origin/main...HEAD -- rtl/proofchip_core.v contracts .github` and `git diff HEAD origin/main -- ...` | | both empty: core, contracts and CI are unchanged. `rtl/fpga/` is unchanged too. |

`reproduce.sh all` is exactly `m2`, then `m5`, then `rvf`: each section of `reproduce.sh` runs for its own name or for `all`. The three halves were run as three separate invocations, in parallel, in both environments, because one sequential `all` would not have fit in the time left. So every line of the `all` table was observed PASS from a fresh clone, natively and in the container. A single `all` invocation was not run (note 3).

### The reviewer's own checks (beyond the project's tests)

| Check | Result |
|---|---|
| `report.py` with a 40 MHz requirement | exit 1 (`constraint 27 is below 40 MHz`). `build.sh` calls it with `if !` and stops on failure, so the M2 review's finding 1 does not recur. |
| CST with an extra name that matches no port (`LED_XX`) | nextpnr exits 0 with `Info: Cell LED_XX not found`, which is the line `build.sh` greps for to fail the build |
| CST without `LED_RUN` | nextpnr exits 125, `Unconstrained IO:LED_RUN_OBUF_O` |
| RTL top with `LED_ACTIVE_LOW = 0` (flipped polarity), testbench at `UNIT_LOG2 = 12` | `GOWIN FAIL` (lamp test wrong) |
| RTL top whose `LED_PASS` ignores the code (green also on FAIL), `suite_break2` | `GOWIN FAIL` (`FAIL EXT: green and red both on`) |
| Unmodified RTL top, the same testbench | `GOWIN PASS` |
| P2's 12 "don't-care" pins | All are unused parity data inputs: `DI[35:32]` of the two register-file `SDPX9B` and `DI[8]` of the four `SPX9`. No address, enable or used data bit is skipped. |
| Equivalence check discipline | `miter.sv` differs from M2's only in the 36-bit BSRAM word (the 4 pad bits are not compared). Induction depth 2 (the script refuses less), negatives use BMC depth 8 from reset. A mutant that survives BMC is counted only if the unbounded proof shows it equivalent, and at least 10 rejections are still required. This is stricter than M2, not weaker. |
| Gatesim verdict rule | A run passes only on an exact `GOWIN PASS` line and no line starting with `FAIL`/`GOWIN FAIL`. Negatives must print `GOWIN FAIL` and the specific failure line. The `+corrupt` negative flips one bit of one expected character. |

## Pin table against the cited sources

The files were fetched at the commits named in gowin.md section 5 (A1 apicula `2b32dffbbb0c`, S1 TangNano-4K-example `317743fd94e2`, P1/P2 sipeed_wiki `e9eb4e2d8452`, O1 openFPGALoader `6fa658bc3976`).

| Fact | Finding |
|---|---|
| F1 device | Confirmed: P1 line 7 `GW1NSR-LV4CQN48PC6/I5`; P2 line 198 `C6/I5 or C7/I6`; A1 Makefile `gowin_pack -c -d GW1NS-4 --mspi_as_gpio` (line 497) and `--device GW1NSR-LV4CQN48PC7/I6` (line 504) |
| F2 clock pin 45 | Confirmed: S1 `key_blink.cst` lines 9 and 10, `key_blink.v` `clk_frequency = 27_000_000`; A1 cst lines 22 and 23 |
| F3 LED pin 10, LVCMOS33 DRIVE=8 | Confirmed: S1 lines 2 and 3 (also `BANK_VCCIO=3.3`); A1 `mode_led` on pin 10. Polarity: no source, as the doc says. |
| F4 keys 14 and 15, pull-up | Pins and `PULL_MODE=UP` confirmed in S1 lines 4 to 7 (note 4 on the LVCMOS18 citation) |
| F5 KEY1 = reset | Confirmed: S1 README line 21 (camera_hdmi section), `dk_video.cst` line 36 `IO_LOC "I_rst_n" 14;` |
| F6 USB-UART | P1 line 42 (BL702 for JTAG) and P2 line 71 quoted correctly; "not confirmed" is a fair reading |
| F7 pin 47 | A1 cst lines 42 and 43 `gpio[0]` on 47, LVCMOS33: confirmed (note 5 on its name) |
| F10 loader | O1 `board.hpp` line 258 `tangnano4k`, cable `ft2232`; `main.cpp` lines 424 to 426: SRAM is the default on JTAG; `-f/--write-flash` and `-m/--write-sram` exist |
| IDCODE `0x0100981b` = GW1NSR-4C | Confirmed, but at `part.hpp` line 482, not 449 (note 4) |
| External LEDs 39, 40, 41 (bench) | The text layer of the Sipeed pinout `Tang_nano_4K_0813.svg` confirms 39 `IOT26A PIXDATA8`, 40 `IOT26B PIXDATA9`, 41 `IOT20A DVP_PCLK`; apicula's cst uses LVCMOS33 on all three. The header positions (R15 to R17, R12, GND L3/L4) and the bank colours are only in the embedded bitmap, so the reviewer did not verify them (note 5). |

No pin was found to be wrong.

## Findings

1. **NOTE: `docs/reproduce.md` section 5 is out of date for M5.** It says (correctly, for when it was written) that `m5-gatesim` and `m5-equiv` were never observed PASS through `reproduce.sh`, and its Gowin hashes are for the design before `b815952`. This review observed them PASS, natively and in the container, at `08a3fa1`. Suggested update, from the runs above:
   - native M5 lines: 46 / 3694 / 2170 / 60 s, hashes `2da6b9f0ab97c0f120033ef89631be16cbe1c90291f700dbd1618fd4e23cac4b` (proofchip), `5e38b8d822091ed053bd9fae328cb76c1bab5754ef18c9d05b6b6cb0ae8d4a00`, `6c5a98eee97edf1b5ae5ca50828a7645dd14c4865ceaa47c80e38fd33c4b212b`;
   - container M5 lines: 72 / 4298 / 3803 / 48 s, Fmax 31.31 MHz, hashes `052b61d093bfff99b16fe9cbe4404b8f59d3bdf70d065006b7631a588b87b02f`, `c72d6c1964beb3997d4e1d1f3d7f583dbdacc6cdd0411848a8cc823bdc689fad`, `2981ca3579d2078c438fd00f8db3830143ce6c19cda9316475e1b078ce848382`;
   - the iCE40 hashes are unchanged in both environments.

   The page claims nothing false as it stands; it just says less than is now known.
2. **NOTE: `docs/gowin.md` 11.5 "Not verified" is now closed.** It says `run.sh` was not run as one complete run on the new build, and that P1's negatives and P1s were not rerun. The reviewer ran `run.sh` end to end on that build (`proofchip.json` `a9c4488c...`, `proofchip.pnr.json` `2586c39c...`): PASS, with the counts in the table above. Sections 11.1, 11.2 and 11.4 still quote figures for the earlier netlists (for example 37.39 MHz, 180 FF, 936 compared pins); 11.2 and 11.5 say so, which is honest. A one-line pointer to the current figures (36.54 MHz, 183 FF, 943 pins) would avoid misreading.
3. **NOTE: `reproduce.sh all` was not run as a single invocation** in either environment. Its three halves were each run from a fresh clone and each printed `REPRODUCE PASS`. `all` only runs them in sequence, so the reviewer considers the criterion met, but the literal command was not observed.
4. **NOTE: citation details in `docs/gowin.md`.**
   - 11.3 cites "openFPGALoader v1.2.0 `src/part.hpp` line 449". At O1 (`6fa658bc`) the IDCODE line is 482; line 449 is an ECP5 entry. The tag v1.2.0 is a different commit (`befbab4f`).
   - F4 cites S1 `key_blink.cst` lines 4 to 7 for `LVCMOS18`. S1 says `BANK_VCCIO=1.8` and has no `IO_TYPE`. `IO_TYPE=LVCMOS18` on pins 14 and 15 is in A1 (`tangnano4k.cst` lines 14 to 17).
   - A1 Makefile: the Tang Nano 4K `gowin_pack` line is 497, inside the cited range "495 to 504".
   - 11.4 says "iverilog 12". The installed version, and the one used by this review, is Icarus Verilog 13.0, as reproduce.md says.
5. **NOTE: pin 47's name, and the header positions.** A2 calls pin 47 `MSPI_DO`. The Sipeed pinout calls the same pin `IOT11B FLASH_DO` (MSPI column `MI`). The function and pin are the same. The header positions of pins 47 and 39 to 41 come only from the pinout bitmap and were not checked by the reviewer. bench.md already says to check them before wiring. It is worth repeating that the camera ribbon must be unplugged.
6. **NOTE: two P2 negatives are rejected by the structural match, not by SAT.** `ff_type` (`DFFRE` → `DFFE`) and `bsram_init` (one `INIT_RAM` bit) fail in `cut_netlist.py` with an exact MISMATCH line, which is correct and stated. `lut_init` and `alu_lut` give SAT counterexamples. `routed-equiv.sh` counts any `cut_netlist.py` failure as a rejection, including a crash. The current logs show the intended MISMATCH reasons. Requiring a `MISMATCH` line for a rejection would make this robust.
7. **NOTE: cosmetic count in `reproduce.sh`.** The m5-equiv detail prints "29 of 32 broken-netlist lines show a rejection". The 32 includes the two `broken netlists rejected: N of 13` summary lines and P1s's `EQUIVALENT` line, so the fraction looks like a shortfall when it is not (13 + 12 + 4 = 29 rejections). Also, a `NOT REJECTED ... (FAIL)` line would be counted as a rejection. The verdict itself comes from the exit status and is correct.
8. **NOTE: `board-run.sh` reports any failed detect as NO BOARD (exit 2).** A USB permission error, or an openFPGALoader crash, also gives exit 2. The message mentions the Linux udev case, so this is acceptable. A wrong IDCODE gives exit 1, and no load is tried; the stand-in test covers this.
9. **NOTE: `led_report` shows code 4 and `fault` the same way (4 pulses).** The firmware only writes codes 0 to 3, so there is no ambiguity today. Document this if codes 4 to 7 are ever used.
10. **NOTE: the proposed CI workflow has not been run.** It has a 240-minute timeout on a 4-CPU runner. On this 14-core Mac, the container's `m5` alone took 137 minutes and `m2` 68 minutes (under load), so `all` may exceed the timeout on a standard runner. reproduce.md already says the workflow has not been run.
11. **NOTE: container timing margin.** With the container's tool versions, the routed Fmax is 31.31 MHz against 27 MHz (16 % margin), against 36.54 MHz natively. Both meet the clock. The shipped bitstream is whichever environment builds it, and both are timing-clean by nextpnr's model.

## Honest limits (unchanged by this review)

Nothing was loaded on a board. The LED polarity, the header positions, the BL702 UART question (F6), the GW1NSR power-up state and real timing are unverified. `gowin_pack`, the bitstream format, the chip, Yosys's Gowin cell models and the project's BSRAM/routed-ALU models are trusted (gowin.md 11.2). docs/gowin.md and docs/reproduce.md state these limits correctly and claim no hardware result.

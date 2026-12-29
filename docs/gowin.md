# proofchip on the Sipeed Tang Nano 4K: M5 Gowin design

Status: design and work split (architect, 2026-12-23). Sections 1 to 10 are the plan. The builders add their results in section 11.
No board is attached. Nothing here is a hardware result.

Target: Sipeed Tang Nano 4K, Gowin GW1NSR-LV4CQN48PC6/I5 (GW1NS-4 family), 27 MHz oscillator. The flow is fully open source: Yosys `synth_gowin`, nextpnr-himbaechel (gowin uarch), apicula `gowin_pack`, and openFPGALoader. The Gowin vendor IDE is not used.
The core is `rtl/proofchip_core.v`, unchanged. The SoC is `rtl/fpga/proofchip_soc.v` from M2, also unchanged (see [fpga.md](fpga.md)).

## 1. Decisions

| Decision | Reason |
|---|---|
| Reuse `rtl/fpga/proofchip_soc.v`, `soc_ram.v` and `uart_tx.v` unchanged; only the board top is new | The feasibility run (section 3) shows that `synth_gowin` maps `soc_ram` to 4 `SPX9` block RAMs with byte enables, which is what M2 relies on. No Gowin variant of any `rtl/fpga/` module is needed. |
| `synth_gowin -nolutram` | It is required. Without it, Yosys puts the register file in 32 `RAM16SDP4` (shadow SRAM) cells. The GW1NS-4 chip database has no bels for them, so nextpnr stops with `no BELs remaining to implement cell type 'RAM16SDP4'`. With `-nolutram`, the register file goes into 2 `SDPX9B` block RAMs, one per read port. This is the same structure as the 4 `SB_RAM40_4K` in M2. |
| `keep_hierarchy` on `proofchip_core` only | As in M2: the core stays a separate module in the netlist that nextpnr places, so the proof can cover the placed netlist. |
| Run at 27 MHz from the oscillator, with no PLL | The feasibility run gives a routed Fmax of 36.55 MHz for the slowest speed grade (C6) with seed 1, and 38.62 and 40.12 MHz for seeds 2 and 3. That is at least 35 % margin. A PLL would add a cell that the proofs and simulations would have to model. |
| Device `--device GW1NSR-LV4CQN48PC6/I5 --vopt family=GW1NS-4` | This is the part number on the board, according to the Sipeed wiki (sources P1 and P2 in section 5). The installed nextpnr accepts it. Apicula's Makefile uses PC7/I6 instead. C7 is the faster grade: it gives 49.75 MHz on the same netlist. PC6/I5 is therefore the conservative choice. The `--vopt family` flag only selects the chip database. The result is the same with or without it. |
| UART divider 234 | 27 MHz / 234 = 115,385 baud, 0.16 % above 115,200. The error is the same as in M2. |
| Report results on the LED; the UART is secondary | Whether the on-board BL702 gives the FPGA a USB-UART is not confirmed (section 5, fact F6). The LED needs only the board and its USB cable. |
| UART TX on pin 47, packed with `gowin_pack --mspi_as_gpio` | Pin 47 is a bank 1 (3.3 V) pin, and apicula uses it as a GPIO on this board. Pins 44 and 46, which apicula calls `TXD` and `RXD`, are the Cortex-M3 UART and the camera I2C lines, not the BL702, so they are not used. |
| One firmware image that runs fib, sort and primes in turn and checks its own results | This is the requirement for the LED report. M2's single-program images stay as they are in `sim/fpga/`. |
| The LED pattern is made by hardware in the board top, from `done`, `fault` and the `LEDS` register | It is visible at a pin, so the same testbench works for the RTL, synthesised and routed designs. The firmware only writes a code. |
| KEY1 (pin 14) is reset; KEY2 (pin 15) is unused | The Sipeed camera demo uses KEY1 as reset (source S1). |
| Build outputs go under `sim/build/gowin/`, which git ignores | This is the task's rule. M2's scripts still write to `build/fpga/`. They are not changed. |

## 2. Block diagram

```
 proofchip_tangnano4k (board top, rtl/gowin/)
 +-----------------------------------------------------------------------------+
 | CLK 27 MHz (pin 45) ----------------------------------> clk (everything)    |
 | KEY1_N (pin 14) --> 2-FF sync --+                                           |
 | power-on counter (256) ---------+--> rst (registered, active high)          |
 |                                                                             |
 |  proofchip_soc (rtl/fpga/, unchanged, UART_DIVIDER = 234)                   |
 |  +-----------------------------------------------------------------------+  |
 |  | proofchip_core (keep_hierarchy; regfile = 2 x SDPX9B)                 |  |
 |  |   imem/dmem --> bus --+--> RAM 2048 x 32 (4 x SPX9, preloaded)        |  |
 |  |                       +--> UART TX ------------------------------------+--+--> UART_TX (pin 47)
 |  |                       +--> LEDS[4:0] (result code) --+                 |  |
 |  |   halted ------------------> done / fault ----------+                 |  |
 |  +------------------------------------------------------+----------------+  |
 |                                                         v                   |
 |                led_report: lamp test, running, PASS, FAIL blink code ------+--> LED (pin 10)
 +-----------------------------------------------------------------------------+
```

There is one clock domain. KEY1 is the only asynchronous input.

## 3. Feasibility run (architect, stub top, not the final design)

The run used a stub top: the M2 power-on reset, `proofchip_soc` with `UART_DIVIDER = 234`, a one-word EBREAK image filled with `a5a5a5a5`, and one LED. The pins came from apicula's `tangnano4k.cst`. The files are in `sim/build/gowin-feas/` and are not committed. Tools: Yosys 0.72, nextpnr-himbaechel (Homebrew, empty version string), apicula 0.36.

| Item | Result |
|---|---|
| `synth_gowin` with no options | nextpnr fails: 32 `RAM16SDP4` and no bels for them |
| `synth_gowin -nolutram`, nextpnr `--freq 27 --seed 1`, PC6/I5 | exit 0. LUT4 2923 of 4608 (63 %), DFF 147 of 3456 (4 %), ALU 322 of 3456 (9 %), BSRAM 6 of 10 (60 %), IOB 4 of 124 |
| Fmax, PC6/I5 | 36.55 MHz (seed 1), 38.62 MHz (seed 2), 40.12 MHz (seed 3). The constraint is 27 MHz. |
| Fmax, PC7/I6, seed 1 | 49.75 MHz |
| Critical path (seed 1) | Starts at the register-file BSRAM output `regs.1.0.DO2` and goes through the forwarding mux. This is the same kind of path as in M2. |
| `gowin_pack -d GW1NS-4` | exit 0, 1.77 MB `.fs` |
| Determinism | The same seed gives a byte-identical `.fs` twice (sha256 `16e40767...`) |
| `gowin_unpack -d GW1NS-4` on that `.fs` | exit 0, writes a Verilog netlist (2194 LUT4, 242 ALU, 6 BSRAM). Whether it can be simulated has not been checked (section 7, P4). |

The final design adds the blink logic and the firmware's checking code. These are small. LUT use is expected to stay near 65 %.

## 4. Memory map and firmware

The memory map is M2's (fpga.md section 4), unchanged. The `LEDS` register (`0x1000_0008`, bits [4:0]) carries the result code:

| `LEDS[2:0]` at DONE | Meaning |
|---|---|
| 0 | all three programs passed |
| 1 | fib failed (it was the first failure) |
| 2 | sort failed |
| 3 | primes failed |

The suite firmware is `sim/gowin/suite.c` plus a start-up file. It is built from the unchanged `sim/programs/*.c` and `sim/fpga/report_*.c`. The names are made unique with `-Dmain=fib_main`, `-Dreport=report_fib`, and so on. It works in this order:

1. Run the start-up code once: set `sp`, copy `.data` and clear `.bss` (as M2's `crt0.S`). Each program runs once per reset, so a single copy is enough.
2. For each of fib, sort and primes: call the program, print its M2 report text, and compare the return value and output array with the expected values.
3. Print one summary line, `suite PASS` or `suite FAIL <name>`. Each line ends with CR LF.
4. Write the code to `LEDS`, drain the UART, write 1 to `DONE`, and execute EBREAK.

The expected values are in `sim/gowin/expected.h`. They are copied by hand from fpga.md section 8.2, which was computed in Python, not on the core. The testbench must not read them from the firmware: it keeps its own copy of the text, as `tb_fpga.v` does.

A build option such as `-DSUITE_BREAK=2` changes one expected value, so that the suite reports FAIL for sort. This gives the negative test for the FAIL path at the pins.

## 5. Pins and board facts, with sources

These sources were read on 2026-12-23, at the commits given:

- **A1**: apicula `examples/tangnano4k.cst` and `examples/Makefile`, github.com/YosysHQ/apicula at `2b32dffbbb0c`.
- **A2**: apicula `doc/fig/tangnano4k-sch.png`, the GW1NSR schematic symbol with its net names, at the same commit.
- **S1**: sipeed/TangNano-4K-example at `317743fd94e2`: `key_blink/src/key_blink.cst`, `key_blink.v`, `README.md` and `camera_hdmi/src/dk_video.cst`.
- **P1**: sipeed/sipeed_wiki at `e9eb4e2d8452`, `docs/hardware/en/tang/Tang-Nano-4K/Nano-4K.md`.
- **P2**: the same repository, `docs/hardware/en/tang/common-doc/questions.md`.
- **O1**: trabucayre/openFPGALoader at `6fa658bc3976`: `src/board.hpp` and `src/main.cpp`.

The full Sipeed schematic PDF is only on dl.sipeed.com, which is outside the allowed network. It was not read.

| Fact | Value | Source |
|---|---|---|
| F1 Device | GW1NSR-LV4CQN48PC6/I5, family GW1NS-4. Sipeed also lists C7/I6. | P1 line 7 ("GW1NSR-LV4CQN48PC6/I5"); P2 line 198 ("C6/I5 or C7/I6"); A1 Makefile lines 495 to 504 (`gowin_pack -c -d GW1NS-4 --mspi_as_gpio`, `--device GW1NSR-LV4CQN48PC7/I6`) |
| F2 27 MHz clock | Pin 45, net `SYS_CLK`, bank 1, LVCMOS33 | S1 `key_blink.cst` lines 9 and 10 (`IO_LOC "clk" 45;`) and `key_blink.v` (`clk_frequency = 27_000_000`); A1 cst lines 22 to 24; A2 (`PIN45_IOT13A SYS_CLK`) |
| F3 User LED | One LED, pin 10 (the `MODE` pin, IOT7A), LVCMOS33, DRIVE=8. **The polarity is not confirmed by any source.** Resolved on the bench, 24 Dec 2026: **active high** ([m5b.md](m5b.md), section 4). | S1 `key_blink.cst` lines 2 and 3; P1 `examples/led.md` line 104; A2 (`PIN10_IOT7A/7B MODE`) |
| F4 Keys | KEY1 is pin 14 and KEY2 is pin 15, both in bank 3 (1.8 V): LVCMOS18 with `PULL_MODE=UP`. A pressed key reads low. This is inferred from the pull-up and the inverted read in S1; no source says it in words. | A2 (`PIN14_IOB4B KEY1`, `PIN15_IOB5A KEY2`); S1 `key_blink.cst` lines 4 to 7 (pins, `PULL_MODE=UP`, `BANK_VCCIO=1.8`) and `key_blink.v` line 26 (`~key[0]`); `IO_TYPE=LVCMOS18` from A1 `tangnano4k.cst` lines 14 to 17 |
| F5 Reset key | KEY1 | S1 README line 21 ("KEY_1 is reset"), `dk_video.cst` (`IO_LOC "I_rst_n" 14;`) |
| F6 USB-UART to the FPGA | **Not confirmed. The sources conflict.** The BL702 is the JTAG programmer (P1 line 42). Sipeed's general FAQ says "the debugger can be used for Jtag and UART" (P2 line 71), but no 4K-specific source shows UART wiring. Third-party notes disagree: one says there is no UART, another says solder bridges R11 and R12 connect the BL702 to FPGA pins 34 and 35. Resolved on the bench, 24 Dec 2026: on this board the BL702's second channel received **0 bytes** from builds with `UART_TX` on pin 35 and on pin 34, so it is not wired to the FPGA ([m5b.md](m5b.md), section 4). | P1, P2; third-party sources are not used for the design |
| F7 UART TX pin | Pin 47 (`MSPI_DO`, bank 1, 3.3 V). It can be used as a GPIO with `gowin_pack --mspi_as_gpio`. Which header position it is on must be checked against the Sipeed pinout before wiring; the label is not confirmed. | A1 cst lines 41 to 45 (`IO_LOC "gpio[0]" 47;` with LVCMOS33); A2 (`PIN47_IOT11B MSPI_DO`) |
| F8 Pins 44 and 46 | Camera I2C (`CAMERA_SCL`, `CAMERA_SDA`); apicula uses them as the Cortex-M3 UART. Not used here. | A2; A1 cst lines 31 to 35 |
| F9 Resources | 4608 LUT4, 3456 registers, 180 Kbit block SRAM. The nextpnr feasibility run reports 10 BSRAM. | P1 lines 21 to 24; section 3 |
| F10 Loader | openFPGALoader board `tangnano4k`. With no `-f` it writes SRAM; `-f` writes flash. | O1 `board.hpp` line 258, `main.cpp` lines 424 to 426 |

Pin table for `rtl/gowin/tangnano4k.cst`:

| Port | Pin | IO_PORT | Use |
|---|---|---|---|
| `CLK` | 45 | `IO_TYPE=LVCMOS33` | 27 MHz |
| `KEY1_N` | 14 | `IO_TYPE=LVCMOS18 PULL_MODE=UP` | reset, low when pressed |
| `LED` | 10 | `IO_TYPE=LVCMOS33 DRIVE=8` | result (section 6) |
| `UART_TX` | 47 | `IO_TYPE=LVCMOS33` | 115,385 baud, 8N1, to an external 3.3 V USB-serial adapter |
| `LED_PASS` | 39 | `IO_TYPE=LVCMOS33 DRIVE=8` | external green LED, active high, header R17 (docs/bench.md) |
| `LED_FAIL` | 40 | `IO_TYPE=LVCMOS33 DRIVE=8` | external red LED, active high, header R16 |
| `LED_RUN` | 41 | `IO_TYPE=LVCMOS33 DRIVE=8` | external yellow LED, active high, header R15 |

The three external LEDs (added by `bench`, commit `b815952`) are bank 1 (3.3 V) header pins that the Sipeed pinout image marks as camera DVP pins (39 PIXDATA8, 40 PIXDATA9, 41 DVP_PCLK), so the camera ribbon must be unplugged. Pin 47 (`UART_TX`) is header position R12, and GND is L3/L4. Sources, header positions, LED currents and the reasons for this choice: docs/bench.md section 2 (source B1, `Tang_nano_4K_0813.jpg` in sipeed_wiki at `e9eb4e2d8452`).

The CST must name every port, so that a misspelt name is an error. If nextpnr only warns about an unconstrained IO, `build.sh` should fail on that warning.

## 6. Result reporting on the LED

The polarity of the LED was unknown when this was designed (F3; it is active high, see [m5b.md](m5b.md)). The top therefore has a parameter `LED_ACTIVE_LOW`, default 1 (the board needs 0, which `sim/gowin/bench-run.sh` uses), and the pattern is designed so that it can be read with either polarity. "Lit" below means the logical LED state; with the wrong polarity, lit and dark swap.

Timing unit: `T = 2^22` cycles = 155 ms at 27 MHz. The counter width is a parameter (`UNIT_LOG2`, default 22), so the RTL testbench can use a smaller value.

| Phase | When | LED |
|---|---|---|
| Lamp test | after every reset | lit 4T, then dark 4T (0.62 s each). This shows the polarity on the board. |
| Running | after the lamp test, until `done` or `fault` | toggles every T/2 (fast flicker) |
| PASS | `done`, and `LEDS[2:0] = 0` | steady lit |
| FAIL n | `done` and `LEDS[2:0] = n` (1 to 3); n = 4 for `fault` (trap or bus error) | n pulses (lit T, dark T), then dark 6T, repeated |

Each program finishes long before the lamp test ends, so on the board the running phase is normally not seen. A long flicker means the core is stuck.

`board-run.sh` prints this table. With the correct polarity, PASS looks like lit, dark, then steady lit. With the wrong polarity, it looks like dark, lit, then steady dark. Both differ from FAIL, which repeats.

## 7. Proof plan

Nets in the flow: RTL, then the `synth_gowin` netlist (`sim/build/gowin/proofchip.json`, the file nextpnr places), then the routed netlist (`proofchip.pnr.json`, from nextpnr `--write`), then the bitstream `.fs` (from `gowin_pack`).

| Item | Netlist | Method | Claim |
|---|---|---|---|
| P1 | `proofchip_core` in the placed synthesis JSON, and a standalone `synth_gowin -nolutram` of the core | M2's miter (`proofs/equiv/miter.sv`), adapted: all outputs, `state`, `pc_q`, `insn_q`, and x1 to x31 against both `SDPX9B` copies. 2-induction or stronger with Bitwuzla. Cell models from `+/gowin/cells_sim.v`. | Unbounded equivalence under assumptions like M2's A1 to A3. A3 must be re-checked in the routed JSON: the two register-file BSRAMs must be initialised to all zeros. |
| P1c | same | cover run | The miter reaches a fetch, a load, a word store, a byte store, a trap, a backward jump, and a register read after a write. |
| P1n | at least 10 broken copies of the P1 netlist | a mix of: inverted LUT INIT bits; a changed `ALU_MODE`; a DFF type swapped (for example `DFFRE` to `DFFE`); an `SDPX9B` that loses writes; a wrong read address bit; a dead forwarding flip-flop; a swapped `MUX2_LUT5` input | Each is rejected with a counterexample from reset. As M2 review finding 6 noted, a 2-step base case reports such a failure as `UNKNOWN` with exit 1. The script must print it as a rejection, with the reason. |
| P2 | routed netlist (`proofchip.pnr.json`, read by `read_json`) against the synthesised netlist, for the whole board top | Preferred: a Yosys `equiv_make`, `equiv_simple -seq`, `equiv_induct` and `equiv_status -assert` flow, with the BSRAM cells matched as opaque cells, whose inputs and INIT parameters must be equal on both sides. If that does not close, fall back to an SBY miter of the core cells only, or report it as simulated only. | It shows that place and route changed no logic, modulo the BSRAM cell. The prover says in section 11 exactly which form closed. |
| P3 | `contracts/run-proofs.sh 8 bitwuzla` | the gate | 44/44 on the unchanged RTL |
| P4 (optional) | `gowin_unpack` of the `.fs` | simulation only, if the unpacked Verilog can be simulated with apicula's cell names; otherwise record why it cannot | It would be the closest check to the bitstream. Without it, `gowin_pack` and the bitstream are trusted. |

These are trusted, not proved: Yosys and its Gowin cell models, nextpnr's timing model, `gowin_pack`, the bitstream format, and the chip. The SoC around the core is simulated (section 8), not proved, except where P2 covers it.

`proofs/equiv-gowin/run.sh` runs P1, P1c, P1n and P2. It prints one line per item and exits 0 only if all pass. P3 is run separately and its result is recorded. Reuse `proofs/equiv/` code by copying it or adding parameters; do not change M2's script in a way that alters its results.

## 8. Simulation plan (`sim/gowin/run-gatesim.sh`)

There is one testbench, which drives only the pins of `proofchip_tangnano4k`. It runs at three levels: the RTL, the synthesised netlist (`write_verilog` plus `+/gowin/cells_sim.v`), and the routed netlist (`read_json proofchip.pnr.json`, then `write_verilog`, plus the same cell models). A fourth level, P4, is optional.

A run passes only if all of the following hold:

1. The UART text on `UART_TX`, decoded at the nominal 115,200 baud, equals M2's fib, sort and primes text (fpga.md 8.2) followed by `suite PASS`, with no framing errors and no extra bytes.
2. The LED goes through the lamp test, then stays steady lit for at least 16T, with no edge.
3. After a KEY1 press, the same text appears again, so the `.data` copy is covered.

Negative tests, which must make the script fail or be recognised as FAIL:

- one wrong expected character in the testbench;
- the `-DSUITE_BREAK=2` image: the LED must show exactly 2 pulses, then the pause, at the pins;
- a trap image: the LED shows 4 pulses.

Gate-level runs over many periods of `2^22` cycles may be slow. The builder may use a smaller `UNIT_LOG2` for the negative images, if the shipped bitstream's own netlist is used for the PASS run and the difference is stated in section 11.

## 9. Reproducibility design (`proofs/repro/`)

- `reproduce.sh m2|m5|all` checks for each tool and its version, then runs, in order:
  - M2: `sim/fpga/build.sh`, `sim/fpga/run-gatesim.sh --no-build`, and `proofs/equiv/run-equiv.sh --netlist build/fpga/fib.json --negative`;
  - M5: `sim/gowin/build.sh`, `sim/gowin/run-gatesim.sh`, and `proofs/equiv-gowin/run.sh`;
  - both: `contracts/run-proofs.sh 8 bitwuzla`.
- It prints a PASS/FAIL table with one line per item, then the sha256 of each bitstream (`build/fpga/*.bin`, `sim/build/gowin/*.fs`). It exits non-zero if any line fails.
- Every step uses a fixed seed. The feasibility run shows that the Gowin flow gives the same `.fs` twice on the Mac. Bitstreams built in the container may differ from the Mac's, because the tool versions differ. The table therefore records the hashes; it does not compare them across platforms. Running the build twice in the same environment must give the same hashes, and `reproduce.sh` checks this.
- The `Dockerfile` uses a dated oss-cad-suite release from github.com/YosysHQ/oss-cad-suite-build, pinned by URL and sha256. It also needs a RISC-V GCC (`riscv64-unknown-elf-gcc`), iverilog and python3, all pinned. The base image is pinned by digest. riscv-formal is pinned by the gate itself (`c992aa6`).
- Risk: the agent policy allows network access to GitHub and PyPI only. Pulling a Docker base image and installing apt packages need other hosts. If the container build is refused, `repro` posts the refusal on the board and does not work around it. The native run on the Mac is still required.
- `proofs/repro/github-workflow.yml` is a proposed CI file: build the container, then run `reproduce.sh all`. It is not put in `.github/`.
- `docs/reproduce.md` explains the steps for an outside person, what each table line means, and the expected output.

## 10. Work split

| Builder | Requirements | Files they own | Hand-offs |
|---|---|---|---|
| `port` | 1, 2, 5 | `rtl/gowin/` (`proofchip_tangnano4k.v`, `led_report.v` if separate, `tangnano4k.cst`), `sim/gowin/build.sh`, the suite firmware (`suite.c`, `expected.h`, start-up file), `sim/gowin/board-run.sh`; docs/gowin.md 11.1 and 11.3 | Post the exact `synth_gowin` command and the paths of the synthesis JSON and routed JSON as soon as `build.sh` works. The prover points P1 and P2 at them. |
| `prover` | 3, 4 | `proofs/equiv-gowin/` (`run.sh`, the miter, the breaker), `sim/gowin/run-gatesim.sh` and its testbench; docs/gowin.md 11.2 and 11.4; the M5 line in docs/proofs.md | Start P1 now with a standalone `synth_gowin -nolutram -top proofchip_core` netlist; it does not need the board top. Start the gatesim testbench on the RTL once `port` has a top. |
| `repro` | 6 | `proofs/repro/` (`Dockerfile`, `reproduce.sh`, `github-workflow.yml`), `docs/reproduce.md` | Start with the M2 half and the container. Add the M5 entry points as they land; until then, call them and report FAIL if they are missing. |

Rules for everyone: `rtl/proofchip_core.v`, `rtl/fpga/`, `contracts/` and `.github/` stay unchanged. Build outputs go under `sim/build/`. Post before changing an interface in this document: pin names, the `LEDS` code, the LED pattern, or file paths. No checks are weakened, no proof is made shallower, and no negative test is skipped. Nothing is claimed about hardware.

Order: `port` gets the board top and `build.sh` working first; the feasibility run shows this is easy. `prover` works on P1 in parallel. `repro` works on the M2 half and the container in parallel.

## 11. Results

To be filled in by the builders.

### 11.1 Build (`port`)

This section describes the first build, before the external LEDs were added. Review note 9: `led_report` shows code 4 and `fault` the same way (4 pulses); the suite firmware writes only codes 0 to 3, so they cannot be confused today, but codes 4 to 7 must not be used without changing how `fault` is shown. The current figures (36.54 MHz, 183 FF, 7 IOB, `proofchip.fs` `2da6b9f0...`) are in section 11.5 and docs/review-m5.md.

Run on the Mac on 2026-12-23 with Yosys 0.72, nextpnr-himbaechel 0.11.1 and apicula 0.36 (Homebrew), riscv64-elf-gcc 16.2.0. No board: every figure below comes from the tools, not from hardware.

Files: `rtl/gowin/proofchip_tangnano4k.v` (board top: power-on reset, KEY1 synchroniser, `proofchip_soc` with `UART_DIVIDER = 234`), `rtl/gowin/led_report.v` (section 6), `rtl/gowin/tangnano4k.cst` (section 5 pin table, sources in its comments), and in `sim/gowin/`: `build.sh`, `report.py`, `suite.c`, `crt0.S`, `expected.h`. No `rtl/fpga/` module needed a Gowin variant; `soc_ram`, `uart_tx` and `proofchip_soc` are read unchanged.

Firmware. `suite.c` calls the unchanged `sim/programs/{fib,sort,primes}.c` and `sim/fpga/report_*.c`. Their symbols are renamed at compile time (`-Dmain=fib_main`, `-Dreport=report_fib`, and `-Dout=sort_out` / `-Dout=primes_out`, because `sort.c` and `primes.c` both define `out[]`). It checks each return value and output array against `expected.h` (fib also checks all 20 stored values, not only the checksum), prints `suite PASS` or `suite FAIL <name>`, and returns the code that `crt0.S` writes to `LEDS` before `DONE`. The image is 1800 bytes and is built with the M2 `link.ld` and `mkimage.py`. Two extra images are built for the negative tests: `suite_break2` (`-DSUITE_BREAK=2`, so it prints `suite FAIL sort` and sets code 2) and `suite_trap` (`-DSUITE_TRAP`: it prints `suite PASS` and then executes an illegal instruction, which gives `fault`).

Synthesis, as run by `build.sh`:

```
read_verilog rtl/proofchip_core.v rtl/fpga/uart_tx.v rtl/gowin/led_report.v
read_verilog -defer rtl/fpga/soc_ram.v rtl/fpga/proofchip_soc.v
read_verilog -defer rtl/gowin/proofchip_tangnano4k.v
hierarchy -check -top proofchip_tangnano4k -chparam IMAGE "sim/build/gowin/suite.hex" -chparam UNIT_LOG2 22
setattr -mod -set keep_hierarchy 1 proofchip_core
synth_gowin -nolutram -top proofchip_tangnano4k -json sim/build/gowin/proofchip.json
check -assert
```

Then `nextpnr-himbaechel --device GW1NSR-LV4CQN48PC6/I5 --vopt family=GW1NS-4 --vopt cst=rtl/gowin/tangnano4k.cst --freq 27 --seed 1 --write proofchip.pnr.json --report proofchip.report.json` (no `--timing-allow-fail`) and `gowin_pack -d GW1NS-4 --mspi_as_gpio`.

Outputs in `sim/build/gowin/`: `proofchip.fs` (the bitstream to load), `proofchip.json` (synthesis netlist that nextpnr places), `proofchip.synth.v`, `proofchip.pnr.json` (routed netlist), `proofchip.report.json`, `proofchip.pnr.log`, `proofchip.stat.json`, `report.txt`; the same set for `suite_break2` and `suite_trap` (built with `UNIT_LOG2 = 12`, for simulation only). `build.sh --no-variants` builds only `proofchip`. The whole build takes about 1.5 minutes.

| Item | Result |
|---|---|
| `build.sh` | exit 0 |
| Utilisation (nextpnr, placed) | LUT4 2737/4608 (59 %), DFF 180/3456 (5 %), ALU 370/3456 (11 %), MUX2_LUT5 963/2304 (42 %), BSRAM 6/10 (60 %: 4 `SPX9` RAM, 2 `SDPX9B` register file), IOB 4/124 |
| Routed Fmax, PC6/I5 (slowest grade), constraint 27 MHz | 37.39 MHz seed 1 (the shipped build), 39.23 MHz seed 2, 38.73 MHz seed 3. Margin at seed 1: 38 %. |
| Critical path (seed 1) | from the register-file BSRAM output `soc.core.regs.1.0.DO2` through the forwarding mux LUTs; 6.57 ns logic, 20.18 ns routing |
| Clock | 27 MHz straight from the oscillator, no PLL (the routed Fmax allows it) |
| `proofchip.fs` sha256 | `0b1428e95b5ab759b5cb1c39197a6b65334f1655a5826c8e169b0e517c5b15bf` (1.77 MB) |
| Determinism | A separate nextpnr run with seed 1 on the same `proofchip.json`, packed again, gave the same sha256. A full `build.sh` in a fresh clone of `m5-gowin` at `c1aadc0` (in `sim/build/fresh/`) gave the same sha256 for all three `.fs` files. Same Mac and tools only; other tool versions may give other bytes. |
| CST check | Every port is constrained: nextpnr itself stops with `Unconstrained IO` if one is not (checked with a misspelt CST name). A CST name that matches no port is only an Info line in nextpnr, so `build.sh` fails on `Cell <name> not found` for any name in the CST. |
| Initial values | `por_count`, `key_n_sync` map to `DFF`/`DFFE` (INIT 0) and `rst` to `DFFS` (INIT 1), so reset is held from configuration. That the chip powers these flip-flops up to their INIT values is trusted, not checked. |

RTL smoke test (port, throwaway testbench under `sim/build/smoke/`, not committed; the gate-level testbench is `prover`'s, section 11.4): iverilog of the board top with `UNIT_LOG2 = 16`. `suite.hex` printed the exact section 8.2 text plus `suite PASS`, and the LED pin went lit 4T, dark 4T, then stayed lit (pin low, `LED_ACTIVE_LOW = 1`). `suite_break2.hex` printed `suite FAIL sort` and the LED repeated 2 pulses of 1T, then 7T dark (the last pulse's dark T plus the 6T pause). `suite_trap.hex` gave 4 pulses. The suite finishes about 0.4 M cycles (16 ms) after reset, well inside the 8T lamp test (1.24 s at 27 MHz).

### 11.2 Equivalence and gate (`prover`)

**Which design these results are for.** Sections 11.2 and 11.4 were run on the `build.sh` outputs built at 16:21 from `rtl/gowin` as committed in `b37d46d`. Later, `b815952` (bench) added three external LEDs (`LED_PASS`, `LED_FAIL`, `LED_RUN`) to the board top and CST. That change does not touch the core, so P1 still holds for it, but P2 and the gate-level simulations must be re-run on the new build. bench took that on (board post of 18:0x). Until a re-run is recorded here, P2 and 11.4 apply to the netlists with the hashes given below, not to HEAD's board top. Re-runs on the LED-pin build (`proofchip.json` `a9c4488c…`, `proofchip.pnr.json` `2586c39c…`) are recorded in 11.5 and in docs/review-m5.md: `run.sh` end to end PASS (P1 13 of 13 rejected; P1s 12 rejected + 1 proven equivalent; P2 with 183 flip-flops, 6 BSRAMs and 943 pins compared, 4 of 4 rejected) and gatesim 20 of 20. The figures below (180 FF, 936 pins) are for the first build.

Run on the Mac on 2026-12-23: Yosys 0.72, SBY 0.72, Bitwuzla (the SMT solver for P1), minisat inside `yosys sat` for P2. The netlists are the `build.sh` outputs of section 11.1 (`proofchip.json` sha256 `86b505bc…`, `proofchip.pnr.json` sha256 `fadecc55…`). Entry point: `proofs/equiv-gowin/run.sh`, after `sim/gowin/build.sh`. It prints one line per check and exits 0 only if every item passes.

Files in `proofs/equiv-gowin/`: `run.sh`; `equiv-core.sh` (P1, adapted from M2's `proofs/equiv/run-equiv.sh`; M2's files are unchanged); `miter.sv` (M2's miter, with the 36-bit BSRAM word as the only change); `break_netlist.py` (P1 mutations); `routed-equiv.sh` and `cut_netlist.py` (P2); `bsram_models.v` and `routed_models.v` (cell models, see "Trusted models" below); `cells.py` (assembles the cell library).

**Results**

| Item | Netlist | Result |
|---|---|---|
| P1 | `proofchip_core` in `sim/build/gowin/proofchip.json`, the netlist that nextpnr places | 2-induction (unbounded): **PASS**. Cover, 7 targets: **PASS**. |
| P1n | 13 broken copies of that netlist | **13 of 13 rejected**, each with a counterexample from reset (BMC depth 8, steps 1 to 3) |
| P1s | standalone `synth_gowin -nolutram -noiopads -top proofchip_core` | 2-induction **PASS**, cover **PASS**. Broken copies: **12 rejected**. The 13th, `mux_swap`, is **proven equivalent** to the RTL by k-induction: the two inputs of that `MUX2_LUT5`, deep in a `MUX2_LUT8` tree, never differ when it matters. It is not a broken netlist (see below). |
| P2 | `proofchip.pnr.json` (routed, written back by nextpnr) against `proofchip.json` (synthesis), **whole board design** | **PASS**: 180 flip-flops and 6 block RAMs matched one to one, by name, cell type and every parameter (including all 64 `INIT_RAM` rows of each BSRAM and every flip-flop `INIT`); 936 state-element input pins compared by SAT (12 pins that are `x` in synthesis are not compared) |
| P2n | 4 broken copies of the routed netlist | **4 of 4 rejected** |
| P3 | `contracts/run-proofs.sh 8 bitwuzla` on the unchanged `rtl/proofchip_core.v` | **44/44 PASS** (`build/proof-status.txt`) |

On an idle Mac, P1's proof and cover take about 5 minutes. The final `run.sh` took 64 minutes on a machine loaded by other runs (load average about 90 on 14 cores). `rtl/proofchip_core.v`, `contracts/` and `.github/` are unchanged (`git diff` against `main` is empty for them).

**P1: method and assumptions.** These are M2's (fpga.md 12.3). Both sides are flattened, memories become flip-flops, and power-up values are dropped, so they are free. The miter compares every output in every cycle after the first edge, plus `state`, `pc_q`, `insn_q`, and x1 to x31 against **both** `SDPX9B` copies of the register file (word i, bits 31:0). The assumptions are about the first cycle only: A1, `rst` is high at the first edge; A2, `insn_q` powers up equal; A3, the registers power up equal in the RTL and in both BSRAM copies. A3 holds in the routed design: P2 checks that both register-file BSRAMs have equal `INIT_RAM` parameters, and they are all zero in `proofchip.json`. Before the proof, a structural check requires exactly 2 `SDPX9B` cells, no other RAM cell, and every clock pin on `clk`, because the proof has one clock.

**P1 negatives** (`break_netlist.py`; cells are picked by position, evenly spread): 6 LUTs with an inverted output (`lut0` to `lut5`); one `ALU` changed from ADDSUB to SUB; one `DFFRE` turned into a `DFFE`, so it loses its reset; one `DFFE` with its clock enable tied high; register-file BSRAM 2 losing writes to byte lane 0; BSRAM 1 with its lowest read-address bit replaced by `rst`; one forwarding flip-flop capturing 0; one `MUX2_LUT5` with its inputs swapped. Each result is printed as a rejection only if SBY reports FAIL with a failing assertion in a BMC step from reset. ERROR, or a mutation that could not be applied, counts as a failure of the run. In the first version, `alu_mode` changed ADDSUB to ADD. That was an **equivalent mutant**: Yosys ties `I3` high on that cell, where ADDSUB already adds. The proof correctly did not reject it, and the mutation was replaced by ADDSUB to SUB. Cells are picked by position, so equivalent mutants can occur. `equiv-core.sh` therefore gives a mutant that survives the depth-8 BMC the same unbounded proof as P1. If that proof succeeds, the mutant is reported as `EQUIVALENT` and not counted as a rejection; if it does not, the run fails. The run also fails if fewer than 10 mutants are rejected. This happened once: `mux_swap` on the standalone netlist (`sim/build/equiv-gowin/standalone/mux_prove`: "successful proof by k-induction"). The same mutation on the placed netlist hits a different cell and is rejected. The final `run.sh` printed P1s as FAIL (12 of 13) under the old rule. The standalone line was then rerun with the new rule (`sim/build/equiv-gowin/p1-standalone2.log`); see the end of this section.

**P2: method.** `cut_netlist.py` cuts every flip-flop and every block RAM on both sides: outputs become shared free inputs, and input pins become compared outputs. It requires both sides to have exactly the same such cells (by instance name), with the same type (nextpnr renames `SDPX9B` to `SDP` and `SPX9` to `SP`) and identical parameters. A SAT miter (`miter -equiv`, then `sat -prove-asserts`, 33,167 cells) then proves that the remaining LUT, MUX, ALU and IO logic computes every compared pin identically from the same state and pin inputs. Together these give equivalence of the two sequential circuits from the same initial state, for every input sequence: an unbounded result, with flip-flops and BSRAMs as matched opaque state elements. The 4 negatives are: one LUT inverted, one `DFFRE` turned into a `DFFE`, one `INIT_RAM` bit of the program RAM flipped, and one routed ALU's 16-bit table inverted. The `DFFRE` and `INIT_RAM` negatives are rejected by the structural match in `cut_netlist.py`, the other two by a SAT counterexample. Since review note 6, a structural rejection counts only if `cut_netlist.py` prints a `MISMATCH` line; a crash is reported as ERROR, which fails the run. Rerun on the LED-pin build at 23:28 with this rule: P2 PASS, 4 of 4 rejected (two by MISMATCH, two by SAT). Two first-version negatives flipped a single bit (`INIT` bit 0 of a LUT, and bit 4 of an ALU table). SAT showed that neither bit ever reaches a compared output (an unused input combination, and the `I3 = 0` half of an adding ALU), so they were equivalent mutants and were replaced by inversions.

What P2 changes or assumes on the routed side, all printed by the script:

- nextpnr adds 32 chain-head ALUs with an unconnected `CIN`. These are given `CIN = 0`. This is an assumption about the carry into the first position of a chain on the chip, as nextpnr makes it.
- `GSR` must have `GSRI` tied to VCC, and `SDP` pins `WREA`, `WREB` and `OCEB` must be tied to VCC; this is checked, and the pins are then dropped.
- The parameters `NET_I` and `NET_O` on IO buffers are routing notes and are dropped.
- Constant-driver cells are replaced by the constants.

**Final `run.sh` output** (`sim/build/equiv-gowin/run-final.txt`, finished 18:20): P1 => PASS (13 of 13 rejected), P2 => PASS (4 of 4 rejected), P1s => FAIL under the old rule (12 of 13, `mux_swap` not rejected within depth 8). Rerun of P1s with the current `equiv-core.sh` (`p1-standalone2.log`, 18:36): 2-induction PASS, cover PASS, 12 of 13 rejected, `mux_swap` EQUIVALENT (proven by 2-induction), `equiv: PASS`, exit 0. With the current scripts, `run.sh` therefore passes on these netlists. A complete `run.sh` with the current scripts was not run again before the deadline.

**Which layer is proven and which is only simulated**

| Layer | Status |
|---|---|
| RTL core = synthesised core (`proofchip.json`) | **proven**, unbounded (P1), under A1 to A3 and the trusted models |
| Synthesised board design = routed board design (`proofchip.pnr.json`) | **proven**, unbounded (P2), with the routed-cell models and the chain-head `CIN = 0` assumption |
| SoC and board logic around the core at RTL (`proofchip_soc`, `soc_ram`, `uart_tx`, `led_report`, the top) against their netlist | **simulated only** (11.4). P2 covers this logic only from synthesis to routing, not from RTL to synthesis. |
| Routed netlist to bitstream (`gowin_pack`), the bitstream format, the chip | **trusted**; not proven and not simulated. P4 (`gowin_unpack` of the `.fs`, then simulation) was not done in the time available. |
| Timing | nextpnr's timing model only (11.1) |

**Trusted models.** Yosys 0.72 has no simulation model for any Gowin block RAM: `SDPX9B` and `SPX9` are blackboxes in `gowin/cells_xtra_gw1n.v` and `gowin/cells_sim.v`. `bsram_models.v` is written from the contract that Yosys itself assumes when it maps memories to these cells (`gowin/brams.txt`, `gowin/brams_map.v`). Where that contract says nothing, the model is conservative: a read and a write of the same word in the same cycle returns an unconstrained value (a free input in the proof, x in simulation), and a block select or address-mode bit outside the contract corrupts the data. Unsupported parameter values stop elaboration. `routed_models.v` models nextpnr's routed forms. For `ALU`, nextpnr adds an `I2` pin, folds constants into `RAW_ALU_LUT`, and inserts `C2L`/`ONE2C` chain ends. The model reads S = LUT[I3 I2 I1 I0], C = LUT[0 0 I1 I0], SUM = S xor CIN, COUT = S ? CIN : C. With `I2 = 1` this reproduces Yosys's `ALU` model for every mode in apicula's table (`apycula/chipdb.py`); P2 in effect checks it against Yosys's model on all 370 ALUs of the design. `SDP` and `SP` are thin wrappers over the two BSRAM models. Everything else (Yosys's `cells_sim.v` for LUT, MUX, DFF, ALU and IO cells) is trusted as in M2.

### 11.3 Board run script (`port`)

`sim/gowin/board-run.sh [--fs FILE] [--flash] [--uart DEVICE] [--seconds N] [--check-capture FILE]`:

1. Detect: `openFPGALoader -b tangnano4k --detect`. It must print the GW1NSR-4C IDCODE `0x0100981b` (openFPGALoader `src/part.hpp`: line 482 at O1 `6fa658bc`, line 449 at tag v1.2.0 `befbab4f`). A different IDCODE stops the script before any load.
2. Load: SRAM by default (`--write-sram`), lost at power-off. The SPI flash is written only with `--flash`.
3. Report: with `--uart DEVICE` the serial port is opened (115200 8N1, raw) before the load and read for `--seconds` (default 5) after it. The capture is saved in `sim/build/gowin/board-uart.txt` and must equal the script's own copy of the expected text (section 8.2 plus `suite PASS`, CR LF line ends) byte for byte. The only tolerance: leading `0x00`/`0xff` bytes, which pin 47 (an MSPI pin during configuration) may produce before the design drives it; they are counted and printed. Without `--uart`, the script prints the LED table of section 6 in words. `--check-capture FILE` compares a saved capture without a board.

Exit status: 0 loaded and UART matched (or no `--uart`: read the LED), 1 usage, missing tool or bitstream, wrong IDCODE, failed load, or a detection failure other than "device not found" (for example a USB permission error; review note 8), 2 no board (openFPGALoader reports `device not found`), 3 UART text differs.

Tested today (2026-12-23), with no board attached:

- `sim/gowin/board-run.sh` with the real openFPGALoader 1.2.0: exit 2, printing openFPGALoader's `unable to open ftdi device: -3 (device not found)` and `board-run: NO BOARD: no Tang Nano 4K was found on USB ... Nothing was loaded.`
- `sim/gowin/test-board-run.sh`: 24 of 24 cases PASS (re-run after review note 8; it was 23 of 23 before the USB-permission case was added). It runs the real no-board case (also with `--flash`), then a stand-in `openFPGALoader` (a shell script first on `PATH`) that has no device, a USB permission error (exit 1, not "no board"), a wrong IDCODE, a GW1NSR-4C that loads, or a failing load. It checks that no load is tried without the right device, that SRAM is the default and flash is written only with `--flash`. It runs the UART path end to end with a pseudo-terminal in place of the adapter (the right text passes, `suite FAIL sort` gives exit 3), and checks the comparison against a wrong digit, a missing CR LF, an extra byte, a leading printable byte, LF-only line ends and an empty capture (all exit 3), and the leading-glitch tolerance (exit 0).
- The UART text from the RTL smoke simulation of `suite.hex` (captured by the testbench) passes `--check-capture`; that of `suite_break2.hex` fails with exit 3.

Not tested, because they need the board: that openFPGALoader finds the BL702 as `tangnano4k`, the SRAM load itself, the real serial path (`stty` on a USB-serial device), the LED polarity and the header position of pin 47. Whether the BL702 gives the FPGA a UART is still open (F6); if a second serial device appears when the board is plugged in, try it with `--uart`.
### 11.4 Gate-level simulation (`prover`)

Run on the Mac on 2026-12-23: Icarus Verilog 13.0, Verilator 5.054, with the netlists of 11.1 (`proofchip.json` sha256 `86b505bc…`, `proofchip.pnr.json` sha256 `fadecc55…`; built from `rtl/gowin` as committed in `b37d46d`). No board: these are simulations.

`sim/gowin/run-gatesim.sh`, after `build.sh`, runs one testbench, `sim/gowin/tb_gowin.v`. It drives only the pins `CLK` (27 MHz) and `KEY1_N`, and reads only `LED` and `UART_TX`. A run passes only if all of the following hold:

1. The UART text, decoded at the nominal 115,200 baud, equals the testbench's own copy of fpga.md 8.2 (fib, sort and primes), followed by `suite PASS` (or `suite FAIL sort` for `suite_break2`). It must have no framing error, no false start bit, and no extra byte.
2. The LED at the pin goes through the lamp test: lit 4T, then dark 4T, with each edge within 4 cycles of its expected time. Any running toggles must lie exactly on the T/2 grid. Then, for PASS, it stays lit for at least 16T with no edge. For FAIL n, each pulse is lit T and dark T, followed by the pause; the frames are checked edge by edge for frames 2 and 3, and frame 1 back from them.
3. After a KEY1 press (held for 100 cycles, during which `LED` must be lit and `UART_TX` idle), the same text appears again, and the LED pattern again. This shows that the `.data` copy works without reloading the RAM.
4. The pins are never x (iverilog runs only).

Three levels: `rtl` (`rtl/` sources); `synth` (`<name>.synth.v`, the netlist nextpnr places, with Yosys's `gowin/cells_sim.v` plus `bsram_models.v`); `routed` (`<name>.pnr.json` written back by nextpnr, prepared by `cut_netlist.py --prep` exactly as for P2, then `write_verilog`, plus `routed_models.v`). One T of the shipped design (`UNIT_LOG2 = 22`) is 4.2 M cycles, so one run of check 2 needs about 10^8 cycles. iverilog runs the gate-level netlists at only a few thousand cycles per second. The shipped netlist is therefore checked in full by **Verilator** (2-state) at all three levels. With **iverilog** (4-state), it is checked for the text, the KEY1 re-run and the lit start of the lamp test (`+text_only`). The `suite_break2` and `suite_trap` netlists (`UNIT_LOG2 = 12`, built by `build.sh` for this purpose) are checked in full with iverilog at all three levels. This is the smaller-unit case that section 8 allows: the PASS run uses the shipped bitstream's own netlist.

Results (`sim/build/gatesim-gowin/*.log`; final verdicts from `run-gatesim.sh --report-only`, see the note below the table):

| Run | Simulator | Level | Netlist (LED unit) | Checks | Result |
|---|---|---|---|---|---|
| vl-rtl-suite | Verilator | rtl | suite (2^22) | text x2, KEY1, lamp test, steady lit 16T x2 | **PASS** |
| vl-synth-suite | Verilator | synth | proofchip (2^22, shipped) | same | **PASS** (1996 s) |
| vl-routed-suite | Verilator | routed | proofchip (2^22, shipped) | same | **PASS** (1953 s) |
| vl-synth-break2 / vl-routed-break2 | Verilator | synth / routed | suite_break2 (2^12) | text with `suite FAIL sort` x2, KEY1, 205 running toggles, then frames of 2 pulses | **PASS** / **PASS** |
| vl-synth-trap / vl-routed-trap | Verilator | synth / routed | suite_trap (2^12) | text x2, KEY1, frames of 4 pulses (fault) | **PASS** / **PASS** |
| iv-rtl-suite-u12 | iverilog | rtl | suite (2^12) | full, 4-state | **PASS** |
| iv-rtl-break2 / iv-rtl-trap | iverilog | rtl | 2^12 | full, 4-state | **PASS** / **PASS** |
| iv-routed-suite-text | iverilog | routed | proofchip (2^22, shipped) | text x2, KEY1, LED lit for the whole text, no x | **PASS** |
| iv-routed-break2 / iv-routed-trap | iverilog | routed | 2^12 | full, 4-state | **PASS** / **PASS** |
| iv-synth-suite-text | iverilog | synth | proofchip (2^22, shipped) | text x2, KEY1, LED lit for the whole text, no x | **PASS** |
| iv-synth-break2 / iv-synth-trap | iverilog | synth | 2^12 | full, 4-state | **PASS** / **PASS** |
| neg-rtl-char | iverilog | rtl | suite | expected character 7 made wrong: must fail at character 7 | **caught** |
| neg-rtl-code | iverilog | rtl | suite_break2 | expect code 3 instead of 2: the LED check must fail | **caught** |
| neg-routed-char | iverilog | routed | suite_trap | expected character 40 made wrong | **caught** |
| neg-routed-code | iverilog | routed | suite_trap | expect code 2 instead of 4 | **caught** |

`run-gatesim.sh --report-only` over these logs: 20 of 20 runs give their expected verdict, `GATESIM PASS`, exit 0 (`sim/build/gatesim-report.txt`). The gate-level iverilog runs took 75 to 90 minutes of wall time each, on a machine loaded by other runs. With those timings, every fib, sort and primes text check and every LED check holds at all three levels, for PASS, FAIL sort and fault, in 2-state, and in 4-state as described above.

Note on the verdicts. The first version of the script counted any line containing "FAIL" as a failure, so it marked the two `break2` runs as FAIL. Their logs end in `GOWIN PASS`, and the only "FAIL" is the firmware's own `suite FAIL sort` text. The rule now counts only lines that start with `FAIL` or `GOWIN FAIL` (commit `a35c405`). The same logs were judged again with `--report-only`; no run was repeated for this. The four Verilator `break2`/`trap` runs were added during the final run (`--only`, compiled with the committed testbench `a35c405` through `TB=`, because the shared tree held bench's uncommitted testbench at that moment). The shipped netlist was simulated at gate level in 4-state only for the text and the lamp-test start (`iv-*-suite-text`). Its full LED pattern was checked in 2-state (Verilator).

The UART text of each run is in `sim/build/gatesim-gowin/<run>.log`. The suite finishes 16.6 ms after reset (17.0 ms for `suite_break2`), about 0.45 M cycles, so with `UNIT_LOG2 = 22` the LED shows lamp test, then steady lit, and no running toggles (Verilator logs: `0 running toggles`). With `UNIT_LOG2 = 12` the lamp test ends first, so about 200 running toggles on the T/2 grid come before the blink code.

What these simulations do not cover: timing (none of these simulations has delays); the real behaviour of the Gowin BSRAM, ALU and other cells beyond the trusted models (11.2); `gowin_pack` and the bitstream; the chip; the LED polarity (`LED_ACTIVE_LOW = 1` is assumed). Verilator is 2-state, so x-propagation is checked only in the iverilog runs.

### 11.5 External LEDs: rebuild and rerun on the new design (`bench`)

Commit `b815952` added `LED_PASS`, `LED_FAIL` and `LED_RUN` to the top, the CST and `tb_gowin.v`, so the results in 11.1, 11.2 and 11.4 apply to the netlists built before it, with the hashes named there. On the new design, on the Mac, 2026-12-23, in a private clone (`sim/build/bench/clone`, the committed tree), with nothing changed but the build:

- `sim/gowin/build.sh`: exit 0; routed Fmax 36.54 MHz at the 27 MHz constraint (seed 1); 7/124 IOB, LUT4 2749/4608; `proofchip.fs` sha256 `2da6b9f0ab97c0f120033ef89631be16cbe1c90291f700dbd1618fd4e23cac4b`; `proofchip.pnr.json` sha256 `2586c39c…`.
- P1: `proofs/equiv-gowin/equiv-core.sh --netlist sim/build/gowin/proofchip.json` (dcda5fe scripts) on the new build: 2-induction (unbounded) **PASS**, cover (7 targets) **PASS**; core netlist `core_given.v` sha256 `fe420b84…`. Its broken-netlist negatives were not rerun on this build. The `proofchip_core` module in `proofchip.synth.v` is also byte-identical to the one in the earlier build (sha256 of the module text `23264794…` in both).
- P2: `proofs/equiv-gowin/routed-equiv.sh --negative` on the new build: routed = synthesised, whole board, **PASS**; 4/4 broken routed netlists rejected.
- `sim/gowin/run-gatesim.sh` (66a31e9 version, 20 runs) with the new testbench, which also checks the three LED pins in every run: in reset and at the first character only yellow; after the text yellow off once, then only green (suite) or only red (break2, trap), each rising once, never both, again after the KEY1 re-run. Results: **20/20 as expected, `GATESIM PASS`**: the 16 positive runs PASS at rtl, synth and routed level (including `iv-synth-suite-text`, `iv-synth-break2` and `iv-synth-trap`, 4-state), and the 4 negative runs are caught. Log: `sim/build/bench/gatesim.log`. The files used (top, CST, testbench, `run-gatesim.sh`, `build.sh`, `led_report.v`) were compared with the commit and are identical.
- Negative checks of the new checks (RTL, by hand): a top whose green LED follows `fault` instead of `done`, and one whose yellow LED ignores `fault`, were both rejected (`FAIL EXT`).

The complete `proofs/equiv-gowin/run.sh` on this build was then run end to end by the independent reviewer (docs/review-m5.md, at `08a3fa1`): `equiv-gowin: PASS` with P1 2-induction and cover PASS and 13/13 broken netlists rejected, P1s PASS with 12/13 rejected and `mux_swap` proven equivalent, P2 PASS (183 FF, 6 BSRAM, 943 pins) with 4/4 rejected; and `reproduce.sh m5` from a fresh clone, gatesim 20/20. **The current figures are those of this section and of the review: 36.54 MHz, 183 FF, 943 compared pins.** Sections 11.1, 11.2 and 11.4 quote the earlier netlists (37.39 MHz, 180 FF, 936 pins).

Not verified: anything on the board, including the header positions of pins 39, 40, 41 and 47, which come only from the Sipeed pinout bitmap. docs/bench.md section 4 gives a multimeter check of those positions on the running design before anything is wired.

## 12. Known limits

- No hardware run. The LED polarity, the header position of pin 47, and the power-up behaviour of the GW1NSR are unverified.
- The BL702 gives the FPGA no USB-UART on this board (F6, checked in [m5b.md](m5b.md)), so the UART report needs an external adapter.
- `gowin_pack`, the bitstream and the chip are trusted. P4, if it is done, gives only a simulation check of the unpacked bitstream.
- Timing comes from nextpnr's Gowin timing model for one seed. It is not measured.

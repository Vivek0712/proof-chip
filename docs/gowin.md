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
| F3 User LED | One LED, pin 10 (the `MODE` pin, IOT7A), LVCMOS33, DRIVE=8. **The polarity is not confirmed by any source.** | S1 `key_blink.cst` lines 2 and 3; P1 `examples/led.md` line 104; A2 (`PIN10_IOT7A/7B MODE`) |
| F4 Keys | KEY1 is pin 14 and KEY2 is pin 15, both in bank 3 (1.8 V): LVCMOS18 with `PULL_MODE=UP`. A pressed key reads low. This is inferred from the pull-up and the inverted read in S1; no source says it in words. | A2 (`PIN14_IOB4B KEY1`, `PIN15_IOB5A KEY2`); S1 `key_blink.cst` lines 4 to 7 and `key_blink.v` line 26 (`~key[0]`) |
| F5 Reset key | KEY1 | S1 README line 21 ("KEY_1 is reset"), `dk_video.cst` (`IO_LOC "I_rst_n" 14;`) |
| F6 USB-UART to the FPGA | **Not confirmed. The sources conflict.** The BL702 is the JTAG programmer (P1 line 42). Sipeed's general FAQ says "the debugger can be used for Jtag and UART" (P2 line 71), but no 4K-specific source shows UART wiring. Third-party notes disagree: one says there is no UART, another says solder bridges R11 and R12 connect the BL702 to FPGA pins 34 and 35. | P1, P2; third-party sources are not used for the design |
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

The CST must name every port, so that a misspelt name is an error. If nextpnr only warns about an unconstrained IO, `build.sh` should fail on that warning.

## 6. Result reporting on the LED

The polarity of the LED is unknown (F3). The top therefore has a parameter `LED_ACTIVE_LOW`, default 1, and the pattern is designed so that it can be read with either polarity. "Lit" below means the logical LED state; with the wrong polarity, lit and dark swap.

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
- Risk: KrewKal allows network access to GitHub and PyPI only. Pulling a Docker base image and installing apt packages need other hosts. If the container build is refused, `repro` posts the refusal on the board and does not work around it. The native run on the Mac is still required.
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
### 11.3 Board run script (`port`)

`sim/gowin/board-run.sh [--fs FILE] [--flash] [--uart DEVICE] [--seconds N] [--check-capture FILE]`:

1. Detect: `openFPGALoader -b tangnano4k --detect`. It must print the GW1NSR-4C IDCODE `0x0100981b` (openFPGALoader v1.2.0 `src/part.hpp` line 449, source O1). A different IDCODE stops the script before any load.
2. Load: SRAM by default (`--write-sram`), lost at power-off. The SPI flash is written only with `--flash`.
3. Report: with `--uart DEVICE` the serial port is opened (115200 8N1, raw) before the load and read for `--seconds` (default 5) after it. The capture is saved in `sim/build/gowin/board-uart.txt` and must equal the script's own copy of the expected text (section 8.2 plus `suite PASS`, CR LF line ends) byte for byte. The only tolerance: leading `0x00`/`0xff` bytes, which pin 47 (an MSPI pin during configuration) may produce before the design drives it; they are counted and printed. Without `--uart`, the script prints the LED table of section 6 in words. `--check-capture FILE` compares a saved capture without a board.

Exit status: 0 loaded and UART matched (or no `--uart`: read the LED), 1 usage, missing tool or bitstream, wrong IDCODE or failed load, 2 no board, 3 UART text differs.

Tested today (2026-12-23), with no board attached:

- `sim/gowin/board-run.sh` with the real openFPGALoader 1.2.0: exit 2, printing openFPGALoader's `unable to open ftdi device: -3 (device not found)` and `board-run: NO BOARD: no Tang Nano 4K was found on USB ... Nothing was loaded.`
- `sim/gowin/test-board-run.sh`: 23 of 23 cases PASS. It runs the real no-board case (also with `--flash`), then a stand-in `openFPGALoader` (a shell script first on `PATH`) that has no device, a wrong IDCODE, a GW1NSR-4C that loads, or a failing load. It checks that no load is tried without the right device, that SRAM is the default and flash is written only with `--flash`. It runs the UART path end to end with a pseudo-terminal in place of the adapter (the right text passes, `suite FAIL sort` gives exit 3), and checks the comparison against a wrong digit, a missing CR LF, an extra byte, a leading printable byte, LF-only line ends and an empty capture (all exit 3), and the leading-glitch tolerance (exit 0).
- The UART text from the RTL smoke simulation of `suite.hex` (captured by the testbench) passes `--check-capture`; that of `suite_break2.hex` fails with exit 3.

Not tested, because they need the board: that openFPGALoader finds the BL702 as `tangnano4k`, the SRAM load itself, the real serial path (`stty` on a USB-serial device), the LED polarity and the header position of pin 47. Whether the BL702 gives the FPGA a UART is still open (F6); if a second serial device appears when the board is plugged in, try it with `--uart`.
### 11.4 Gate-level simulation (`prover`)

## 12. Known limits

- No hardware run. The LED polarity, the header position of pin 47, and the power-up behaviour of the GW1NSR are unverified.
- The USB-UART is not confirmed (F6), so the UART report needs an external adapter.
- `gowin_pack`, the bitstream and the chip are trusted. P4, if it is done, gives only a simulation check of the unpacked bitstream.
- Timing comes from nextpnr's Gowin timing model for one seed. It is not measured.

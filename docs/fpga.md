# proofchip_soc: M2 FPGA design

Status: the SoC, bitstreams and gate-level simulations exist; measured results are in section 12. Sections 1 to 11 are the design.
No board is attached to this project. Nothing here is a hardware result.

Target: Lattice iCE40 UP5K (SG48) on the iCEBreaker, open-source flow (Yosys, nextpnr-ice40, icestorm). The core is `rtl/proofchip_core.v`, unchanged; its ports are in [design.md](design.md) section 3.

## 1. Decisions

| Decision | Reason |
|---|---|
| One 8 KiB memory for code and data, in block RAM | The bitstream can preload block RAM. It cannot preload SPRAM, which would need a loader or a boot ROM. The installed `icebox_vlog` also has no SPRAM cell, so SPRAM would rule out post-route simulation. |
| One shared memory port, no arbiter | The core requests a fetch only in FETCH and data only in EXEC, so `imem_valid` and `dmem_valid` are never high together. |
| Every access takes 2 cycles | Block RAM reads are registered. One rule for memory and I/O keeps the bus small. |
| `main()` is not changed; printing is separate code in `sim/fpga/` | `sim/run-program.sh` keeps working, because its memory has no UART. |
| `.data` is copied from a load image at every start | The memory is not reloaded by the reset button. Without the copy, `sort` would run on already sorted data and report 0 swaps. |
| Done and fault are LEDs driven by hardware | They are visible at the pins, so the same testbench works for RTL, synthesised and routed designs. |

## 2. Block diagram

```
 proofchip_icebreaker (board top)
 +--------------------------------------------------------------------+
 | CLK 12 MHz ------------------------------> clk (everything)        |
 | BTN_N --> 2-FF sync --+                                            |
 | power-on counter -----+--> rst (registered, active high)           |
 |                                                                    |
 |  proofchip_soc                                                     |
 |  +--------------------------------------------------------------+  |
 |  |  proofchip_core                                              |  |
 |  |   imem port --+                                              |  |
 |  |               +--> bus mux + decode --+--> RAM 2048 x 32     |  |
 |  |   dmem port --+        |              |    (16 block RAMs)   |  |
 |  |                        |              |                      |  |
 |  |                        |              +--> UART TX ----------+--+--> TX
 |  |                        |              +--> LED register -----+--+--> LED1..LED5
 |  |                        |              +--> DONE register --+ |  |
 |  |   halted --------------+-------------------> done / fault -+-+--+--> LEDG_N / LEDR_N
 |  +--------------------------------------------------------------+  |
 +--------------------------------------------------------------------+
```

There is one clock domain. `BTN_N` is the only asynchronous input.

## 3. Resource budget

UP5K totals: 5280 LUTs, 30 block RAMs of 4 Kbit, 4 SPRAMs of 32 KiB.

| Part | LUT4 | Block RAM | Basis |
|---|---|---|---|
| Core | 1416 | 4 | measured: `synth_ice40` on the core alone, Yosys 0.72; also 100 FFs and 264 carry cells |
| Memory, 8 KiB | read mux only | 16 | 2048 x 32 bits / 4096 bits |
| Bus, UART, LEDs, reset | a few hundred | 0 | estimate |
| **Total** | **about 2000** | **20 of 30** | SPRAM: 0 of 4 |

Yosys puts the register file in 4 block RAMs, although the RTL reads it asynchronously. It merges the read address with the `insn_q` flip-flops and adds forwarding logic. This matters for equivalence (section 10).

This table is the estimate made before the build; the actual figures are in section 12.1. The path to watch starts at the register-file block RAM, runs through the `ea` adder and the bus mux, and ends at the memory address. The budget at 12 MHz is 83.3 ns.

## 4. Memory map

| Address | Name | Access | Meaning |
|---|---|---|---|
| `0x0000_0000` to `0x0000_1FFF` | RAM | R/W, fetch | 8 KiB; reset address 0; initial stack pointer `0x2000` |
| `0x1000_0000` | `UART_DATA` | W | Write with `wmask[0]`: send bits [7:0]. Reads 0. |
| `0x1000_0004` | `UART_STATUS` | R | Bit 0 = `tx_busy`, other bits 0. Writes ignored. |
| `0x1000_0008` | `LEDS` | R/W | Bits [4:0] drive LED5..LED1. Reset 0. Written with `wmask[0]`. |
| `0x1000_000C` | `DONE` | R/W | Bit 0 = program finished. Set by writing 1; cleared only by reset. |
| anything else | unmapped | | Completes, reads 0, ignores writes, sets the sticky `bus_err` |

- Decode the full address. RAM must not alias.
- A fetch outside RAM returns 0, which is an illegal instruction, so the core halts. It also sets `bus_err`.
- An unmapped access must still get `ready`, or the core would wait forever.
- A byte written to `UART_DATA` while `tx_busy` is 1 is dropped. Software must poll first.
- No register has read side effects, because the core always reads whole words.

## 5. Bus timing

```
req   = imem_valid || dmem_valid
addr  = imem_valid ? imem_addr : dmem_addr
start = req && !ack
ack  <= start            (0 in reset)
imem_ready = ack && imem_valid
dmem_ready = ack && dmem_valid
```

| Cycle | Bus |
|---|---|
| 0 | `req = 1`, `ack = 0`. At the closing edge, RAM is read or written, or an I/O write takes effect. |
| 1 | `ack = 1` and read data is valid. The transfer completes at the closing edge. |

- **Gate every write with `start`.** Otherwise a store happens twice and the UART sends a byte twice.
- Register the I/O read data and the RAM/I/O select, so that they line up with the RAM output.
- Write RAM only when `dmem_valid`, using `dmem_wmask` as byte enables.
- Nothing may depend on RAM read data in a write cycle.
- Resulting speed: 3 cycles per instruction, or 4 for a load or store.

## 6. Reset and power-up

- Hold `rst` for at least 256 cycles (21 us) after configuration, from a counter whose flip-flops start at 0. UP5K block RAM is not reliably readable immediately after configuration.
- The button resets the core, bus, UART and I/O registers through the synchroniser. It does not restore RAM contents. Contact bounce only causes more resets.
- The core needs no `initial` blocks. In `rtl/fpga/`, use them only for the power-on counter, the synchroniser and the RAM image.

## 7. UART and LEDs

- 8 data bits, no parity, 1 stop bit, least significant bit first, idle high.
- Divider 104: 12 MHz / 104 = 115,385 baud, 0.16 % above 115,200. One byte takes 1040 cycles.
- `tx_busy` is high from the write until the end of the stop bit.
- `done = halted && DONE && !bus_err`. The program must drain the UART before it sets `DONE`.
- `fault = bus_err || (halted && !DONE)`. A trap in the middle of a program shows as a fault.

## 8. Programs

### 8.1 Files

| File | Content |
|---|---|
| `sim/programs/fib.c` | unchanged; `fib[20]`, returns the checksum |
| `sim/programs/sort.c`, `primes.c` | ported from the harness; results in `out[]`, return the count |
| `sim/fpga/link.ld` | 8 KiB RAM at 0; `.data` has a separate load address; stack top `0x2000`; assert at least 1 KiB of stack |
| `sim/fpga/crt0.S` | start-up code, below |
| `sim/fpga/report_{fib,sort,primes}.c` | `void report(int result)`: prints the result and the array |
| `sim/fpga/uart.c`, `uart.h` | `putc` (poll, then write), `puts`, unsigned decimal |

Start-up order:

1. Set `sp`.
2. Copy `.data` from its load address and clear `.bss`.
3. Call `main`, then `report(a0)`.
4. Wait until `tx_busy` is 0.
5. Write 1 to `DONE`, then execute EBREAK at `_halt`.

RV32I has no multiply or divide, and the build uses `-nostdlib`. Print decimals by subtracting powers of ten.

With `-O1` and the existing start-up code, each program is under 200 bytes of code and data, before the print code.

### 8.2 Expected output

Each line ends with CR LF, and there is no other output. Numbers have no leading zeros.

| Program | Exact text |
|---|---|
| fib | `fib a0=359945` |
| sort | `sort swaps=32` |
| | `sort out=1 3 7 14 19 25 33 42 56 61 88 99` |
| primes | `primes count=25` |
| | `primes out=2 3 5 7 11 13 17 19 23 29 31 37 41 43 47 53 59 61 67 71 73 79 83 89 97` |

These values were computed separately in Python, not on the core. The program prints values only. The testbench decides whether they are right, and its expected text must not come from the program.

### 8.3 Loading

The C files are compiled, converted to 32-bit little-endian words (one per line, 2048 lines), and read by `$readmemh` during synthesis. The image becomes the block RAM `INIT` values in the bitstream.

- Fill unused words, including `.bss` and the stack, with `a5a5a5a5`, so that missing start-up code shows up.
- Pass the file name as a parameter of `proofchip_soc`.
- `build.sh` runs the full flow once per program: `build/fpga/<prog>.bin`. `proofchip.bin` is a copy of `fib.bin`.
- Fail the build if an image is missing, empty or too large. Yosys may otherwise build an uninitialised memory.
- `icebram` could swap images in a routed design without a new place and route. It is an optional speed-up.

## 9. Pins

From `icebreaker.pcf` in the public icebreaker-verilog-examples repository.

| Signal | Pin | Direction | Use |
|---|---|---|---|
| `CLK` | 35 | in | 12 MHz board oscillator |
| `TX` | 9 | out | UART to the USB bridge |
| `BTN_N` | 10 | in | Reset, low when pressed; set `-pullup yes` in the PCF |
| `LEDG_N` | 37 | out | Low = `done` |
| `LEDR_N` | 11 | out | Low = `fault` |
| `LED1` to `LED5` | 26, 27, 25, 23, 21 | out | `LEDS[0]` to `LEDS[4]`, on the PMOD 2 section |

`RX` (pin 6) is unused. The RGB LED pins (39 to 41) are avoided because they need a special driver cell. LED1 to LED5 are assumed to be active high; this has not been checked against the schematic. Do not use `-nowarn` for these pins, so that a misspelt name is reported.

## 10. Checks

### Build: `sim/fpga/build.sh`

- `synth_ice40`, then `nextpnr-ice40 --up5k --package sg48 --freq 12`, then `icepack`. Never use `--timing-allow-fail`.
- For each program, `report.txt` gives LUT, FF, block RAM and SPRAM use, Fmax as reported by nextpnr, the nextpnr seed and the tool versions.
- Run `icetime` as a second opinion. Report both figures if they differ.

### Simulation: `sim/fpga/run-gatesim.sh`

One testbench drives only the pins of `proofchip_icebreaker` and decodes `TX` at the nominal 115,200 baud (8680.6 ns per bit), not at the design's own divider. Three designs times three programs:

| Design | Source |
|---|---|
| RTL | `rtl/` and `rtl/fpga/` |
| Synthesised netlist | Yosys `write_verilog` plus the iCE40 `cells_sim.v` |
| Routed netlist | `icebox_vlog` on the `.asc` file; if it does not work, record why |

A run passes only if all of these hold:

1. The UART text equals section 8.2 exactly, with no framing error and no extra byte.
2. `LEDG_N` goes low before the timeout, and `LEDR_N` stays high after reset.
3. After a press of `BTN_N`, the program prints the same text again. This covers the `.data` copy.

Include one negative test, such as one wrong expected character, which must make the script fail. These simulations have no delays. Timing evidence comes only from nextpnr and icetime.

### Equivalence: `proofs/equiv/`

Goal: the synthesised `proofchip_core` netlist matches `rtl/proofchip_core.v` in every cycle, for all inputs.

- **Which netlist.** Prefer the one that is placed. Try `synth_ice40 -noflatten`, so that the core stays a separate module in the SoC netlist, and prove that module. If this does not fit, does not meet timing or does not work in nextpnr, prove a standalone synthesis of the core with the same options. Then state that the core inside the flattened SoC is not covered.
- **Register file.** The RTL has 31 registers read asynchronously. The netlist has 4 `SB_RAM40_4K` cells read synchronously, plus 34 forwarding flip-flops with no RTL counterpart. Matching by name is therefore not enough. Both memories need to be expanded, and the proof probably needs an invariant that relates the block RAM output and forwarding flip-flops to `regs[insn_q[..]]`.
- **State that does match.** `state`, `pc_q` and `insn_q` keep all 66 flip-flops under their own names.
- **Initial state.** `regs` and `insn_q` are not reset. A mismatch that depends only on different initial contents is not a real one. Any assumption used to exclude it must be written down.
- **If induction does not close**, report a bounded result as bounded, with its depth. Do not call it equivalence.
- **Negative test.** A deliberately changed netlist must fail.

Not covered in any case: the SoC around the core, block RAM initialisation, place and route, the bitstream, timing and the device. The proof also trusts Yosys and its cell models.

## 11. Work split

| Owner | Files | Work |
|---|---|---|
| Architect | `docs/fpga.md` sections 1 to 11 | This design. Post on the board before changing an interface. |
| Builder | `rtl/fpga/`, `sim/fpga/`, `sim/programs/` | SoC, board top, PCF, programs, build and simulation scripts; the build results in section 12 |
| Prover | `proofs/equiv/` | Equivalence script and its coverage notes; re-run of `contracts/run-proofs.sh 8 bitwuzla` (44 checks); the proof results in section 12 |
| Reviewer | review post and notes | Independent check of the results; does not fix them |

Order:

1. The prover can start now with a standalone core netlist: `synth_ice40 -top proofchip_core`.
2. The builder gets the RTL SoC running all three programs, then `build.sh`, then the netlist simulations.
3. The builder posts the synthesis options and whether `-noflatten` works. The prover then points the script at that netlist.

`rtl/proofchip_core.v` stays frozen unless a finding requires a change. The gate copies only `rtl/*.v`, so files in `rtl/fpga/` do not affect it. Keep them out of `rtl/` itself.

`build/` is not in the task's write scope, but the task puts the bitstream and report in `build/fpga/`. If the agent policy refuses those writes, post the refusal; the owner decides.

## 12. Results

### 12.1 Build

`sim/fpga/build.sh` exits 0. From `build/fpga/report.txt` (Yosys 0.72, nextpnr seed 1, constraint 12 MHz):

| LUT4 | FF | Carry | Block RAM | SPRAM | Logic cells placed | Fmax, nextpnr | Fmax, icetime |
|---|---|---|---|---|---|---|---|
| 1572 | 147 | 279 | 20 of 30 | 0 of 4 | 1693 of 5280 (32 %) | 16.48 MHz | 16.34 MHz |

- The figures are the same for all programs, because only the block RAM contents differ.
- Timing is met at 12 MHz: the slowest path takes 61.2 ns of the 83.3 ns period (icetime).
- These are static timing estimates for one placement seed, not measurements on a board.
- The homebrew nextpnr prints an empty version string, so the report has none.

Synthesis options: `synth_ice40 -device u`, with the attribute `keep_hierarchy` on `proofchip_core` only. This replaces the `-noflatten` proposal in section 10: the core stays a separate module in the netlist that is placed, and the rest is flattened. The `proofchip_core` module is identical in all six netlists.

### 12.2 Simulation

`sim/fpga/run-gatesim.sh` exits 0. It runs `build.sh` first and takes about 100 s in total. `--no-build` reuses the existing build.

| Program | RTL | Synthesised | Routed | UART characters |
|---|---|---|---|---|
| fib | pass | pass | pass | 15 |
| sort | pass | pass | pass | 58 |
| primes | pass | pass | pass | 100 |
| bus (hardware test) | pass | pass | pass | 15 |
| trap (hardware test) | pass | pass | pass | 11 |
| done (hardware test) | pass | pass | pass | 25 |
| fib, one expected character wrong | fails, as intended | fails, as intended | fails, as intended | |

- Each run includes a button press and a second, identical output.
- `sim/fpga/test_bus.c` is an addition to the design. It checks byte lanes, register read-back, dropped UART writes and unmapped addresses, and expects the red LED. It also sets an LED pattern, which checks the order of LED1 to LED5.
- `sim/fpga/test_trap.c` is an addition too. It executes an illegal instruction before `DONE` and expects the red LED.
- `sim/fpga/test_done.c` sets `DONE` and then keeps printing. The green LED must stay off until the core halts.
- The testbench checks the length of the power-on reset by comparing the time to the first UART bit after power-on with the time after a button press.
- In both netlist simulations `TX` is low before the first clock edge, because the flip-flops start at 0. That is less than one 83 ns cycle, against a bit time of 8.7 us, so a receiver should ignore it. The testbench starts checking after four cycles.
- The routed netlist is the `icebox_vlog` output for the same `.asc` file that is packed into the bitstream. `sim/fpga/fix_ports.py` rewrites its port list, because Icarus rejects the original form. The logic is not changed.

Not simulated: a fetch from outside RAM, a button press while a program is running, and any delays.

### 12.3 Equivalence and gate re-run

**The placed `proofchip_core` netlist is proved equivalent to `rtl/proofchip_core.v`: every output matches in every cycle after the first clock edge, for all inputs and with no depth limit**, under assumptions A1 to A3 below.

```
proofs/equiv/run-equiv.sh --netlist build/fpga/fib.json --negative   # the placed netlist
proofs/equiv/run-equiv.sh --negative                                 # standalone synthesis, needs no build
```

| Netlist of `proofchip_core` | Proof | Cover | Broken copies rejected |
|---|---|---|---|
| `build/fpga/fib.json`, the file nextpnr places | PASS | PASS | 11 of 11 |
| `build/fpga/fib.synth.v`, the file that is simulated | PASS | PASS | not run |
| Standalone `synth_ice40` of the core | PASS | PASS | 11 of 11 |

The core module extracted from the JSON files of all five builds is byte-identical, so the first row holds for each of them.

**Method.** `proofs/equiv/miter.sv` drives the RTL and the netlist with the same free inputs. SBY proves it by 2-induction with Bitwuzla. The netlist uses the Yosys iCE40 cell models (`cells_sim.v`). No memory is a black box: the RTL register file and the 4 register-file block RAMs are both expanded to flip-flops. The proof compares:

- all 7 outputs, also when the matching `valid` is low;
- `state`, `pc_q` and `insn_q`;
- registers x1 to x31 against both block RAM copies (one per read port). Yosys stores each 16-bit half in bit-reversed order, and the script maps this.

**Assumptions**, all about the first cycle. After it, every input is free, including `rst`.

| | Assumption | Why it is acceptable |
|---|---|---|
| A1 | `rst` is high at the first clock edge | The board top holds reset for at least 256 cycles after configuration (section 6). |
| A2 | `insn_q` powers up equal on both sides | The RTL leaves it open, so this only selects one of its allowed start values. |
| A3 | x1 to x31 power up equal in the RTL and in both block RAM copies | The RTL side is as in A2. That the two copies agree is a real assumption. It fits the placed design: in each of the five `.asc` files exactly 4 of the 20 block RAMs are initialised to all zeros. The other 16 hold the program image, whose fill pattern is not zero. |

**Can the check fail?** The cover run reaches a second fetch, a load, a word store, a byte store, a trap, a backward jump, and a store of a value written to x5 earlier. Each of the 11 broken copies gives a counterexample from reset: 8 inverted LUTs, a block RAM that loses writes, a wrong read address bit, and a dead forwarding flip-flop. These 11 are a sample, not a measure of coverage.

**Not covered:**

- the SoC and board top around the core, and the hierarchy boundary between them;
- place and route, the bitstream, timing and the device. The routed netlist is only simulated (section 12.2);
- block RAM behaviour that the cell model leaves out, such as reads shortly after configuration;
- errors shared by both sides: Yosys reads the RTL for both synthesis and proof, and its cell models are trusted;
- whether the RTL is correct. That is the job of the gate below, with the limits listed in [proofs.md](proofs.md).

**Gate re-run.** `contracts/run-proofs.sh 8 bitwuzla` reports **44/44 PASS** (2026-12-22). `rtl/proofchip_core.v` is unchanged since M1 (SHA-256 `dd1e3738a31e...`). The gate checks the RTL, not the netlist, and its results are bounded.

## 13. Known limits

- No hardware run. Pins, LED polarity, UART link and power-up behaviour are untested on a board.
- Netlist simulation is directed testing with three programs, three hardware tests and no delays.
- The SoC logic outside the core is simulated, not proved.
- 8 KiB for code, data and stack, with no memory protection. A stray write can corrupt the program or the `.data` load image until the FPGA is configured again.
- Transmit only: no UART receive, interrupts, timer or program loading at run time.

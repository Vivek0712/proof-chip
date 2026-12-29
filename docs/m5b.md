# M5b: the first hardware run

Status: **done on 24 December 2026.** On a Sipeed Tang Nano 4K, powered and loaded over its USB-C cable only:

- The proved core ran its C self-test (Fibonacci, bubble sort, prime sieve), and all three gave the right results.
- All 82 programs written by `rvcc`, the Rattle-proven compiler of M4 ([m4.md](m4.md)), gave the value an independent evaluator expects.
- A bitstream with one corrupted instruction was caught.

The rvcc result was confirmed by eye for each batch on its own, and again in one full run. The corrupted bitstream was caught both times it was loaded.

<img src="img/chain.svg" alt="The chain from a Rattle-proven compiler to an LED on a real FPGA: compiler proved, the project's own RV32I model tested against the core, core proved against RV32I (bounded), Gowin netlist proved equal to the RTL, routed design tested, bitstream and silicon trusted, 82 of 82 programs observed correct on the board." width="100%">

**What this does and does not claim.** Every link from a Rattle program to the FPGA is proved, tested or trusted, as the figure labels it, and the whole chain has now run on real hardware. It is **not** one end-to-end proof for every program. For 81 of the 82 programs that ran, there is now also one proof each, from the source text to the gate netlist: [e2e.md](e2e.md). The weakest links are the cross-check between this project's own RV32I model, written in AnTT, and the core (tested, not proved), the routed design (simulated, not proved), and the bitstream tools and the chip, which are trusted. The board result is what a person saw on the LED, written down at the time.

## 1. What ran

| Run | Bitstream | What it checks | Seen on the LED | Result |
|---|---|---|---|---|
| Core self-test | `proofchip_tangnano4k`, `LED_ACTIVE_LOW=0`, sha256 `e0ebb3f6ce184d77..` | `fib`, `sort`, `primes` in C, compiled with GCC ([fpga.md](fpga.md)) | lamp test, then steady on | PASS |
| rvcc batch 0 | `proofchip_rvcc_tn4k`, 49 programs, `56b9fb4c74a1b76a..` | every program's value, halt address and instruction count | lamp test, then steady on | PASS |
| rvcc batch 1 | 13 programs, `46b97187a17d4142..` | as above | lamp test, then steady on | PASS |
| rvcc batch 2 | 12 programs, `3ab7ca2f7c9efadd..` | as above | lamp test, then steady on | PASS |
| rvcc batch 3 | 8 programs, `163876aed477bb24..` | as above | lamp test, then steady on | PASS |
| rvcc `neg-rom` | batch 0 with one code word changed, `3b890dd5d62c1fa4..` | must be caught | one pulse, pause, repeated | FAIL 1, as it must |

<img src="img/board-pass.jpg" alt="Tang Nano 4K on USB-C with its user LED (lower red LED) steady on after the C self-test passed. The upper red LED is the power LED." width="420">

The photo is from the core self-test run. The lower red LED is the user LED (pin 10), steady on. The upper one is the power LED.

Every load ended with `DONE` and `CRC check: Success`. The loader logs and the time of each load are in [`evidence/m5b/`](evidence/m5b/): `rvcc-20261224-034119` (run 1: all five loaded 7 s apart; only the corrupted bitstream's blinking was observed and recorded), `-034232` to `-034440` (each batch again, one at a time, each confirmed before the next load) and `-034601` (run 2, 15 s per bitstream, every result observed). The core self-test is in `evidence/m5b/core-selftest/`.


## 2. How 82 programs fit on a small FPGA

The GW1NSR-4C has 10 block RAMs of 2 KiB. That is too small for one image per bitstream at M4's layout, where each image starts at address 0 and its code starts at `0x800`. So `proofchip_rvcc_tn4k` packs a batch of images into one ROM and replays the address map the core expects:

- **Packing.** [`sim/gowin/rvcc/mkbatches.py`](../sim/gowin/rvcc/mkbatches.py) keeps, for each image, the 2 prologue words, the inputs up to the last non-zero one and the code. It checks that every word it drops is 0. Before the image blocks, the ROM holds a table of 5 words per image: base, lengths, expected `a0`, halt address and retired count. Greedy packing into 4,096 words gives 4 batches: 49, 13, 12 and 8 images.
- **Address map.** The core sees each image exactly as in [m4.md](m4.md), section 5. Words 0 and 1 are the prologue, words 256 to 511 are the inputs and words from 512 are the code. Any other word inside the image reads 0, and words past it read `a5a5a5a5`, as in `sim/m4/tb_m4.v`. Nothing can write the ROM. The image words are unchanged: the core runs rvcc's output as rvcc wrote it.
- **One read port.** The table read (while the core is held in reset) and the core's fetches share one read port, so Yosys maps the ROM to block RAM. With two read ports the ROM became logic and did not fit (LUT4 at 352 %).
- **Checks on the chip.** For each image, from reset, the sequencer checks what `tb_m4.v` checks. The first failing check of the first failing image becomes the LED code:

| Code | Check |
|---|---|
| 1 | `RESULT` (`0x10000010`) written exactly once, equal to the expected `a0` |
| 2 | `DONE` (`0x1000000C`) written exactly once, equal to 1 |
| 3 | no other store, and no access at or above 64 KiB other than those two |
| 4 | the core halts within 200,000 cycles |
| 5 | the last instruction fetched (the `EBREAK`) is at the expected halt address |
| 6 | the number of instructions fetched equals the expected retired count |

Steady on after the lamp test means all six checks passed for every image in the batch. The expected values come from `sim/m4/images/expected.txt`, which `eval.py` computed independently of `rvcc` (m4.md, section 10).

## 3. Results off the board

| Check | Command | Result |
|---|---|---|
| RTL simulation, real `proofchip_core` | `sim/gowin/rvcc/run-sim.sh` | 49/49, 13/13, 12/12, 8/8: **82 of 82 PASS** |
| The checker catches errors | same script, 4 sabotaged batches | `neg-a0` (wrong expected value) code 1, `neg-pc` (wrong halt address) code 5, `neg-ret` (wrong count) code 6, `neg-rom` (one code bit flipped) code 1: **4 of 4 caught** |
| Build and timing | `sim/gowin/rvcc/build-rvcc.sh` | all 5 bitstreams routed; Fmax 32.01 to 34.31 MHz against the 27 MHz clock (nextpnr, seed 1); batch 0 uses LUT4 3,075 of 4,608 (66 %) and BSRAM 10 of 10 |
| Netlist equals RTL (P1) | `proofs/equiv-gowin/equiv-core.sh --netlist sim/build/gowin-rvcc/b0.json --negative` | equivalence by 2-induction, unbounded: PASS. Of 13 sabotaged netlists, 12 rejected; the 13th, `mux_swap`, is proven equivalent to the RTL by 2-induction, so it is not a broken netlist ([gowin.md](gowin.md), 11.2) |
| Reproducible bitstreams | `build-rvcc.sh` again, after the board runs | all 5 sha256 values identical to the bitstreams that ran on the board |
| Board script self-test | `sim/gowin/test-board-run.sh` | all PASS, including the two new cases below |

The core inside the rvcc build is synthesised again, so its netlist is not textually the same as in the M5 build. P1 was therefore rerun on the rvcc netlist itself rather than carried over.

## 4. What the bench taught us

- **F3, LED polarity: active high.** On the board, the M5 default `LED_ACTIVE_LOW=1` showed a blink, then steady dark. A build with `LED_ACTIVE_LOW=0` showed a blink, then steady on. Both are a PASS, and the second is the right polarity. `bench-run.sh` and the rvcc top now use 0. The RTL default of `proofchip_tangnano4k` stays 1, because the M5 simulations and gate checks are recorded against it. Changing it would only flip how the LED reads.
- **F6, USB-UART: not wired on this board.** The BL702 shows two serial ports. The first is the JTAG channel: opening it as a serial port breaks loading until the board is detected again. On the second, builds with `UART_TX` on pin 35 and on pin 34 (the pins a third-party note names) sent 0 bytes. The text report therefore needs an external 3.3 V adapter on pin 47 ([bench.md](bench.md), section 5). That check is still to do.
- **A bad USB cable can look like success.** With a worn cable, every load ended with `FAIL` and status `0x80fa00fa`. That status means configuration rejected, and it showed even for Sipeed's own LED example. Yet openFPGALoader 1.2.0 exited 0. `board-run.sh` now fails when the loader prints `FAIL`, or when an SRAM load does not end with `DONE` and `CRC check: Success`. Two new self-test cases cover this. A short data cable fixed the loads.
- **Evidence must live outside the build folder.** `build.sh` starts by deleting `sim/build/gowin/`. Evidence now goes to `sim/build/bench-evidence/`, and the rvcc bitstreams to `sim/build/gowin-rvcc/`.

## 5. Reproduce

You need the M5 tools ([gowin.md](gowin.md)) and, for the board, a Tang Nano 4K and a USB-C data cable.

```bash
sim/gowin/rvcc/run-sim.sh          # 82 of 82 in RTL simulation, 4 of 4 negatives caught
sim/gowin/rvcc/build-rvcc.sh       # 5 bitstreams in sim/build/gowin-rvcc/, Fmax checked
sim/gowin/rvcc/board-rvcc.sh       # loads b0, b1, b2, b3, then neg-rom, to SRAM (never flash)
sim/gowin/bench-run.sh             # the core's C self-test, with evidence saved
```

`board-rvcc.sh --pause 15` leaves 15 s per bitstream, so each LED pattern is easy to read or film. `board-rvcc.sh b2` loads one batch. Loads go to SRAM only and are lost at power-off.

## 6. Limits

- **Not one proof.** See the figure. The link between this project's RV32I model and the core is a test of 60,000 random programs with 0 mismatches. The core proof is bounded to 20 to 30 cycles and has three known gaps ([proofs.md](proofs.md)). The routed design is checked by simulation of the M5 build, and the rvcc builds by timing analysis and this board run. `gowin_pack`, openFPGALoader and the silicon are trusted.
- **Observed by eye.** The rvcc results were read from the LED by the person at the bench and written down at once, with the load times. There is no video of the rvcc runs. The core self-test has a photo and a 9 s video. A cropped GIF of that video is in `img/board-run.gif`, and the original stays outside the repository.
- **The 82 programs are M4's test set:** 42 chosen cases and 40 random expressions. They show the chain works on real hardware. They do not show that every program works.
- **No UART text yet.** The byte-for-byte serial check waits for the external adapter.

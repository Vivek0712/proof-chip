# Bench guide: proofchip on your Tang Nano 4K

This is the step-by-step guide for the runs on the real board. It was written
before a board was attached. Step 1 has since been done on a real Tang Nano 4K
(24 Dec 2026): the self-test passed, and the board facts it found are in
[m5b.md](m5b.md), section 4. Steps 3 to 5 (soldering, external LEDs, the
UART) have not been tried on hardware yet. Every pin and header position comes
from the Sipeed pinout image cited in section 2.

**Use `sim/gowin/bench-run.sh` for step 1.** It builds with `LED_ACTIVE_LOW=0`,
the polarity the board turned out to have, and saves the evidence. Use a short
USB-C *data* cable: a worn cable made every load fail.

What you need: the Sipeed Tang Nano 4K, a USB-C cable, the two male pin
headers, a soldering iron (about 25 W) with flux and solder, a breadboard,
jumper wires, one red, one green and one yellow 5 mm LED, three 330 ohm
resistors, the FT232RL USB-serial adapter and a multimeter.

Do the steps in order. Step 1 needs no soldering and already tells you whether
the design works.

## 1. First test: bare board, USB-C only (no soldering)

1. Build the bitstream once (about 2 minutes):

       sim/gowin/build.sh

   It ends with the path `sim/build/gowin/proofchip.fs`.
2. **Unplug the camera ribbon** if a camera came in the kit. (This matters
   only from step 3 on, but get used to it: three of the LED pins are camera
   pins.) Put the board on a dry, non-metal surface. Connect it with USB-C.
3. Run:

       sim/gowin/board-run.sh

   It finds the board (`openFPGALoader -b tangnano4k --detect`), loads the
   bitstream into the FPGA's SRAM (lost at power-off; nothing is written to
   flash unless you add `--flash`) and prints what the LED should do.
   If it prints `NO BOARD` (exit 2), see the troubleshooting table.
4. Watch the small on-board LED (marked `LED` on the silkscreen; it is
   pin 10, the MODE pin):

   | What you see | Meaning |
   |---|---|
   | lit 0.6 s, dark 0.6 s, then **steady lit** | PASS (correct polarity) |
   | dark 0.6 s, lit 0.6 s, then **steady dark** | PASS, but the LED polarity is the other way round from what the design assumes (see below) |
   | short pulses (0.15 s on, 0.15 s off), a 1 s pause, repeating | FAIL: 1 pulse = fib, 2 = sort, 3 = primes, 4 = trap or bus error |
   | fast flicker (about 6 times a second) that never stops | the core is stuck |
   | nothing at all, ever | not loaded, or no clock: see section 6 |

   Press **KEY1** (one of the two buttons beside the USB-C socket; B1 shows it
   wired to pin 14, check the silkscreen for which one) to run the suite
   again: the lamp test starts over.

**Reading the polarity.** The on-board LED is **active high**: checked on the
bench, [m5b.md](m5b.md). `bench-run.sh` builds for that. A plain `build.sh`
keeps the RTL default, "low = lit" (`LED_ACTIVE_LOW=1`), and then shows the
inverted pattern below. Sipeed does not say which it is, which is why the
design was made readable either way. The first second after every load or KEY1 press is a lamp
test, lit then dark. If you see dark-then-lit followed by steady dark, the
polarity is the other way round. That still counts as PASS: a FAIL repeats, and
a PASS never does. Please note which one you saw. It is the one board fact the
design could not check (docs/gowin.md, F3). The external LEDs in step 3 are
wired by you, active high, so they have no such doubt.

## 2. Pins and where they are on the header

Source **B1**: Sipeed's pinout image `Tang_nano_4K_0813.jpg`, the one the
Tang Nano 4K wiki page shows under "Pinmap". It was read from
github.com/sipeed/sipeed_wiki at commit `e9eb4e2d8452`, at
`docs/hardware/zh/tang/Tang-Nano/assets/Tang_nano_4K_0813.jpg` (linked from
`docs/hardware/en/tang/Tang-Nano-4K/Nano-4K.md`, line 34). The image gives each
header hole's FPGA pin, bank and use, and the bank voltages: bank 0 and bank 1
are 3.3 V, bank 2 is 2.5 V and bank 3 is 1.8 V. Source **B2** is the same
page's note 4 and `nano_4k_hdmi_io.png`: the HDMI pins on the header (27 to 32,
34, 35) have 49.9 ohm pull-ups to HDMI 3.3 V.

**How positions are counted here.** Hold the board component side up, with the
USB-C socket pointing away from you, as in the Sipeed image. "L" is the left
header and "R" the right header. Positions are counted 1 to 22 from the USB-C
end. L1 is pin 15 (KEY2) and R1 is pin 14 (KEY1).

| Header | Name in B1 | FPGA pin, bank | Use here |
|---|---|---|---|
| L3 | GND | - | ground for the LEDs and the adapter |
| L4 | GND | - | second ground, the same net |
| R6 | 3V3 | - | 3.3 V supply, for a multimeter check only; connect nothing |
| R12 | IOT11B, FLASH_DO / MI | 47, bank 1 (3.3 V) | `UART_TX` -> adapter RX |
| R15 | IOT20A, DVP_PCLK | 41, bank 1 (3.3 V) | `LED_RUN`, yellow |
| R16 | IOT26B, PIXDATA9 | 40, bank 1 (3.3 V) | `LED_FAIL`, red |
| R17 | IOT26A, PIXDATA8 | 39, bank 1 (3.3 V) | `LED_PASS`, green |
| R18 | IOT7A/B, MODE/LED | 10, bank 1 | the on-board LED; connect nothing |

**UART_TX (pin 47) is on the header**, at R12, so it stays on pin 47. (Sipeed's
pinout calls pin 47 `IOT11B FLASH_DO`, MSPI column `MI`; apicula's schematic
symbol calls it `MSPI_DO`. Same pin, same function.) Ground is
only on the left header (L3, L4); the image shows no GND on the right header.

**Why pins 39, 40 and 41.** On this board no 3.3 V header pin is entirely
unused. B1 marks every 3.3 V header pin with a board function:

- Bank 0 (3.3 V): pins 3, 4, 6, 7 are JTAG (keep them free, or loading breaks);
  pins 1, 2, 8, 9 are the configuration flash (CLK, CS, WP/JTAGSEL, HOLD/DONE).
- Bank 1 (3.3 V): pins 48 and 47 are flash DI/DO (47 is already UART_TX),
  pin 10 is the on-board LED, pins 44 and 46 are the camera I2C (SCL, SDA),
  pins 39 to 43 are camera DVP signals (PIXDATA8, PIXDATA9, PCLK, HSYNC,
  VSYNC).
- Bank 2 is 2.5 V, not 3.3 V: the HDMI pins (with the 49.9 ohm pull-ups of B2)
  and pin 33 (DVP_XCLK). From 2.5 V through 330 ohm a green or yellow LED
  (about 2.0 to 2.2 V) gets well under 1 mA, so these pins are not suitable.
- Bank 3 is 1.8 V: keys, camera pixel data. Too low for any of these LEDs.

So the LEDs use camera pins, which are free **when the camera ribbon is
unplugged**. The camera drives the DVP data and clock lines, so with the camera
plugged in it would fight the LED outputs. Pins 39, 40 and 41 are chosen
because they sit together (R15 to R17), next to UART_TX (R12) and the on-board
LED (R18), and they avoid the camera I2C pins 44 and 46, which may have I2C
pull-ups on the board. The full Sipeed schematic (dl.sipeed.com) was outside
the allowed network and was not read, so any pull-up or series resistor on the
DVP lines is unknown. The LED test in step 3.4 below would show one.

**Current.** Each LED is pin -> 330 ohm -> LED -> GND, driven high at 3.3 V
(`IO_TYPE=LVCMOS33 DRIVE=8` in `rtl/gowin/tangnano4k.cst`):

| LED | typical forward voltage | current (3.3 V - Vf) / 330 ohm |
|---|---|---|
| red | 1.9 to 2.0 V | about 4.0 mA |
| yellow | 2.0 to 2.1 V | about 3.8 mA |
| green (standard) | 2.0 to 2.2 V | about 3.5 mA |
| green, if it is a bright "pure green" type | about 3.0 V | about 1 mA (dimmer, still visible) |

All are well below the 8 mA drive setting, which is the same setting apicula's
own example uses for the on-board LED (`DRIVE=8`). The three LEDs together draw
about 12 mA from bank 1.

**Pin 47 caveat.** Pin 47 is the flash's data output during configuration from
flash. It can glitch until the design drives it; `board-run.sh` ignores leading
0x00/0xFF bytes for that reason. The adapter's RX is an input, so nothing fights
the pin. Never connect the adapter's TX to the board.

## 3. Soldering the headers

1. Break the headers to 22 pins each if needed. Push them, long pins down,
   into the breadboard at the spacing of the board's two rows of holes (lay
   the board on loosely to find it). Lay the board on top, component side up.
   The breadboard holds the pins straight.
2. Iron at about 25 W (or 330 to 350 C), a clean, tinned tip. A small dab of
   flux on the pads helps.
3. For each joint: touch the tip to the pad and the pin together for about
   1 second, feed a little solder into the joint (not onto the tip), take the
   solder away, then the iron. 2 to 3 seconds per joint in total. A good joint
   is a small shiny cone. Solder one pin at each end first, check the board
   sits flat, then do the rest.
4. Let it cool. Unplug nothing yet. With the multimeter on continuity (beep),
   with the board **not powered**:
   - test each pair of neighbouring pins on both headers: no beep anywhere,
     except L3-L4 (both GND, so they beep);
   - test L3 (GND) against R6 (3V3) and L2 (5V): no beep (a short across the
     supply);
   - if anything beeps that should not, look for a solder bridge, heat it and
     drag it away with a clean tip.
5. Pull the board out of the breadboard, plug in USB-C again and repeat step 1:
   it must still pass. With the multimeter on DC volts, check R6 (3V3) to L3
   (GND): about 3.3 V.

## 4. Breadboard wiring: three LEDs

Put the board in the breadboard straddling the centre gap, so that each header
pin has its own row of free holes. **The camera ribbon must be unplugged**: pins
39, 40 and 41 are camera lines, and a connected camera drives them.

**First confirm the header positions on your board (nothing wired yet).** The
positions in section 2 come only from Sipeed's pinout drawing; no one has
checked them on a real board. The design itself can show them. Load it
(`sim/gowin/board-run.sh`), then with the multimeter on DC volts, black probe in
the L3 (GND) row, touch the red probe to the **breadboard row** of each pin (not
the pin itself, so the probe cannot slip across two pins):

| Row | Pin | After a PASS run | While you hold KEY1 |
|---|---|---|---|
| R12 | 47, `UART_TX` | about 3.3 V (UART idle is high) | about 3.3 V |
| R15 | 41, `LED_RUN` (yellow) | about 0 V | about 3.3 V |
| R16 | 40, `LED_FAIL` (red) | about 0 V | about 0 V |
| R17 | 39, `LED_PASS` (green) | about 3.3 V | about 0 V |

If any row reads differently, stop and do not wire that LED: the header
position differs from the drawing (or the run did not pass; check the on-board
LED). Please report what you measured. Then, for each LED:

| LED | from header | through | to LED anode (long leg) | LED cathode (short leg, flat side of the rim) |
|---|---|---|---|---|
| yellow, `LED_RUN` | R15, pin 41 | 330 ohm | yellow anode | GND rail |
| red, `LED_FAIL` | R16, pin 40 | 330 ohm | red anode | GND rail |
| green, `LED_PASS` | R17, pin 39 | 330 ohm | green anode | GND rail |
| GND rail | L3 (GND) | wire | - | - |

```
   Tang Nano 4K (component side up, USB-C pointing away from you)

          L (left)      USB-C       R (right)
   L1  15 KEY2  o    +---------+    o 14 KEY1     R1
   L2  5V       o    |         |    o 07 JTAG     R2
   L3  GND      o----+-----+   |    o 04 JTAG     R3
   L4  GND      o    |     |   |    o 03 JTAG     R4
   ...                     |        o 06 JTAG     R5
                           |        o 3V3         R6   (do not use)
                           |        ...
                           |        o 47 UART_TX  R12 ----------> FT232RL RXD
                           |        ...
                           |        o 41 LED_RUN  R15 --[330R]--|>|-- yellow --+
                           |        o 40 LED_FAIL R16 --[330R]--|>|-- red -----+
                           |        o 39 LED_PASS R17 --[330R]--|>|-- green ---+
                           |        o 10 (on-board LED, do not use)  R18      |
                           |                                                 |
   GND rail  ==============+=================================================+====
                           |
                           +---------------------------------------> FT232RL GND

   |>|  = LED: anode (long leg) on the resistor side, cathode (short leg,
          flat side) on the GND side.
   FT232RL: jumper on 3.3 V; its VCC/5V pin and its TXD stay unconnected.
```

Check before power-on: each resistor goes from the header row to the LED's long
leg; each short leg goes to the GND rail; the GND rail goes to L3. No wire
touches R6 (3V3) or L2 (5V).

**Test each LED by hand first (optional, 1 minute).** With USB-C connected,
take a jumper from R6 (3V3) to the free end of one 330 ohm resistor instead of
the header pin: the LED must light. If it does not, the LED is backwards (turn
it round) or broken. Remove the jumper afterwards. Do not connect 3V3 to a
header pin.

Then run `sim/gowin/board-run.sh` again. Yellow lights from the moment the
design comes out of reset until the suite ends (well under a second, so a
short flash). Then exactly one of green or red stays on steadily. Pressing KEY1
turns green/red off and yellow on for as long as the key is held, then runs the
suite again.

## 5. FT232RL adapter: the text report

1. **Set the adapter's jumper to 3.3 V before connecting anything.** At 5 V
   its pins swing to 5 V, which the FPGA's 3.3 V bank must not see.
2. With the board unplugged, connect only two wires:

   | FT232RL pin | Tang Nano 4K |
   |---|---|
   | GND | L3 or L4 (GND), or the breadboard GND rail |
   | RXD | R12 (pin 47, `UART_TX`) |
   | TXD | nothing |
   | VCC / 5V / 3V3 | nothing: the board is powered by its own USB-C |
   | DTR, CTS, ... | nothing |

3. Plug in the adapter's USB cable, then the board's USB-C. Find the adapter:

       ls /dev/cu.usbserial-*

4. Either let the script load the board and check the text for you:

       sim/gowin/board-run.sh --uart /dev/cu.usbserial-XXXX

   (a `/dev/tty.usbserial-XXXX` name works too: the script switches to the
   `cu.` twin, which does not wait for a carrier-detect signal), or watch it
   yourself in a second terminal:

       screen /dev/cu.usbserial-XXXX 115200

   (quit screen with Ctrl-A then K, then y), and press KEY1 to print the report
   again. The UART is 115200 baud, 8 data bits, no parity, 1 stop bit; the
   design sends at 115,385 baud, 0.16 % fast, which is well within tolerance.

## 6. Expected output and troubleshooting

`sim/gowin/board-run.sh --uart /dev/cu.usbserial-XXXX` on a working board
should end with:

```
board-run: loaded.
...
board-run: reading /dev/cu.usbserial-XXXX for 5 s
board-run: capture saved in sim/build/gowin/board-uart.txt
board-run: UART PASS: the text equals the expected report (185 bytes)
```

possibly with a `note: ignored N leading 0x00/0xff byte(s)` line before the
PASS. The text on the screen (and in `sim/build/gowin/board-uart.txt`) is:

```
fib a0=359945
sort swaps=32
sort out=1 3 7 14 19 25 33 42 56 61 88 99
primes count=25
primes out=2 3 5 7 11 13 17 19 23 29 31 37 41 43 47 53 59 61 67 71 73 79 83 89 97
suite PASS
```

Exit status: 0 = loaded and (with `--uart`) the text matched; 1 = usage error,
missing tool or bitstream, failed load, or wrong device; 2 = no board found;
3 = the UART text differs (the script prints the expected and the received
text).

| Symptom | Likely cause | What to do |
|---|---|---|
| `NO BOARD` (exit 2) | cable is charge-only, or not plugged in | use a USB-C data cable; try another port; `openFPGALoader --detect` alone |
| `not with the GW1NSR-4C IDCODE` | another JTAG device answered | unplug other FPGA boards |
| load fails part way | bad USB connection, or the pins of the JTAG header (R2 to R5) shorted after soldering | recheck step 3.4 |
| on-board LED never changes | not loaded, or no clock | rerun board-run.sh and read its output |
| on-board LED: dark, lit, steady dark | polarity opposite to the design's assumption | that is a PASS; please report it (section 1) |
| on-board LED: repeating pulses | a program failed (count the pulses) | the UART text says which line differs |
| an external LED never lights | LED backwards, wrong row, resistor in the wrong row | test it from 3V3 as in section 4; short leg to GND |
| no external LED ever lights | GND rail not connected to L3/L4 | check the GND wire |
| yellow stays on, no green or red | the suite never finished (stuck core), or the camera is plugged in | unplug the camera; press KEY1 |
| LEDs glow faintly or flicker randomly | camera plugged in (it drives pins 39 to 41) | unplug the camera ribbon |
| screen shows nothing | adapter RX not on R12, GND not shared, or wrong device | check the two wires; press KEY1 to resend |
| screen shows garbage | wrong baud rate, or adapter at 5 V logic levels | 115200 8N1; jumper on 3.3 V |
| `UART FAIL`, first bytes odd | configuration glitch on pin 47 (other than 0x00/0xFF) | press KEY1 with `screen` open; report the capture file |
| `screen` waits with a blank window before anything | `/dev/tty.*` waiting for carrier detect | use `/dev/cu.*` |
| board gets warm | a short | unplug at once; repeat the checks of step 3.4 |

## 7. What was checked, and what was not

Checked, in simulation only (`sim/gowin/run-gatesim.sh`, docs/gowin.md 11.4):
the testbench `sim/gowin/tb_gowin.v` drives only the board pins. For every run
it checks that the three external LEDs show `run/fail/pass = 100` (yellow only)
in reset and at the first character of the text, and then end as green only
(PASS) or red only (break2 and trap variants). Yellow must fall exactly once,
the result LED must rise exactly once, and green and red must never be on
together, both after power-on and after a KEY1 re-run. This is done on the RTL,
the synthesised netlist and the routed netlist, as for the on-board LED. The
negative runs with a wrong expected LED code (`+want_code`) must fail.

Two extra negative checks of the external-LED checks themselves (RTL, run by
hand, logs under `sim/build/bench/neg/`): a top whose green LED follows `fault`
instead of `done` (suite firmware), and a top whose yellow LED ignores `fault`
(trap firmware). The testbench rejected both, with `FAIL EXT run 1/2:
run/fail/pass = 000, want 001` and `= 110, want 010`.

Build with the three LEDs (`sim/gowin/build.sh`, 2026-12-23): exit 0, routed
Fmax 36.54 MHz against the 27 MHz clock (nextpnr timing model, seed 1),
7 of 124 IOBs, LUT4 60 %; `proofchip.fs` sha256 `2da6b9f0ab97c0f1...`. The
`proofchip_core` module in the synthesised netlist is byte-identical to the
one in the build before the LEDs were added (same sha256 of its Verilog text),
so the core proof (P1) is not affected by this change.

Checked on the real board (24 Dec 2026, [m5b.md](m5b.md)): step 1, the SRAM
load, the on-board LED and its polarity (active high), and that the BL702 has
no UART to the FPGA.

Not checked: the external LEDs and the UART on the board, the LED
colours' real forward voltages, whether the camera DVP lines have pull-ups or
series resistors, the header positions against the real board (they
come from the B1 bitmap only; the independent review could not check them
either; section 4 gives a multimeter check), and the `/dev/tty.*` to `/dev/cu.*` switch in
`board-run.sh` (no such device here; the `--uart` path itself is tested with a
pseudo-terminal by `sim/gowin/test-board-run.sh`).

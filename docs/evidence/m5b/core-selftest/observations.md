# What was seen on the board
- Build: LED_ACTIVE_LOW=0 (bitstream sha256 e0ebb3f6...), otherwise identical. SRAM load: DONE, CRC check: Success.
- On-board LED (user report): lamp test, then steady ON = PASS.
- Confirms docs/gowin.md F3: the on-board LED (pin 10) is active HIGH.
- Proven-and-run so far: fib, sort, primes in C on the routed design on a real GW1NSR-4C, all three correct (LED only; UART byte check pending).
- Media: IMG_5297.HEIC / photo-pass.jpg (LED steady on, PASS), IMG_5298.MOV (9 s: KEY1 press, lamp test, steady on).
- F6 (BL702 USB-UART to the FPGA): tested 2026-12-24. Board shows two ports, /dev/cu.usbserial-21200 (channel A = JTAG; opening it as serial breaks loading) and -21201 (channel B).
  UART_TX built on pin 35 and on pin 34 (third-party note: R11/R12 bridges to pins 34/35), listened on 21201 for 4 s each: 0 bytes both times.
  So on this board channel B is not wired to the FPGA; the UART text needs the external FT232RL on pin 47 (header R12).

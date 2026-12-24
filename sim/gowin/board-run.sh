#!/usr/bin/env bash
# Load the proofchip bitstream into a Sipeed Tang Nano 4K and check the result.
# See docs/gowin.md sections 6 and 11.3.
#
# usage: sim/gowin/board-run.sh [options]
#   --fs FILE            bitstream (default sim/build/gowin/proofchip.fs, from build.sh)
#   --flash              write the SPI flash instead of SRAM (persists; opt-in only)
#   --uart DEVICE        also read the UART report on DEVICE (for example
#                        /dev/cu.usbserial-XXXX: an external 3.3 V USB-serial
#                        adapter such as the FT232RL on pin 47, docs/bench.md,
#                        or the BL702's second channel if it turns out to be
#                        wired to the FPGA) and compare it with the expected
#                        text. On macOS a /dev/tty.* name is replaced by its
#                        /dev/cu.* twin: tty.* is the dial-in device, whose
#                        open() may wait for the DCD line, which nothing
#                        drives here; cu.* never waits.
#   --seconds N          how long to read the UART after loading (default 5)
#   --check-capture FILE only compare FILE (a saved UART capture) with the
#                        expected text; no board needed
#   -h, --help
#
# Steps: detect the board (openFPGALoader -b tangnano4k --detect, expects the
# GW1NSR-4C IDCODE 0x0100981b), load the bitstream to SRAM (default) or flash,
# then compare the UART text if --uart is given, and print what the LED should
# do.
#
# Exit status:
#   0  loaded; UART text matched (with --uart), or read the LED (without)
#   1  usage error, missing tool or bitstream, load failed (including a
#      FAIL line with exit 0), wrong device,
#      or detection failed for a reason other than "device not found"
#   2  no board found: openFPGALoader reports "device not found" (today's state)
#   3  UART text did not match the expected text
set -euo pipefail
cd "$(dirname "$0")/../.."

fs=sim/build/gowin/proofchip.fs
flash=0
uart=
seconds=5
capture_only=

usage() { sed -n '2,/^set -euo/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'; }
die() { echo "board-run: error: $*" >&2; exit 1; }

while [ $# -gt 0 ]; do
    case "$1" in
        --fs)            [ $# -ge 2 ] || die "--fs needs a file"; fs=$2; shift 2 ;;
        --flash)         flash=1; shift ;;
        --uart)          [ $# -ge 2 ] || die "--uart needs a device"; uart=$2; shift 2 ;;
        --seconds)       [ $# -ge 2 ] || die "--seconds needs a number"; seconds=$2; shift 2 ;;
        --check-capture) [ $# -ge 2 ] || die "--check-capture needs a file"; capture_only=$2; shift 2 ;;
        -h|--help)       usage; exit 0 ;;
        *)               usage >&2; exit 1 ;;
    esac
done
case "$seconds" in ''|*[!0-9]*) die "--seconds must be a whole number" ;; esac

# Expected UART text: M2's report text for fib, sort and primes (docs/fpga.md
# section 8.2), then the suite summary. Each line ends with CR LF. This copy is
# kept here on purpose; it does not come from the firmware.
expected_text() {
    printf 'fib a0=359945\r\n'
    printf 'sort swaps=32\r\n'
    printf 'sort out=1 3 7 14 19 25 33 42 56 61 88 99\r\n'
    printf 'primes count=25\r\n'
    printf 'primes out=2 3 5 7 11 13 17 19 23 29 31 37 41 43 47 53 59 61 67 71 73 79 83 89 97\r\n'
    printf 'suite PASS\r\n'
}

led_instructions() {
    cat <<'EOF'
What the LED (pin 10) should do now (T = 2^22 cycles = 155 ms at 27 MHz):
  1. Lamp test: lit for 0.62 s, then dark for 0.62 s.
  2. PASS: steady lit from then on. The suite finishes long before the lamp
     test ends, so the fast flicker of the running phase is normally not seen.
  FAIL n: n short pulses (lit 155 ms, dark 155 ms), then dark about 1.1 s,
     repeated:  1 = fib  2 = sort  3 = primes  4 = trap or bus error.
  A flicker (toggling every 78 ms) that never stops means the core is stuck.
The on-board LED is active high (docs/gowin.md F3, confirmed on the bench).
Build with LED_ACTIVE_LOW=0 (bench-run.sh does). A build with the RTL default
LED_ACTIVE_LOW=1 shows the pattern inverted: dark 0.62 s, lit 0.62 s, then
steady dark for PASS. FAIL still repeats, so the two cannot be confused.
Press KEY1 to run the suite again; the lamp test restarts.

External LEDs on the header, if wired (docs/bench.md; camera unplugged):
  yellow (pin 41) on from reset until the suite ends, then steady:
    green (pin 39) = PASS        red (pin 40) = FAIL (any program, or a trap)
  The suite takes well under a second, so yellow is only a short flash.
  Yellow staying on means the core never finished. A dark LED that should be
  lit is usually an LED in backwards (short leg, flat side goes to GND).
EOF
}

# compare_capture FILE: exit status 0 if FILE holds the expected text.
# Bytes 0x00 or 0xff before the first character are reported and ignored:
# pin 47 is an MSPI pin during configuration and may glitch before the design
# drives it. Nothing else is tolerated: no extra, missing or changed byte.
compare_capture() {
    local cap=$1 want got lead
    want=$(mktemp); got=$(mktemp)
    expected_text > "$want"
    lead=$(LC_ALL=C od -An -v -tx1 "$cap" | tr -s ' \n' '\n\n' | sed '/^$/d' |
           awk '$1 == "00" || $1 == "ff" { n++; next } { exit } END { print n + 0 }')
    tail -c +"$((lead + 1))" "$cap" > "$got"
    if [ "$lead" -gt 0 ]; then
        echo "board-run: note: ignored $lead leading 0x00/0xff byte(s) (configuration glitch on pin 47)"
    fi
    if cmp -s "$want" "$got"; then
        echo "board-run: UART PASS: the text equals the expected report ($(wc -c < "$want" | tr -d ' ') bytes)"
        rm -f "$want" "$got"
        return 0
    fi
    echo "board-run: UART FAIL: the text differs from the expected report"
    echo "--- expected"
    LC_ALL=C cat -v "$want"
    echo "--- received ($(wc -c < "$got" | tr -d ' ') bytes)"
    LC_ALL=C cat -v "$got"
    echo "---"
    rm -f "$want" "$got"
    return 1
}

if [ -n "$capture_only" ]; then
    [ -f "$capture_only" ] || die "capture file $capture_only not found"
    if compare_capture "$capture_only"; then exit 0; else exit 3; fi
fi

command -v openFPGALoader >/dev/null ||
    die "openFPGALoader not found (Homebrew: brew install openfpgaloader)"
[ -s "$fs" ] || die "bitstream $fs not found or empty; run sim/gowin/build.sh first"
# macOS: /dev/tty.X may block in open() until DCD; /dev/cu.X does not.
case "$uart" in
    /dev/tty.*)
        if [ -c "/dev/cu.${uart#/dev/tty.}" ]; then
            echo "board-run: note: using /dev/cu.${uart#/dev/tty.} instead of $uart (tty.* may wait for DCD)"
            uart=/dev/cu.${uart#/dev/tty.}
        fi ;;
esac
if [ -n "$uart" ] && [ ! -c "$uart" ]; then
    die "UART device $uart does not exist (list them with: ls /dev/cu.* /dev/ttyUSB* /dev/ttyACM*)"
fi

# ---------------------------------------------------------------------------
# 1. Detect
# ---------------------------------------------------------------------------
echo "board-run: detecting a Tang Nano 4K (openFPGALoader -b tangnano4k --detect)"
detect_log=$(mktemp)
set +e
openFPGALoader -b tangnano4k --detect > "$detect_log" 2>&1
detect_status=$?
set -e
if [ "$detect_status" -ne 0 ] || ! grep -qi "idcode" "$detect_log"; then
    sed 's/^/  openFPGALoader: /' "$detect_log" >&2
    # Only libftdi's "device not found" (-3), or no JTAG device at all, means
    # that nothing is plugged in. Anything else (a USB permission error, a
    # crash) is a different problem and must not look like "no board".
    if grep -qiE "device not found|no device found|no USB devices" "$detect_log"; then
        rm -f "$detect_log"
        cat >&2 <<'EOT'
board-run: NO BOARD: no Tang Nano 4K was found on USB.
  Connect the board with its USB-C cable and run this again. Nothing was loaded.
EOT
        exit 2
    fi
    rm -f "$detect_log"
    die "detection failed (openFPGALoader exit $detect_status, output above), but not with
  \"device not found\": a board may be present but not usable (on Linux: USB
  permissions or a udev rule for the BL702, which presents itself as an FT2232).
  Nothing was loaded"
fi
if ! grep -qi "0x0*100981b" "$detect_log"; then
    sed 's/^/  openFPGALoader: /' "$detect_log" >&2
    rm -f "$detect_log"
    die "a JTAG device answered, but not with the GW1NSR-4C IDCODE 0x0100981b; not loading"
fi
sed 's/^/  /' "$detect_log"
rm -f "$detect_log"

# ---------------------------------------------------------------------------
# 2. Start reading the UART before loading: the suite prints within a second.
# ---------------------------------------------------------------------------
capture=
reader=
cleanup() {
    if [ -n "$reader" ]; then kill "$reader" 2>/dev/null || true; fi
}
trap cleanup EXIT
if [ -n "$uart" ]; then
    mkdir -p sim/build/gowin
    capture=sim/build/gowin/board-uart.txt
    : > "$capture"
    # 115200 8N1, raw; the design sends at 115,385 baud (0.16 % fast).
    # stty and cat share one open file descriptor (stdin): macOS resets a
    # serial port's settings when its last descriptor closes, so a separate
    # `stty -f DEV` before `cat DEV` would be lost.
    (
        stty 115200 cs8 -cstopb -parenb -crtscts clocal raw -echo ||
            { echo "board-run: error: cannot configure $uart" >&2; exit 1; }
        exec cat
    ) < "$uart" > "$capture" &
    reader=$!
    sleep 0.5
    kill -0 "$reader" 2>/dev/null || die "cannot open or configure $uart"
fi

# ---------------------------------------------------------------------------
# 3. Load
# ---------------------------------------------------------------------------
# openFPGALoader 1.2.0 can print "FAIL" (configuration rejected: a bad USB
# cable gave status 0x80fa00fa on the bench, docs/bench.md) and still exit 0.
# So its exit status is not enough: the log must hold no FAIL line, and an
# SRAM load must end with DONE and a good CRC.
load_log=$(mktemp)
if [ "$flash" = 1 ]; then
    echo "board-run: writing $fs to the SPI FLASH (--flash given; this persists)"
    mode=--write-flash
else
    echo "board-run: loading $fs to SRAM (lost at power-off; use --flash to keep it)"
    mode=--write-sram
fi
set +e
openFPGALoader -b tangnano4k "$mode" "$fs" 2>&1 | tee "$load_log"
load_status=${PIPESTATUS[0]}
set -e
if [ "$load_status" -ne 0 ]; then
    rm -f "$load_log"
    if [ "$flash" = 1 ]; then die "openFPGALoader failed to write the flash (exit $load_status)"; fi
    die "openFPGALoader failed to load the SRAM (exit $load_status)"
fi
if grep -qE "(^|[^A-Za-z])FAIL([^A-Za-z]|$)" "$load_log"; then
    rm -f "$load_log"
    die "openFPGALoader printed FAIL (exit status was 0): the FPGA rejected the
  configuration. On the bench this was a charge-only or worn USB cable; try a
  short data cable"
fi
if [ "$flash" = 0 ] && ! { grep -q "DONE" "$load_log" && grep -q "CRC check: Success" "$load_log"; }; then
    rm -f "$load_log"
    die "openFPGALoader did not report DONE and \"CRC check: Success\"; the load is not trusted"
fi
rm -f "$load_log"
echo "board-run: loaded (DONE, CRC check: Success)."
echo
led_instructions
echo

# ---------------------------------------------------------------------------
# 4. UART
# ---------------------------------------------------------------------------
if [ -z "$uart" ]; then
    echo "board-run: no --uart given, so the result is the LED above. For the text"
    echo "  report, connect a 3.3 V USB-serial adapter's RX to pin 47 and GND to GND"
    echo "  (check the header position on the Sipeed pinout first, docs/gowin.md F7),"
    echo "  then run with --uart DEVICE."
    exit 0
fi
echo "board-run: reading $uart for $seconds s"
sleep "$seconds"
kill "$reader" 2>/dev/null || true
wait "$reader" 2>/dev/null || true
reader=
echo "board-run: capture saved in $capture"
if compare_capture "$capture"; then exit 0; else exit 3; fi

#!/usr/bin/env bash
# One command for the Tang Nano 4K bench session (docs/bench.md).
# Builds the bitstream if it is missing, detects the board, loads it to SRAM
# (never flash), optionally reads the UART, and saves everything as evidence
# in sim/build/bench-evidence/<timestamp>/ for docs/bench.md and the M5b PR.
#
# usage: sim/gowin/bench-run.sh [--uart DEVICE] [--seconds N] [--rebuild]
#   --uart DEVICE   the FT232RL, for example /dev/cu.usbserial-A10KXXXX
#                   (with no --uart, it lists the serial devices it sees)
#   --rebuild       run sim/gowin/build.sh first even if a bitstream exists
# Passes UART_PIN and LED_ACTIVE_LOW (default 0 here: active high) to build.sh.
# Exit status: that of board-run.sh (0 ok, 1 error, 2 no board, 3 UART differs).
set -uo pipefail
cd "$(dirname "$0")/../.."

uart=; seconds=5; rebuild=0
while [ $# -gt 0 ]; do
    case "$1" in
        --uart) uart=$2; shift 2 ;;
        --seconds) seconds=$2; shift 2 ;;
        --rebuild) rebuild=1; shift ;;
        -h|--help) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "bench-run: unknown option $1" >&2; exit 1 ;;
    esac
done

# The Tang Nano 4K's LED is active high (docs/gowin.md F3), so bench builds
# use LED_ACTIVE_LOW=0 unless the caller says otherwise. A bitstream built
# with another polarity or UART pin is rebuilt.
export LED_ACTIVE_LOW=${LED_ACTIVE_LOW:-0}
want_line="UART_TX pin ${UART_PIN:-47}, LED_ACTIVE_LOW $LED_ACTIVE_LOW"
mkdir -p sim/build/gowin
fs=sim/build/gowin/proofchip.fs
grep -qx "$want_line" sim/build/gowin/report.txt 2>/dev/null || rebuild=1
if [ "$rebuild" = 1 ] || [ ! -s "$fs" ]; then
    echo "bench-run: building the bitstream (about a minute)"
    sim/gowin/build.sh --no-variants > sim/build/bench-run-build.log 2>&1 ||
        { tail -20 sim/build/bench-run-build.log; echo "bench-run: build failed" >&2; exit 1; }
fi

ev=sim/build/bench-evidence/$(date +%Y%m%d-%H%M%S)
mkdir -p "$ev"
{
    echo "date: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "commit: $(git rev-parse --short HEAD)$(git diff --quiet || echo ' (dirty)')"
    echo "host: $(uname -sm)"
    echo "openFPGALoader: $(openFPGALoader --Version 2>&1 | head -n 1)"
    echo "bitstream sha256: $(shasum -a 256 "$fs" | cut -d' ' -f1)"
    sed -n '/^UART_TX pin/p' sim/build/gowin/report.txt 2>/dev/null
} > "$ev/session.txt"
cp sim/build/gowin/report.txt "$ev/" 2>/dev/null || true

echo "bench-run: serial devices now: $(ls /dev/cu.usbserial* /dev/cu.usbmodem* 2>/dev/null | tr '\n' ' ')"
args=(--fs "$fs" --seconds "$seconds")
[ -n "$uart" ] && args+=(--uart "$uart")
sim/gowin/board-run.sh "${args[@]}" 2>&1 | tee "$ev/board-run.log"
rc=${PIPESTATUS[0]}
[ -f sim/build/gowin/board-uart.txt ] && [ -n "$uart" ] && cp sim/build/gowin/board-uart.txt "$ev/uart.txt"
echo "exit: $rc" >> "$ev/session.txt"
cat > "$ev/observations.md" <<'OBS'
# What was seen on the board (fill in)
- On-board LED after loading (lamp test, then steady lit / steady dark / pulses / flicker):
- External LEDs (yellow flash, then green / red / none):
- Photo / video files:
OBS
echo "bench-run: evidence saved in $ev (exit $rc)"
exit "$rc"

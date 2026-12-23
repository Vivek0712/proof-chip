#!/usr/bin/env bash
# Runs the rvcc batches on a Tang Nano 4K, one SRAM load each (never flash),
# then neg-rom, which must show FAIL 1. Film the on-board LED throughout:
#   each batch: lit 0.6 s, dark 0.6 s, then steady lit = every image passed
#   neg-rom:    lamp test, then 1 short pulse + pause, repeated = FAIL 1
# usage: sim/gowin/rvcc/board-rvcc.sh [--pause SECONDS] [TAG...]
# Saves the loader logs in sim/build/bench-evidence/rvcc-<timestamp>/.
# Exit 0 only if every load reports DONE and a good CRC.
set -uo pipefail
cd "$(dirname "$0")/../../.."
out=sim/build/gowin-rvcc
pause=6
[ "${1:-}" = "--pause" ] && { pause=$2; shift 2; }
tags=("$@")
[ ${#tags[@]} -gt 0 ] || tags=($(cat "$out/batches") neg-rom)
ev=sim/build/bench-evidence/rvcc-$(date +%Y%m%d-%H%M%S)
mkdir -p "$ev"
ok=1
for t in "${tags[@]}"; do
    [ -s "$out/$t.fs" ] || { echo "board-rvcc: $out/$t.fs missing; run build-rvcc.sh" >&2; exit 1; }
    want="PASS (lamp test, then steady lit)"; [ "$t" = neg-rom ] && want="FAIL 1 (one pulse, pause, repeated)"
    echo "board-rvcc: loading $t ($(cat "$out/$t.n") images) - expect $want"
    openFPGALoader -b tangnano4k --write-sram "$out/$t.fs" > "$ev/$t.load.log" 2>&1
    if grep -q "^DONE" "$ev/$t.load.log" && grep -q "CRC check: Success" "$ev/$t.load.log"; then
        echo "  loaded: DONE, CRC check: Success at $(date +%H:%M:%S)"
    else
        echo "  LOAD FAILED (see $ev/$t.load.log)"; ok=0
    fi
    echo "$t $(date +%H:%M:%S) $(shasum -a 256 "$out/$t.fs" | cut -c1-16) want=$want" >> "$ev/sequence.txt"
    sleep "$pause"
done
echo "board-rvcc: evidence in $ev"
[ "$ok" = 1 ]

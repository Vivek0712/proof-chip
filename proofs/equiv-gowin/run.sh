#!/usr/bin/env bash
# M5 circuit proofs for the Gowin flow (docs/gowin.md sections 7 and 11.2).
#
#   P1   rtl/proofchip_core.v == proofchip_core in the synthesis JSON that nextpnr
#        places (sim/build/gowin/proofchip.json): unbounded 2-induction + cover,
#        and 13 broken netlists each rejected with a counterexample from reset.
#   P1s  the same for a standalone synth_gowin -nolutram of the core.
#   P2   routed netlist (proofchip.pnr.json) == synthesis netlist, whole board:
#        flip-flops and block RAMs matched 1:1, logic proven equal by SAT, plus 4
#        broken routed netlists each rejected.
#
# Needs sim/gowin/build.sh to have run (it does not rebuild). Prints one line per
# item and a summary; exit 0 only if every item passes.
# Usage: proofs/equiv-gowin/run.sh     Environment: SOLVER (bitwuzla), JOBS (6)
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
HERE="$ROOT/proofs/equiv-gowin"
LOG="$ROOT/sim/build/equiv-gowin"
mkdir -p "$LOG"
for t in yosys sby python3 "${SOLVER:-bitwuzla}"; do
  command -v "$t" >/dev/null || { echo "equiv-gowin: FAIL: $t not found"; exit 1; }
done
[ -s "$ROOT/sim/build/gowin/proofchip.json" ] || { echo "equiv-gowin: FAIL: run sim/gowin/build.sh first"; exit 1; }

bad=0
item() {   # item NAME LOGFILE COMMAND...
  local name=$1 log=$2; shift 2
  if "$@" > "$log" 2>&1; then rc=0; else rc=1; bad=1; fi
  grep -E "^(equivalence|cover|broken|structure|cut:|routed =)" "$log" | sed "s/^/$name  /"
  echo "$name  => $([ $rc = 0 ] && echo PASS || echo "FAIL (log: $log)")"
}

item P1  "$LOG/p1-placed.log" "$HERE/equiv-core.sh" --netlist "$ROOT/sim/build/gowin/proofchip.json" \
           --negative --out "$LOG/placed"
item P1s "$LOG/p1-standalone.log" "$HERE/equiv-core.sh" --negative --out "$LOG/standalone"
item P2  "$LOG/p2-routed.log" "$HERE/routed-equiv.sh" --negative

if [ "$bad" = 0 ]; then echo "equiv-gowin: PASS"; else echo "equiv-gowin: FAIL"; exit 1; fi

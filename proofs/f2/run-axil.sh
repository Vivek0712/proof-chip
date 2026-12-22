#!/usr/bin/env bash
# Checks the AXI4-Lite slave rtl/f2/f2_axil_slave.v with SBY.
# What the results mean, and what they do not cover: docs/f2.md, "Formal checks of the AXI slave".
#
# Usage: proofs/f2/run-axil.sh [--negative]
#   --negative   also check that deliberately broken copies of the slave are rejected
# Environment: RTL (default rtl/f2/f2_axil_slave.v), OUT (default sim/build/f2axil/run),
#              JOBS (default 8), DEPTH (default 25, for bmc and cover), LIMIT (seconds, default 300)
# Exit 0 only if everything gives the expected result.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
RTL="${RTL:-$ROOT/rtl/f2/f2_axil_slave.v}"
OUT="${OUT:-$ROOT/sim/build/f2axil/run}"
JOBS="${JOBS:-8}"; DEPTH="${DEPTH:-25}"; LIMIT="${LIMIT:-300}"
NEGATIVE=0
case "${1:-}" in "") ;; --negative) NEGATIVE=1 ;; *) sed -n '2,10p' "$0"; exit 2 ;; esac
[ -f "$RTL" ] || { echo "error: no slave at $RTL" >&2; exit 2; }
mkdir -p "$OUT"; rm -f "$OUT"/*.result

run_sby() {   # run_sby NAME SLAVE.v MODE ENGINE...   -> writes OUT/NAME.result
  local name="$1" slave="$2" mode="$3"; shift 3
  cat > "$OUT/$name.sby" <<END
[options]
mode $mode
depth $DEPTH
timeout $LIMIT
[engines]
$*
[script]
read_verilog slave.v
read_verilog -sv -formal axil_props.sv
prep -flatten -top axil_props
[files]
slave.v $slave
axil_props.sv $HERE/axil_props.sv
END
  sby -f -d "$OUT/$name" "$OUT/$name.sby" > "$OUT/$name.out" 2>&1 || true
  cut -d' ' -f1 "$OUT/$name/status" > "$OUT/$name.result" 2>/dev/null || echo ERROR > "$OUT/$name.result"
}

# No output may depend on an input within the same cycle. Structural: walk back from every
# output through combinational cells only; no input may be in that cone.
comb_check() {   # comb_check NAME SLAVE.v
  yosys -q -p "read_verilog $2; hierarchy -check -top f2_axil_slave; proc; flatten; opt_clean
    select -assert-none t:\$*latch* t:\$mem*
    select -set cone o:* %ci*:-\$dff,\$dffe,\$sdff,\$sdffe,\$sdffce,\$adff,\$adffe,\$aldff,\$aldffe,\$dffsr
    select -assert-min 1 @cone
    select -assert-none @cone i:* %i" > "$OUT/$1.out" 2>&1 && echo PASS > "$OUT/$1.result" || echo FAIL > "$OUT/$1.result"
}

echo "RTL    $(shasum -a 256 "$RTL")"
echo "tools  $(yosys -V | cut -d'(' -f1), $(sby --version), $(bitwuzla --version)"

comb_check comb "$RTL"
MUTATIONS=""
[ "$NEGATIVE" = 0 ] || MUTATIONS="$(python3 "$HERE/break_slave.py" --list)"
run_sby prove "$RTL" prove abc pdr &
run_sby bmc   "$RTL" bmc smtbmc bitwuzla &
run_sby cover "$RTL" cover smtbmc bitwuzla &
for m in $MUTATIONS; do
  while [ "$(jobs -rp | wc -l)" -ge "$JOBS" ]; do sleep 0.2; done
  python3 "$HERE/break_slave.py" "$m" "$RTL" > "$OUT/neg_$m.v"
  if [ "$m" = comb_path ]; then comb_check "neg_$m" "$OUT/neg_$m.v"; continue; fi
  run_sby "neg_$m" "$OUT/neg_$m.v" bmc smtbmc bitwuzla &
done
wait

bad=0
report() {   # report NAME EXPECTED TEXT
  local r; r=$(cat "$OUT/$1.result" 2>/dev/null || echo MISSING)
  echo "$3: $r"; [ "$r" = "$2" ] || bad=1
}
report comb  PASS "no combinational path from an input to an output"
report prove PASS "all assertions, unbounded (abc pdr)"
report bmc   PASS "all assertions, first $DEPTH cycles (Bitwuzla)"
report cover PASS "every cover case reached (not vacuous)"
for m in $MUTATIONS; do
  report "neg_$m" FAIL "broken copy $m (FAIL expected)"
  [ "$m" = comb_path ] || echo "    first caught by: $(grep -ohE 'failed assertion [a-z_.]+' "$OUT/neg_$m.out" | sed 's/.*\.//' | sort -u | tr '\n' ' ')"
done
[ "$bad" = 0 ] || { echo "axil: NOT OK, see the .out files in $OUT" >&2; exit 1; }
echo "axil: PASS"

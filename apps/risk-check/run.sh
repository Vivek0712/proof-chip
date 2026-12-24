#!/usr/bin/env bash
# Pre-trade risk check: the proof, the reachability check, the planted bugs, and the
# random tests, in one run. Needs yosys, sby, bitwuzla and iverilog. Exits non-zero
# unless the proof passes, every cover is reached, every planted bug fails a spec rule
# (bounded model check, depth 6, without the helper invariant),
# and the random tests pass on the correct design.
set -u
cd "$(dirname "$0")"
OUT=${RISK_OUT:-build}; rm -rf "$OUT"; mkdir -p "$OUT"
BUGS="BUG_WRAP32 BUG_QTY_OFF_BY_ONE BUG_BAND_LOW_ONLY BUG_NO_ADD BUG_CREDIT_STRICT"
ok=1
mk() { # mk NAME MODE DEPTH DESIGN_DEFINES SPEC_DEFINES
    cat > "$OUT/$1.sby" <<SBY
[options]
mode $2
depth $3
[engines]
smtbmc bitwuzla
[script]
read -formal $4 risk_check.v
read -formal $5 spec.sv
prep -top spec
[files]
$PWD/rtl/risk_check.v
$PWD/formal/spec.sv
SBY
}
status() { grep -q "DONE (PASS" "$OUT/$1/logfile.txt" && echo PASS || echo FAIL; }

mk prove prove 4 "" ""; (cd "$OUT" && sby -f prove.sby >/dev/null 2>&1)
p=$(status prove); echo "proof (k-induction, no depth limit): $p"; [ "$p" = PASS ] || ok=0
mk cover cover 8 "" ""; (cd "$OUT" && sby -f cover.sby >/dev/null 2>&1)
c=$(status cover); n=$(grep -c "Reached cover" "$OUT/cover/logfile.txt"); echo "cover: $c ($n of 5 reached)"; [ "$c" = PASS ] && [ "$n" = 5 ] || ok=0

for b in $BUGS; do
    mk "neg_$b" bmc 6 "-D$b" "-DNO_STRENGTHEN"; (cd "$OUT" && sby -f "neg_$b.sby" >/dev/null 2>&1)
    line=$(grep -m1 "Assert failed in spec" "$OUT/neg_$b/logfile.txt" | sed 's/.*spec.sv:\([0-9]*\).*/\1/')
    if grep -q "DONE (FAIL" "$OUT/neg_$b/logfile.txt" && [ -n "$line" ]; then
        rule=$(sed -n "$((line-6)),$((line-1))p" formal/spec.sv | grep -o "S[0-9]" | tail -1)
        echo "planted $b: rejected by the spec in bounded checking (spec.sv line $line${rule:+, rule $rule})"
    else echo "planted $b: NOT rejected"; ok=0; fi
done

for b in NONE $BUGS; do
    d=""; [ "$b" != NONE ] && d="-D$b"
    iverilog -g2005 $d -o "$OUT/tb_$b" rtl/risk_check.v tb/tb_random.v && r=$(vvp -n "$OUT/tb_$b" | grep -E "PASS|MISMATCH" | head -1)
    echo "random tests, ${b/NONE/correct design}: $r"
    [ "$b" = NONE ] && { echo "$r" | grep -q PASS || ok=0; }
done

[ $ok = 1 ] && { echo "risk-check: PASS"; exit 0; } || { echo "risk-check: FAIL"; exit 1; }

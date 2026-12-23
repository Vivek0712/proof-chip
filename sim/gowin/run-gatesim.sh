#!/usr/bin/env bash
# Gate-level simulation of proofchip_tangnano4k (docs/gowin.md sections 8, 11.4).
# One testbench (sim/gowin/tb_gowin.v) drives only the board pins and checks the
# UART text of fib, sort and primes (M2's expected values), the suite summary, the
# KEY1 re-run, and the LED pattern, at three levels:
#   rtl     rtl/ (core, rtl/fpga/, rtl/gowin/)
#   synth   sim/build/gowin/<name>.synth.v, the netlist nextpnr places, with
#           Yosys's Gowin cell models + proofs/equiv-gowin/bsram_models.v
#   routed  sim/build/gowin/<name>.pnr.json written back by nextpnr, prepared by
#           proofs/equiv-gowin/cut_netlist.py --prep, + routed_models.v
# Netlists: proofchip (the shipped bitstream's design, LED unit 2^22, PASS),
# suite_break2 (sort reported as failed: 2 pulses) and suite_trap (fault: 4
# pulses), both LED unit 2^12 (build.sh variants).
#
# Two simulators, because a 2^22 LED unit needs ~10^8 cycles per run:
#   iverilog  (4-state: x on a pin is a failure) for every netlist; for the shipped
#             netlist only the text, the KEY1 re-run and the start of the lamp test
#             (+text_only), which fit in ~10^6 cycles
#   verilator (2-state, fast) for the shipped netlist at all three levels with the
#             full LED pattern: lamp test, then steady lit for 16 units, twice
# Negative tests (must be recognised as failures): a wrong expected character, a
# wrong expected LED code, on the RTL and on the routed netlist.
#
# Needs sim/gowin/build.sh to have run. Exit 0 only if every run gives its expected
# verdict. Environment: JOBS (parallel runs, default ncpu-2, at most 10).
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$PWD
B=$ROOT/sim/build/gowin
OUT=$ROOT/sim/build/gatesim-gowin
EQ=$ROOT/proofs/equiv-gowin
TB=${TB:-$ROOT/sim/gowin/tb_gowin.v}   # testbench (override for a pinned copy)
for t in iverilog vvp verilator yosys python3; do
  command -v "$t" >/dev/null || { echo "gatesim: FAIL: $t not found" >&2; exit 1; }
done
for n in proofchip suite_break2 suite_trap; do
  for f in $n.synth.v $n.pnr.json; do
    [ -s "$B/$f" ] || { echo "gatesim: FAIL: $B/$f missing (run sim/gowin/build.sh)" >&2; exit 1; }
  done
done
for h in suite suite_break2 suite_trap; do
  [ -s "$B/$h.hex" ] || { echo "gatesim: FAIL: $B/$h.hex missing" >&2; exit 1; }
done
REPORT_ONLY=0 ONLY=""
case "${1:-}" in
  "") ;;
  --report-only) REPORT_ONLY=1 ;;      # judge the logs of the last run again
  --only) shift; ONLY=" $* " ;;        # run only these runs, in the existing OUT
  *) echo "usage: $0 [--report-only | --only RUN...]" >&2; exit 2 ;;
esac

if [ "$REPORT_ONLY" = 0 ] && [ -z "$ONLY" ]; then
rm -rf "$OUT"; mkdir -p "$OUT"

# --- netlists and cell models ---------------------------------------------------
DAT=$(yosys-config --datdir)
python3 "$EQ/cells.py" "$DAT" "$EQ/bsram_models.v" > "$OUT/cells_synth.v"
python3 "$EQ/cells.py" "$DAT" "$EQ/bsram_models.v" "$EQ/routed_models.v" > "$OUT/cells_routed.v"
for n in proofchip suite_break2 suite_trap; do
  python3 "$EQ/cut_netlist.py" --prep "$B/$n.pnr.json" "$OUT/$n.routed.json" \
    || { echo "gatesim: FAIL: preparing $n.pnr.json" >&2; exit 1; }
  yosys -q -p "read_json $OUT/$n.routed.json; write_verilog -noattr $OUT/$n.routed.v" > "$OUT/$n.routed.log" 2>&1 \
    || { echo "gatesim: FAIL: writing $n.routed.v" >&2; exit 1; }
done
fi
RTL_SRC="rtl/proofchip_core.v rtl/fpga/proofchip_soc.v rtl/fpga/soc_ram.v rtl/fpga/uart_tx.v rtl/gowin/led_report.v rtl/gowin/proofchip_tangnano4k.v"

# sources LEVEL NETLIST -> the files for that level
sources() {
  case $1 in
    rtl)    echo "$RTL_SRC" ;;
    synth)  echo "$B/$2.synth.v $OUT/cells_synth.v" ;;
    routed) echo "$OUT/$2.routed.v $OUT/cells_routed.v" ;;
  esac
}
hexof() { case $1 in proofchip) echo suite ;; *) echo "$1" ;; esac; }

# --- one run --------------------------------------------------------------------
# run NAME SIM LEVEL NETLIST VARIANT UNIT EXPECT [PLUSARGS...]
#   EXPECT: pass, or fail:REGEX (the run must print GOWIN FAIL and a line matching REGEX)
run() {
  local name=$1 sim=$2 level=$3 net=$4 variant=$5 unit=$6 expect=$7; shift 7
  local dir=$OUT/$name log=$OUT/$name.log verdict=FAIL
  local defs=(-DGATESIM)
  mkdir -p "$dir"
  [ "$level" = rtl ] && defs=(-DRTL_IMAGE="\"$B/$(hexof "$net").hex\"" -DRTL_UNIT="$unit")
  {
    if [ "$sim" = iverilog ]; then
      iverilog -g2012 -s tb_gowin "${defs[@]}" -o "$dir/sim.vvp" "$TB" $(sources "$level" "$net") &&
      vvp -n "$dir/sim.vvp" +variant="$variant" +unit="$unit" "$@"
    else
      verilator --binary --timing -O2 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-UNOPTFLAT \
        --top-module tb_gowin "${defs[@]}" -Mdir "$dir/obj" -o vsim "$TB" $(sources "$level" "$net") > "$dir/build.log" 2>&1 &&
      "$dir/obj/vsim" +variant="$variant" +unit="$unit" "$@"
    fi
  } > "$log" 2>&1 || echo "GOWIN FAIL: a command failed" >> "$log"
  judge "$name" "$sim" "$level" "$net" "$expect"
}

# judge NAME SIM LEVEL NETLIST EXPECT: the verdict of a finished run, from its log.
# Only lines that start with FAIL or GOWIN FAIL are testbench failures: the UART
# text itself may contain "FAIL" ("suite FAIL sort").
judge() {
  local name=$1 sim=$2 level=$3 net=$4 expect=$5 log=$OUT/$1.log verdict=FAIL
  [ -f "$log" ] || echo "GOWIN FAIL: no log" > "$log"
  case $expect in
    pass) grep -qx 'GOWIN PASS' "$log" && ! grep -qE '^(FAIL|GOWIN FAIL)' "$log" && verdict=PASS ;;
    fail:*) grep -qx 'GOWIN FAIL' "$log" && grep -qE "${expect#fail:}" "$log" &&
            ! grep -qE 'a command failed|no log' "$log" && verdict=PASS ;;
  esac
  printf '%-34s %-9s %-7s %-13s %-7s %s\n' "$name" "$sim" "$level" "$net" "$verdict" \
    "$([ "$expect" = pass ] || echo "(negative: must be caught)")" > "$OUT/$name.result"
}
export -f run judge sources hexof
export OUT B RTL_SRC TB

# --- the runs -------------------------------------------------------------------
LIST=$(cat <<'EOF'
vl-rtl-suite          verilator rtl    proofchip    suite  22 pass
vl-synth-suite        verilator synth  proofchip    suite  22 pass
vl-routed-suite       verilator routed proofchip    suite  22 pass
vl-synth-break2       verilator synth  suite_break2 break2 12 pass
vl-routed-break2      verilator routed suite_break2 break2 12 pass
vl-synth-trap         verilator synth  suite_trap   trap   12 pass
vl-routed-trap        verilator routed suite_trap   trap   12 pass
iv-synth-suite-text   iverilog  synth  proofchip    suite  22 pass +text_only
iv-routed-suite-text  iverilog  routed proofchip    suite  22 pass +text_only
iv-rtl-suite-u12      iverilog  rtl    proofchip    suite  12 pass
iv-rtl-break2         iverilog  rtl    suite_break2 break2 12 pass
iv-rtl-trap           iverilog  rtl    suite_trap   trap   12 pass
iv-synth-break2       iverilog  synth  suite_break2 break2 12 pass
iv-synth-trap         iverilog  synth  suite_trap   trap   12 pass
iv-routed-break2      iverilog  routed suite_break2 break2 12 pass
iv-routed-trap        iverilog  routed suite_trap   trap   12 pass
neg-rtl-char          iverilog  rtl    proofchip    suite  12 fail:text.differs.at.character.7 +corrupt=7
neg-rtl-code          iverilog  rtl    suite_break2 break2 12 fail:FAIL.LED +want_code=3
neg-routed-char       iverilog  routed suite_trap   trap   12 fail:text.differs.at.character.40 +corrupt=40
neg-routed-code       iverilog  routed suite_trap   trap   12 fail:FAIL.LED +want_code=2
EOF
)
jobs=${JOBS:-$(( $(getconf _NPROCESSORS_ONLN) - 2 ))}
[ "$jobs" -ge 1 ] || jobs=1; [ "$jobs" -le 10 ] || jobs=10
if [ "$REPORT_ONLY" = 1 ]; then
  # Judge the logs of the previous run again (same logs, current verdict rules).
  echo "$LIST" | while read -r name sim level net variant unit expect _; do
    judge "$name" "$sim" "$level" "$net" "$expect"
  done
elif [ -n "$ONLY" ]; then
  echo "$LIST" | while read -r name rest; do [[ $ONLY == *" $name "* ]] && echo "$name $rest"; done |
    xargs -P "$jobs" -L 1 bash -uo pipefail -c 'run "$@"' _
else
  echo "$LIST" | xargs -P "$jobs" -L 1 bash -uo pipefail -c 'run "$@"' _
fi

failed=0
echo
while read -r name _; do
  line=$(cat "$OUT/$name.result" 2>/dev/null || echo "$name: FAIL (no result)")
  echo "$line"
  [[ $line == *" PASS "* || $line == *" PASS" ]] || failed=1
done <<< "$LIST"
echo
for name in vl-routed-suite iv-routed-break2; do
  echo "== $name"; grep -vE '^(fib|sort|primes) ' "$OUT/$name.log" | grep -v '^- ' | head -12
done
if [ "$failed" = 0 ]; then echo "GATESIM PASS"; else echo "GATESIM FAIL"; exit 1; fi

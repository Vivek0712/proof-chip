#!/usr/bin/env bash
# Proves a Gowin (synth_gowin) gate netlist of proofchip_core equivalent to
# rtl/proofchip_core.v. Adapted from proofs/equiv/run-equiv.sh (M2, iCE40); the method,
# miter and assumptions are M2's. What the result means: docs/gowin.md, section 11.2.
#
# Usage: proofs/equiv-gowin/equiv-core.sh [options]
#   (no options)          synthesise the core alone with synth_gowin -nolutram
#                         -noiopads, then prove it
#   --netlist FILE        prove this netlist (.json as read by nextpnr, or .v)
#   --module NAME         the core's module name in FILE (default proofchip_core)
#   --negative            also check that deliberately broken netlists are rejected
#   --depth N             induction depth (default 2, the minimum; never lower)
#   --out DIR             work directory (default sim/build/equiv-gowin/core)
# Environment: SOLVER (default bitwuzla), JOBS (default 6 checks at a time)
# Prints one line per check. Exit 0 only if the unbounded proof and the cover check
# pass, and, with --negative, every broken netlist gives a counterexample from reset.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
HERE="$ROOT/proofs/equiv-gowin"
RTL="$ROOT/rtl/proofchip_core.v"
OUT="$ROOT/sim/build/equiv-gowin/core"
SOLVER="${SOLVER:-bitwuzla}"
JOBS="${JOBS:-6}"
NETLIST="" MODULE=proofchip_core NEGATIVE=0 DEPTH=2 NEGDEPTH=8
while [ $# -gt 0 ]; do
  case "$1" in
    --netlist)  NETLIST="$2"; shift 2 ;;
    --module)   MODULE="$2"; shift 2 ;;
    --out)      OUT="$2"; shift 2 ;;
    --depth)    DEPTH="$2"; shift 2 ;;
    --negative) NEGATIVE=1; shift ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done
[ "$DEPTH" -ge 2 ] || { echo "equiv: --depth must be at least 2" >&2; exit 2; }
mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"

die() { echo "equiv: FAIL: $*" >&2; exit 1; }
run_yosys() {   # run_yosys LOG SCRIPT
  yosys -q -l "$1" -p "$2" >/dev/null 2>&1 || { tail -5 "$1" >&2; die "yosys, see $1"; }
}

# Cell models: Yosys's gowin/cells_sim.v plus our block RAM models (trusted).
python3 "$HERE/cells.py" "$(yosys-config --datdir)" "$HERE/bsram_models.v" > "$OUT/cells.v"

# --- 1. The netlist -----------------------------------------------------------
if [ -z "$NETLIST" ]; then
  NETLIST="$OUT/core_syn.v"
  SYNTH="synth_gowin -nolutram -noiopads -top proofchip_core"
  run_yosys "$OUT/synth.log" "read_verilog $RTL; $SYNTH; write_verilog -noattr $NETLIST"
  ORIGIN="standalone '$SYNTH' of the core"
else
  [ -s "$NETLIST" ] || die "netlist $NETLIST is missing or empty"
  ORIGIN="module $MODULE of $NETLIST"
  case "$NETLIST" in
    *.json) read_cmd="read_json" ;;
    *)      read_cmd="read_verilog" ;;
  esac
  run_yosys "$OUT/extract.log" "$read_cmd $NETLIST; select -assert-any $MODULE/c:*; select $MODULE
    write_verilog -noattr -selected $OUT/core_given.v"
  NETLIST="$OUT/core_given.v"
fi

# Structural preconditions of the model (a failure here is a FAIL, not a skip):
#  - exactly 2 SDPX9B cells (the register file) and no other block RAM or LUT RAM;
#  - every clock pin of every cell is the core's clk port (the proof has one clock).
python3 - "$NETLIST" "$MODULE" <<'EOF' || die "structural check of the netlist"
import re, sys
text = open(sys.argv[1]).read()
m = re.search(r"^module \\?" + re.escape(sys.argv[2]) + r"\s*\(.*?^endmodule", text, re.S | re.M)
body = m.group(0)
types = re.findall(r"^  (\w+)\b(?: #\(.*?\))? \\?\S+\s*\(", body, re.S | re.M)
n = types.count("SDPX9B")
other = sorted({t for t in types if re.match(r"(SP|SDP|DP|RAM16|ROM|pROM)", t) and t != "SDPX9B"})
clks = set(re.findall(r"\.CLK[AB]?\(([^)]*)\)", body))
ok = n == 2 and not other and clks == {"clk"}
print(f"structure: {n} SDPX9B, other RAM cells {other or 'none'}, clock nets {sorted(clks)}")
sys.exit(0 if ok else 1)
EOF

# --- 2. Proof models ----------------------------------------------------------
# Both sides: memories become flip-flops, power-up values are dropped (so they are
# free), undriven and x bits become free inputs, and the state is exposed as ports.
FREE="setattr -unset init w:*; opt -full; setundef -undriven -anyseq; opt_clean; check -assert"

run_yosys "$OUT/gold.log" "
  read_verilog $RTL
  hierarchy -check -top proofchip_core
  proc; flatten; memory_collect; memory_map; $FREE
  expose w:regs[* w:state w:pc_q w:insn_q
  rename proofchip_core gold
  write_rtlil $OUT/gold.il"

make_gate() {   # make_gate NETLIST.v OUT.il
  run_yosys "${2%.il}.log" "
    read_verilog $1
    read_verilog -formal -defer $OUT/cells.v
    hierarchy -check -top $MODULE
    proc; flatten; memory_collect; memory_map; $FREE
    select -assert-count 2 w:regs.*.memory[1]
    expose w:regs.*.memory[* w:state w:pc_q w:insn_q
    rename $MODULE gate
    tee -o ${2%.il}.stat stat
    write_rtlil $2"
}
make_gate "$NETLIST" "$OUT/gate.il"

# --- 3. Glue: register i of the RTL against word i of both SDPX9B copies --------
# Word i, bits 31:0 hold register i (bits 35:32 unused). A wrong map makes the proof
# fail, not pass. The two BSRAM instance names come from the netlist.
BANKS=$(grep -o 'regs\.[0-9.]*\.memory\[1\]' "$OUT/gate.il" | sed 's/\.memory.*//' | sort -u | tr '\n' ' ')
[ "$(echo $BANKS | wc -w)" -eq 2 ] || die "expected 2 register-file BSRAMs, found: $BANKS"
python3 - $BANKS > "$OUT/regs.vh" <<'EOF'
import sys
a, b = sys.argv[1:3]
print("// Generated by proofs/equiv-gowin/equiv-core.sh")
print("`define GOLD_REGS \\")
print(", \\\n".join(f"  .\\regs[{i}] (g_regs[{32*i} +: 32])" for i in range(1, 32)))
print("`define GATE_REGS \\")
print(", \\\n".join(f"  .\\{bank}.memory[{i}] ({{{pad}[{4*i} +: 4], {vec}[{32*i} +: 32]}})"
                   for i in range(1, 32) for bank, vec, pad in ((a, "t_a", "t_pa"), (b, "t_b", "t_pb"))))
EOF

# --- 4. Prove -----------------------------------------------------------------
run_sby() {   # run_sby NAME GATE.il MODE DEPTH  -> prints PASS / FAIL / other
  local name="$1" gate="$2" mode="$3" depth="$4"
  cat > "$OUT/$name.sby" <<EOF
[options]
mode $mode
depth $depth
[engines]
smtbmc $SOLVER
[script]
read_rtlil gold.il
read_rtlil gate.il
read_verilog -sv -formal miter.sv
prep -flatten -top miter
[files]
gold.il $OUT/gold.il
gate.il $gate
miter.sv $HERE/miter.sv
regs.vh $OUT/regs.vh
EOF
  sby -f -d "$OUT/$name" "$OUT/$name.sby" > "$OUT/$name.out" 2>&1 || true
  cut -d' ' -f1 "$OUT/$name/status" 2>/dev/null || echo ERROR
}

echo "RTL      $(shasum -a 256 "$RTL")"
echo "netlist  $(shasum -a 256 "$NETLIST")"
echo "         from $ORIGIN"
echo "models   $(shasum -a 256 "$HERE/bsram_models.v")"
echo "tools    $(yosys -V | cut -d'(' -f1), $(sby --version), $SOLVER"

# A broken netlist must be rejected by a counterexample from reset: bounded model
# check from the initial state (assumption A1: rst high at the first edge), depth 8.
# The status must be FAIL and the log must show a failing assertion in a BMC step;
# ERROR or a mutation that could not be applied does not count.
negative() {   # negative MUTATION
  if ! python3 "$HERE/break_netlist.py" "$1" "$NETLIST" "$MODULE" > "$OUT/neg_$1.v" 2> "$OUT/neg_$1.err"; then
    echo "ERROR(mutation not applied: $(cat "$OUT/neg_$1.err"))" > "$OUT/neg_$1.result"; return
  fi
  if ! ( make_gate "$OUT/neg_$1.v" "$OUT/neg_$1.il" ) > "$OUT/neg_$1.err" 2>&1; then
    echo "ERROR(yosys)" > "$OUT/neg_$1.result"; return
  fi
  local r; r=$(run_sby "neg_$1" "$OUT/neg_$1.il" bmc "$NEGDEPTH")
  if [ "$r" = FAIL ]; then
    local log="$OUT/neg_$1/engine_0/logfile.txt"
    local what; what=$(grep -o 'Assert failed in miter: [^ ]*' "$log" | head -1 | sed 's/.*: //')
    local at; at=$(grep -o 'Checking assertions in step [0-9]*' "$log" | tail -1 | grep -o '[0-9]*$')
    echo "FAIL counterexample from reset at step ${at:-?}, assertion ${what:-?}" > "$OUT/neg_$1.result"
  elif [ "$r" = PASS ]; then
    # No counterexample within the bound. Either the change is deeper, or it does
    # not change behaviour at all (an equivalent mutant: cells are picked by
    # position, so this can happen). Decide with the same unbounded proof as P1.
    local p; p=$(run_sby "neg_$1_prove" "$OUT/neg_$1.il" prove "$DEPTH")
    if [ "$p" = PASS ]; then
      echo "EQUIVALENT mutant: proven equal to the RTL by $DEPTH-induction, so it is not a broken netlist" > "$OUT/neg_$1.result"
    else
      echo "NOT REJECTED within depth $NEGDEPTH, and not proven equivalent ($p)" > "$OUT/neg_$1.result"
    fi
  else
    echo "$r" > "$OUT/neg_$1.result"
  fi
}
rm -f "$OUT"/*.result
MUTATIONS=""
[ "$NEGATIVE" = 0 ] || MUTATIONS="$(python3 "$HERE/break_netlist.py" --list)"
run_sby prove "$OUT/gate.il" prove "$DEPTH" > "$OUT/prove.result" &
run_sby cover "$OUT/gate.il" cover 8 > "$OUT/cover.result" &
for m in $MUTATIONS; do
  while [ "$(jobs -rp | wc -l)" -ge "$JOBS" ]; do sleep 0.2; done
  negative "$m" &
done
wait

result() { cat "$OUT/$1.result" 2>/dev/null || echo MISSING; }
bad=0
r=$(result prove); echo "equivalence ($DEPTH-induction, unbounded): $r"; [ "$r" = PASS ] || bad=1
r=$(result cover); echo "cover (the proof is not vacuous, 7 targets): $r"; [ "$r" = PASS ] || bad=1
n=0 eq=0
for m in $MUTATIONS; do
  r=$(result "neg_$m"); echo "broken netlist $m: $r (rejection expected)"
  case "$r" in FAIL*) n=$((n+1)) ;; EQUIVALENT*) eq=$((eq+1)) ;; *) bad=1 ;; esac
done
if [ "$NEGATIVE" = 1 ]; then
  echo "broken netlists rejected: $n of $(echo $MUTATIONS | wc -w) ($eq proven equivalent, so not broken)"
  # Every mutant that changes behaviour must be rejected, and at least 10 must.
  [ "$n" -ge 10 ] || { echo "fewer than 10 broken netlists rejected"; bad=1; }
fi
[ "$bad" = 0 ] || die "see the .out files in $OUT"
echo "equiv: PASS"

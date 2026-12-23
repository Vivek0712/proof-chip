#!/usr/bin/env bash
# Proof P2: the routed netlist written back by nextpnr (proofchip.pnr.json) has the
# same logic as the synthesised netlist nextpnr was given (proofchip.json), for the
# whole board design. Method: cut_netlist.py matches every flip-flop and block RAM by
# name, type and parameters and cuts them; a SAT miter (Yosys `miter -equiv` +
# `sat -prove-asserts`) then proves the remaining combinational logic equal.
# What this covers and what it trusts: docs/gowin.md section 11.2.
#
# Usage: proofs/equiv-gowin/routed-equiv.sh [--negative] [BUILD_DIR [NAME]]
#   BUILD_DIR default sim/build/gowin, NAME default proofchip
#   --negative  also check that 4 deliberately broken routed netlists are rejected
# Prints one line per check; exit 0 only if all pass.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
HERE="$ROOT/proofs/equiv-gowin"
NEGATIVE=0
if [ "${1:-}" = --negative ]; then NEGATIVE=1; shift; fi
BUILD="${1:-$ROOT/sim/build/gowin}"
NAME="${2:-proofchip}"
OUT="$ROOT/sim/build/equiv-gowin/routed-$NAME"
rm -rf "$OUT"; mkdir -p "$OUT"
die() { echo "routed-equiv: FAIL: $*" >&2; exit 1; }
for f in "$BUILD/$NAME.json" "$BUILD/$NAME.pnr.json"; do [ -s "$f" ] || die "$f missing (run sim/gowin/build.sh)"; done

run_yosys() { yosys -q -l "$1" -p "$2" >/dev/null 2>&1 || { tail -5 "$1" >&2; return 1; }; }

# Cell models for the miter: Yosys's cells_sim.v (LUT, MUX2_LUT*, ALU, IBUF, OBUF)
# for both sides; ALU_ROUTED, BUFG, GOWIN_GND/VCC from routed_models.v for the routed
# side. The cut cells (FF, BSRAM) are removed before this is used.
DAT="$(yosys-config --datdir)"
{
  python3 "$HERE/cells.py" "$DAT" "$HERE/bsram_models.v"
  sed -n '/^module ALU_ROUTED /,/^endmodule/p; /^module BUFG/,/^endmodule/p' "$HERE/routed_models.v"
} > "$OUT/cells_comb.v"

run_yosys "$OUT/flatten.log" "read_json $BUILD/$NAME.json; hierarchy -top proofchip_tangnano4k; setattr -mod -unset keep_hierarchy *; flatten; opt_clean -purge; write_json $OUT/synth_flat.json" \
  || die "flattening the synthesis netlist"

check() {   # check LABEL GOLD_JSON GATE_JSON -> prints PASS / FAIL
  local label=$1 dir="$OUT/$1"
  mkdir -p "$dir"
  if ! python3 "$HERE/cut_netlist.py" "$2" "$3" "$dir" > "$dir/cut.txt" 2>&1; then
    # Only a reported mismatch counts as a rejection; a crash is an ERROR.
    if grep -q '^MISMATCH ' "$dir/cut.txt"; then
      echo "FAIL (state elements do not correspond: $(grep -m1 '^MISMATCH ' "$dir/cut.txt"))"
    else
      echo "ERROR (cut_netlist.py failed without a MISMATCH line: $(tail -1 "$dir/cut.txt"))"
    fi
    return
  fi
  if run_yosys "$dir/sat.log" "
      read_verilog $OUT/cells_comb.v
      read_json $dir/gold_cut.json
      read_json $dir/gate_cut.json
      hierarchy -check
      proc
      flatten gold gate
      miter -equiv -flatten -make_assert -make_outputs -ignore_gold_x gold gate miter
      hierarchy -top miter
      setundef -undriven -expose miter
      sat -verify -prove-asserts -show-inputs -show-outputs -timeout 1800 miter"; then
    echo "PASS"
  else
    if grep -q "SAT proof finished - model found: FAIL" "$dir/sat.log"; then
      python3 - "$dir/sat.log" > "$dir/diff.txt" <<'EOF'
import sys
vals = {}
for line in open(sys.argv[1]):
    p = line.split()
    if len(p) >= 4 and p[0].startswith("\\"):
        for side in ("gold_", "gate_"):
            if p[0][1:].startswith(side):
                vals.setdefault(p[0][1 + len(side):], {})[side] = p[-1]
d = sorted(k for k, v in vals.items() if len(v) == 2 and v["gold_"] != v["gate_"] and "x" not in v["gold_"])
print(f"{len(d)} outputs differ, first: {' '.join(d[:3])}")
EOF
      echo "FAIL (counterexample: $(cat "$dir/diff.txt"))"
    else echo "ERROR (see $dir/sat.log)"; fi
  fi
}

echo "synth    $(shasum -a 256 "$BUILD/$NAME.json" | cut -d' ' -f1)  $BUILD/$NAME.json"
echo "routed   $(shasum -a 256 "$BUILD/$NAME.pnr.json" | cut -d' ' -f1)  $BUILD/$NAME.pnr.json"
r=$(check main "$OUT/synth_flat.json" "$BUILD/$NAME.pnr.json")
echo "$(cat "$OUT/main/cut.txt" | grep '^cut:' | head -1)"
bad=0
echo "routed = synthesised, whole board (state matched, logic by SAT): $r"; [ "$r" = PASS ] || bad=1

if [ "$NEGATIVE" = 1 ]; then
  # Broken copies of the routed netlist; each must be rejected.
  for m in lut_init ff_type bsram_init alu_lut; do
    python3 - "$BUILD/$NAME.pnr.json" "$OUT/neg_$m.json" "$m" <<'EOF'
import json, sys
src, dst, kind = sys.argv[1:]
d = json.load(open(src)); cells = d["modules"]["top"]["cells"]
names = sorted(cells)
def nth(pred, k=0.5):
    c = [n for n in names if pred(cells[n])]
    return c[int(len(c) * k)]
if kind == "lut_init":      # one LUT4 in the core gets its output inverted
    # (A first version flipped only INIT bit 0 of this LUT; SAT showed that input
    # combination never reaches a compared output: an equivalent mutant.)
    n = nth(lambda c: c["type"] == "LUT4" and "INIT" in c["parameters"])
    v = cells[n]["parameters"]["INIT"]
    cells[n]["parameters"]["INIT"] = "".join("1" if b == "0" else "0" for b in v)
elif kind == "ff_type":     # one DFFRE loses its reset (type swap)
    n = nth(lambda c: c["type"] == "DFFRE")
    cells[n]["type"] = "DFFE"; cells[n]["connections"].pop("RESET")
elif kind == "bsram_init":  # one INIT_RAM bit of the program RAM changed
    n = nth(lambda c: c["type"] == "SP", 0.0)
    v = cells[n]["parameters"]["INIT_RAM_00"]; v = ("1" if v[0] == "0" else "0") + v[1:]
    cells[n]["parameters"]["INIT_RAM_00"] = v
elif kind == "alu_lut":     # one routed ALU gets its 16-bit table inverted
    # (A first version flipped bit 4 only: that is in the I3 = 0 half, unused by an
    # ALU that only adds, so SAT rightly found no difference: an equivalent mutant.)
    n = nth(lambda c: c["type"] == "ALU" and "RAW_ALU_LUT" in c["parameters"])
    v = cells[n]["parameters"]["RAW_ALU_LUT"]
    cells[n]["parameters"]["RAW_ALU_LUT"] = v[:-16] + "".join("1" if b == "0" else "0" for b in v[-16:])
json.dump(d, open(dst, "w"))
print(n, file=sys.stderr)
EOF
    r=$(check "neg_$m" "$OUT/synth_flat.json" "$OUT/neg_$m.json")
    echo "broken routed netlist $m: $r (rejection expected)"
    case "$r" in FAIL*) ;; *) bad=1 ;; esac
  done
fi
[ "$bad" = 0 ] || die "see $OUT"
echo "routed-equiv: PASS"

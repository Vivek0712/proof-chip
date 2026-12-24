#!/usr/bin/env bash
# End-to-end proofs: each rvcc program, from its source expression to the core (docs/e2e.md).
#
# usage: proofs/e2e/run.sh [--core rtl|gate] [--stall] [--jobs N] [--negatives] [CASE...]
#   --core rtl    proofchip_core.v (default)
#   --core gate   the Gowin netlist of the core in the board bitstream: GATE_IL, default
#                 sim/build/equiv-gowin/rvcc-m5b/gate.il, made by
#                 proofs/equiv-gowin/equiv-core.sh --netlist sim/build/gowin-rvcc/b0.json
#   --stall       both memory ready signals free in every cycle (depth 3*RETIRED + 4)
#   --negatives   instead of the cases: runs that must FAIL (wrong spec, flipped code bit,
#                 a core with SRA computed as SRL)
#   CASE          names from sim/m4/images/expected.txt (default: all 82)
# For each case: the simulation check of the case file (want equals eval.py's value with the
# image's inputs), the proof (SBY, Bitwuzla) and a cover run. Prints one line per case.
# Exit 0 only if every case is PROVED (or, with --negatives, every negative FAILS).
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$PWD
core=rtl; stall=0; jobs=2; neg=0; cases=()
while [ $# -gt 0 ]; do
    case "$1" in
        --core) core=$2; shift 2 ;;
        --stall) stall=1; shift ;;
        --jobs) jobs=$2; shift 2 ;;
        --negatives) neg=1; shift ;;
        -h|--help) sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) cases+=("$1"); shift ;;
    esac
done
[ ${#cases[@]} -gt 0 ] || cases=($(cut -d' ' -f1 sim/m4/images/expected.txt))
GATE_IL=${GATE_IL:-$ROOT/sim/build/equiv-gowin/rvcc-m5b/gate.il}
out=${E2E_OUT:-$ROOT/sim/build/e2e/$core$([ "$stall" = 1 ] && echo -stall)$([ "$neg" = 1 ] && echo -neg)}
rm -rf "$out"; mkdir -p "$out"
[ "$core" = gate ] && { [ -s "$GATE_IL" ] || { echo "e2e: no $GATE_IL; run equiv-core.sh first" >&2; exit 2; }; }
echo "e2e: core $core, stall $stall, $(yosys -V | cut -d'(' -f1)| $(sby --version) | Bitwuzla $(bitwuzla --version)"
export ROOT core stall out GATE_IL

one() {   # one TAG CASE [gen options...] -> prints "TAG verdict seconds"
    local tag=$1 name=$2; shift 2
    local d=$out/$tag ret depth t0 res
    mkdir -p "$d"
    python3 "$ROOT/proofs/e2e/gen.py" "$ROOT/sim/m4/exprs.txt" "$ROOT/sim/m4/images" "$name" "$d/case.vh" "$@" || { echo "$tag GEN-ERROR"; return; }
    if [ $# = 0 ]; then
        iverilog -g2012 -I"$d" -o "$d/sim" "$ROOT/proofs/e2e/e2e.sv" "$ROOT/rtl/proofchip_core.v" > "$d/sim.log" 2>&1 &&
            vvp -n "$d/sim" >> "$d/sim.log" 2>&1
        grep -q "^SPEC OK" "$d/sim.log" || { echo "$tag SPEC-MISMATCH (see $d/sim.log)"; return; }
    fi
    ret=$(sed -n 's/^localparam integer RETIRED = \([0-9]*\);/\1/p' "$d/case.vh")
    if [ "$stall" = 1 ]; then depth=$((3 * ret + 4)); else depth=$((2 * ret + 4)); fi
    local coreread="read_verilog -sv -formal $ROOT/rtl/proofchip_core.v"
    local define=""
    if [ "$core" = gate ]; then coreread="read_rtlil $GATE_IL"; define="-DCORE=gate"; fi
    if [ "${E2E_CORE_FILE:-}" != "" ]; then coreread="read_verilog -sv -formal $E2E_CORE_FILE"; fi
    for mode in prove cover; do
        cat > "$d/$mode.sby" <<END
[options]
mode $([ $mode = prove ] && echo bmc || echo cover)
depth $depth
[engines]
smtbmc bitwuzla
[script]
$coreread
read_verilog -sv -formal $define -I$d $ROOT/proofs/e2e/e2e.sv
chparam -set STALL $stall e2e
prep -flatten -top e2e
END
        sby -f -d "$d/$mode" "$d/$mode.sby" > "$d/$mode.out" 2>&1
    done
    t0=$(grep -o 'Elapsed process time \[H:MM:SS (secs)\]: [0-9:]* ([0-9]*)' "$d/prove.out" | grep -o '([0-9]*)' | tr -d '()')
    local p c
    p=$(tail -n 1 "$d/prove.out" | grep -oE 'PASS|FAIL|ERROR' | head -1)
    c=$(tail -n 1 "$d/cover.out" | grep -oE 'PASS|FAIL|ERROR' | head -1)
    if [ "$p" = PASS ] && [ "$c" = PASS ]; then res=PROVED
    elif [ "$p" = FAIL ]; then res="FAILS($(grep -o 'Assert failed in e2e: [a-z_]*\|a_[a-z_]*' "$d/prove.out" | grep -o 'a_[a-z_]*' | sort -u | tr '\n' ' ' | sed 's/ $//'))"
    else res="ERROR(prove $p, cover $c)"; fi
    echo "$tag $res ${t0:-?}s retired=$ret depth=$depth"
}
export -f one

if [ "$neg" = 0 ]; then
    printf '%s\n' "${cases[@]}" | xargs -P "$jobs" -I{} bash -c 'one {} {}' | sort | tee "$out/results.txt"
    n=$(wc -l < "$out/results.txt" | tr -d ' ')
    ok=$(grep -c ' PROVED ' "$out/results.txt")
    echo "e2e: $ok of $n PROVED (core $core, stall $stall)"
    [ "$ok" = "${#cases[@]}" ] && { echo "e2e: PASS"; exit 0; }
    echo "e2e: FAIL"; exit 1
fi

# Negatives: each line must end FAILS.
mut=$out/core-sra-as-srl.v
sed 's/3.b101:  alu_result = f7_alt ? sra_result : (rs1_val >> shamt);/3'"'"'b101:  alu_result = rs1_val >> shamt;/' rtl/proofchip_core.v > "$mut"
cmp -s "$mut" rtl/proofchip_core.v && { echo "e2e: could not make the SRA mutant" >&2; exit 2; }
{
    for c in 014.hex 060.hex 080.hex; do echo "spec-$c $c --mutate-spec"; done
    for c in 014.hex 060.hex 080.hex; do echo "code-$c $c --flip-code 7"; done
} | xargs -P "$jobs" -L1 bash -c 'one "$@"' _ | sort | tee "$out/results.txt"
# The SRA mutant: every case whose expression uses >>s.
srcases=$(python3 - <<'EOF'
lines = open("sim/m4/exprs.txt").read().split("\n")
# 041 (568 instructions) is left out: one SBY run on it did not finish within 80 minutes on a 24 GB Mac and was stopped for lack of memory.
print(" ".join(f"{i:03d}.hex" for i in range(len(lines) // 2) if ">>s" in lines[2 * i].split() and i != 41))
EOF
)
for c in $srcases; do echo "$c"; done | E2E_CORE_FILE=$mut xargs -P "$jobs" -I{} bash -c 'one sra-{} {}' | sort | tee -a "$out/results.txt"
# Planted bugs in spec and code must all be rejected. The SRA-as-SRL core must be rejected by
# every program in which a >>s can see a negative left operand; a survivor is listed so that
# its expression can be read (for example `x 0 >>s`, or a left operand that is never negative).
pc=$(grep -cE '^(spec|code)-' "$out/results.txt"); pf=$(grep -E '^(spec|code)-' "$out/results.txt" | grep -c ' FAILS(')
sn=$(grep -c '^sra-' "$out/results.txt"); sf=$(grep '^sra-' "$out/results.txt" | grep -c ' FAILS(')
echo "e2e negatives: planted spec and code bugs rejected $pf of $pc; SRA-as-SRL core rejected by $sf of $sn programs that use >>s"
grep '^sra-' "$out/results.txt" | grep -v ' FAILS(' | sed 's/^/  survivor: /'
# The survivors must be exactly the programs that cannot see the bug (proofs/e2e/sra-survivors.py).
blind="028.hex 030.hex 044.hex 052.hex 054.hex 068.hex 073.hex"
surv=$(grep '^sra-' "$out/results.txt" | grep -v ' FAILS(' | sed 's/^sra-\([0-9]*\.hex\).*/\1/' | tr '\n' ' ' | sed 's/ $//')
[ "$surv" = "$blind" ] || echo "e2e negatives: survivors '$surv' are not the known-blind set '$blind'"
[ "$pf" = "$pc" ] && [ "$surv" = "$blind" ] && ! grep -q 'ERROR\|MISMATCH' "$out/results.txt" && { echo "e2e negatives: PASS"; exit 0; }
echo "e2e negatives: FAIL"; exit 1

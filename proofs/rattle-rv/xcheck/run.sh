#!/usr/bin/env bash
# Cross-check of the two RV32I descriptions (docs/m4.md, section 8).
# Runs the same random programs through the proved Rattle interpreter (xstep) and through
# proofchip_core in iverilog, and requires byte-identical final states. Then three broken
# copies of the core must give mismatches. Exits 0 only if all of this holds.
#
#   run.sh [COUNT] [SEED]      default 10000 20261223
#   XSTEP=PATH run.sh          use this xstep instead of building it with bazel
#   JOBS=N run.sh              simulations to run side by side, default 4
#
# xstep is an x86-64 Linux program. Where there is no bazel (the Mac), all of this runs on the
# Rattle box, through RATTLE_BOX (default: rr.sh of the harness next to this repository): with
# this checkout's core and scripts, and with the box's xstep. That needs the same Rattle sources
# in ~/work/proof-chip on the box; run.sh checks this and never changes them.
set -euo pipefail
cd "$(dirname "$0")"
root=$(cd ../../.. && pwd)
count=${1:-10000}
seed=${2:-20261223}
jobs=${JOBS:-4}
broken_count=500

[[ "$count$seed$jobs" =~ ^[0-9]+$ ]] || { echo "usage: run.sh [COUNT] [SEED]" >&2; exit 2; }
out=build
rm -rf "$out"
mkdir -p "$out"

if [ -n "${XSTEP:-}" ]; then
    [ -x "$XSTEP" ] || { echo "error: $XSTEP is not a program" >&2; exit 1; }
elif command -v bazel >/dev/null; then
    (cd .. && bazel build //xstep) || { echo "error: xstep did not build" >&2; exit 1; }
    XSTEP=$(cd .. && pwd)/bazel-bin/xstep/xstep
else
    box=${RATTLE_BOX:-$root/../proof-chip-harness/rattle-box/rr.sh}
    [ -x "$box" ] || { echo "error: need XSTEP=PATH, bazel, or the Rattle box" >&2; exit 1; }
    echo "no bazel here: running on the Rattle box, with the core and scripts of $(git rev-parse HEAD) and local changes"
    sources=$(cd .. && git ls-files -- .bazelversion MODULE.bazel BUILD.bazel src specs proofs rvcc xstep)
    # The names are plain, so they can go through the remote shell as they are.
    (cd .. && cksum $sources) > "$out/sources.here"
    "$box" "cd ~/work/proof-chip/proofs/rattle-rv && cksum" $sources > "$out/sources.box" < /dev/null ||
        { echo "error: cannot read the sources on the Rattle box" >&2; exit 1; }
    diff "$out/sources.here" "$out/sources.box" ||
        { echo "error: the Rattle box has other sources than this checkout; copy them there first" >&2; exit 1; }
    # Send the core and the scripts, run there, and return the exit status of that run.
    rc=0
    COPYFILE_DISABLE=1 tar -C "$root" -cf - rtl/proofchip_core.v proofs/rattle-rv/xcheck/run.sh \
        proofs/rattle-rv/xcheck/gen.py proofs/rattle-rv/xcheck/compare.py proofs/rattle-rv/xcheck/tb_xcheck.v |
        "$box" "set -e; dir=\$(mktemp -d); trap 'rm -rf \$dir' EXIT; tar -C \$dir -xf - 2>/dev/null; \
            cd ~/work/proof-chip/proofs/rattle-rv; bazel build //xstep < /dev/null; \
            XSTEP=\$PWD/bazel-bin/xstep/xstep JOBS=$jobs \$dir/proofs/rattle-rv/xcheck/run.sh $count $seed" \
        > "$out/box.log" 2> "$out/box.err" || rc=$?
    cat "$out/box.log"
    if [ "$rc" != 0 ] || ! grep -qx "XCHECK PASS: seed $seed, $count programs, 0 mismatches" "$out/box.log"; then
        tail -20 "$out/box.err" >&2
        echo "error: the run on the Rattle box failed" >&2
        exit 1
    fi
    [ "$(sed -n 's/^core:.*, //p' "$out/box.log")" = "$(cksum < "$root/rtl/proofchip_core.v")" ] ||
        { echo "error: the box did not test this checkout's core" >&2; exit 1; }
    exit 0
fi
for t in iverilog vvp python3; do
    command -v "$t" >/dev/null || { echo "error: $t not found" >&2; exit 1; }
done

# compile CORE OUTPUT
compile() {
    iverilog -g2005 -Wall -Wno-timescale -DRISCV_FORMAL -s tb_xcheck -o "$2" tb_xcheck.v "$1"
}
# core SIMULATION VECTORS OUTPUT SEED: run every program of VECTORS. A trap, an access
# outside the memory or a timeout is an error.
core() {
    local n
    n=$(($(wc -l < "$2")))
    vvp -n "$1" "+vectors=$2" "+count=$n" "+out=$3" "+seed=$4" > "$3.log" &&
        grep -qx "XCHECK CORE DONE: $n programs" "$3.log" || { cat "$3.log" >&2; return 1; }
}
# Wait for the given jobs; fail if one of them failed.
join() {
    local pid rc=0
    for pid in "$@"; do wait "$pid" || rc=1; done
    return "$rc"
}

echo "xstep: $XSTEP"
echo "core:  $(git -C "$root" rev-parse HEAD 2>/dev/null || echo 'no git'), $(cksum < "$root/rtl/proofchip_core.v")"
python3 gen.py --seed "$seed" --count "$count" --out "$out/vectors.txt"
compile "$root/rtl/proofchip_core.v" "$out/core"

# The programs are independent, so run them in parts, side by side.
split -l $(((count + jobs - 1) / jobs)) "$out/vectors.txt" "$out/part."
"$XSTEP" < "$out/vectors.txt" > "$out/rattle.txt" 2> "$out/xstep.log" &
pids=($!)
k=0
for part in "$out"/part.??; do
    core "$out/core" "$part" "$part.core" "$((seed + k))" &
    pids+=($!)
    k=$((k + 1))
done
join "${pids[@]}" ||
    { tail -5 "$out/xstep.log"; echo "error: a run did not finish normally" >&2; exit 1; }
cat "$out"/part.??.core > "$out/core.txt"

python3 compare.py "$out/vectors.txt" "$out/rattle.txt" "$out/core.txt" "$count"
cmp "$out/rattle.txt" "$out/core.txt"

# The check must be able to fail.
small=$((count < broken_count ? count : broken_count))
head -n "$small" "$out/vectors.txt" > "$out/small.txt"
head -n "$small" "$out/rattle.txt" > "$out/small-rattle.txt"
# broken NAME FROM TO: replace FROM, which must occur once in the core
broken() {
    python3 - "$root/rtl/proofchip_core.v" "$out/$1.v" "$2" "$3" <<'EOF' || return 1
import sys
src, dst, old, new = sys.argv[1:]
text = open(src).read()
assert text.count(old) == 1, f"{old!r} occurs {text.count(old)} times"
open(dst, "w").write(text.replace(old, new))
EOF
    # The broken core has to finish its programs: a mismatch must come from the comparison.
    compile "$out/$1.v" "$out/$1" || return 1
    core "$out/$1" "$out/small.txt" "$out/$1.txt" "$seed" || return 1
    local rc=0
    python3 compare.py "$out/small.txt" "$out/small-rattle.txt" "$out/$1.txt" "$small" \
        > "$out/$1.cmp" || rc=$?
    [ "$rc" = 1 ] || { echo "error: the broken core '$1' was not detected" >&2; return 1; }
    echo "broken core '$1': detected, $(head -1 "$out/$1.cmp")"
}
pids=()
broken sra-as-srl '$signed(rs1_val) >>> shamt' 'rs1_val >> shamt' &
pids+=($!)
broken slt-as-sltu '$signed(rs1_val) < $signed(alu_b)' 'rs1_val < alu_b' &
pids+=($!)
broken sub-as-add '(rs1_val - alu_b)' '(rs1_val + alu_b)' &
pids+=($!)
join "${pids[@]}"

echo "XCHECK PASS: seed $seed, $count programs, 0 mismatches"

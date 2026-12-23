#!/usr/bin/env bash
# End-to-end check of rvcc (docs/m4.md, section 6). Every case of exprs.txt runs on
# proofchip_core and, over AXI, through the F2 wrapper. Exits 0 only if everything agrees
# and the runs with one wrong expected value fail.
#
#   run-rvcc.sh                 simulate the committed images; fails if rvcc's sources have
#                               changed since the images were written
#   RVCC=PATH run-rvcc.sh       also run this rvcc, and require the committed images from it
#   run-rvcc.sh --regen         build rvcc with bazel, run it, rewrite images/ and stop: no simulation
# rvcc is an x86-64 Linux program. The Rattle box has an iverilog that is too old for
# sim/f2/tb_cl.sv, so the full check is --regen there, then a run without RVCC on the Mac.
set -euo pipefail
cd "$(dirname "$0")/../.."

for t in iverilog vvp python3; do   # iverilog 13; 12 rejects tb_cl.sv
    command -v "$t" >/dev/null || { echo "error: $t not found" >&2; exit 1; }
done
regen=0
case "${1:-}" in
    "") ;;
    --regen) regen=1 ;;
    *) echo "usage: run-rvcc.sh [--regen]" >&2; exit 2 ;;
esac
# The sources that decide what rvcc writes. images/sources.cksum ties the images to them.
sources() {
    (cd proofs/rattle-rv && find .bazelversion MODULE.bazel BUILD.bazel src specs proofs rvcc -type f |
        LC_ALL=C sort | xargs cksum)
}
if [ "$regen" = 1 ]; then
    [ -z "${RVCC:-}" ] || { echo "error: --regen builds rvcc itself; do not set RVCC" >&2; exit 2; }
    (cd proofs/rattle-rv && bazel build //rvcc)
    RVCC=$PWD/proofs/rattle-rv/bazel-bin/rvcc/rvcc
fi

m4=sim/m4
images=$m4/images
out=sim/build/m4
jobs=4
rm -rf "$out"
mkdir -p "$out/new"

python3 "$m4/eval.py" expected "$m4/exprs.txt" > "$out/expected.txt"
cases=$(($(wc -l < "$out/expected.txt")))
[ "$cases" -ge 50 ] || { echo "error: only $cases cases" >&2; exit 1; }

# 1. rvcc: value, length, image, and the errors it has to report
if [ -n "${RVCC:-}" ]; then
    echo "rvcc: $RVCC"
    : > "$out/rvcc.table"
    i=0
    while IFS= read -r expr && IFS= read -r inputs; do
        id=$(printf %03d "$i")
        printf '%s\n%s\n' "$expr" "$inputs" > "$out/case"
        "$RVCC" < "$out/case" > "$out/new/$id.hex"
        value=$("$RVCC" --eval < "$out/case")
        len=$("$RVCC" --len < "$out/case")
        echo "$id $value $len" >> "$out/rvcc.table"
        i=$((i + 1))
    done < "$m4/exprs.txt"
    python3 "$m4/eval.py" table "$m4/exprs.txt" | diff - "$out/rvcc.table"
    echo "rvcc --eval and --len: $i of $cases agree with eval.py"

    # refuse STATUS INPUT
    refused=0
    refuse() {
        local rc=0
        printf '%s\n' "$2" | "$RVCC" > "$out/refused.out" 2> "$out/refused.err" || rc=$?
        if [ "$rc" != "$1" ] || [ -s "$out/refused.out" ] || [ ! -s "$out/refused.err" ]; then
            echo "error: rvcc: exit status $rc, want $1, for: ${2:0:60}" >&2
            exit 1
        fi
        refused=$((refused + 1))
    }
    refuse 1 ''
    refuse 1 '1 +'
    refuse 1 '1 2'
    refuse 1 'x256'
    refuse 1 '4294967296'
    refuse 1 '1 2 *'
    refuse 3 "$(python3 -c 'print(*["x0"] * 23, *["+"] * 22)')"             # need 22
    refuse 3 "$(python3 -c 'print("x0", *["x0 +"] * 7934)')"                # len 15869
    echo "rvcc refuses $refused of $refused bad inputs"

    if [ "$regen" = 1 ]; then
        mkdir -p "$images"
        for f in "$out"/new/*.hex; do
            cmp -s "$f" "$images/$(basename "$f")" || echo "changed: $(basename "$f")"
        done
        rm -f "$images"/*.hex
        cp "$out"/new/*.hex "$images/"
        cp "$out/expected.txt" "$images/expected.txt"
        sources > "$images/sources.cksum"
        echo "wrote $cases images to $images; those that differ from before are listed above"
    else
        for f in "$out"/new/*.hex; do cmp "$f" "$images/$(basename "$f")"; done
        echo "committed images: $cases of $cases are the output of this rvcc"
    fi
else
    echo "SKIPPED: rvcc is not run (no RVCC=PATH); using the committed images"
fi
sources | diff "$images/sources.cksum" - ||
    { echo "error: rvcc's sources have changed since the images were written; run --regen on the box" >&2; exit 1; }
echo "images: written from the rvcc sources of this checkout"
cmp "$out/expected.txt" "$images/expected.txt"
echo "expected.txt: $cases lines agree with eval.py"
python3 "$m4/eval.py" images "$m4/exprs.txt" "$images"
if [ "$regen" = 1 ]; then
    echo "run-rvcc --regen: images written and checked. NOTHING WAS SIMULATED: now run it without --regen"
    exit 0
fi

# 2 and 3. The core alone, and the F2 wrapper over AXI. Both read the same lists.
iverilog -g2005 -Wall -Wno-timescale -DRISCV_FORMAL -s tb_m4 -o "$out/tb_m4" $m4/tb_m4.v rtl/proofchip_core.v
iverilog -g2012 -Wall -Wno-timescale -Irtl/f2/verif -s tb_cl -o "$out/tb_cl" \
    sim/f2/tb_cl.sv rtl/f2/proofchip_f2.v rtl/f2/f2_axil_slave.v rtl/f2/f2_ram.v rtl/proofchip_core.v

sed "s|^|$images/|" "$images/expected.txt" > "$out/list"
split -l $(((cases + jobs - 1) / jobs)) "$out/list" "$out/list."
pids=()
for list in "$out"/list.??; do
    vvp -n "$out/tb_m4" "+list=$list" > "$list.core.log" 2>&1 & pids+=($!)
    vvp -n "$out/tb_cl" "+m4_list=$list" > "$list.f2.log" 2>&1 & pids+=($!)
done
# 4. The same first case with one wrong bit in A0 must fail, with only the errors it causes.
read -r path a0 rest < "$out/list"
echo "$path $(printf %08x $((0x$a0 ^ 1))) $rest" > "$out/wrong"
vvp -n "$out/tb_m4" "+list=$out/wrong" > "$out/wrong.core.log" 2>&1 & pids+=($!)
vvp -n "$out/tb_cl" "+m4_list=$out/wrong" > "$out/wrong.f2.log" 2>&1 & pids+=($!)
for pid in "${pids[@]}"; do wait "$pid" || { echo "error: a simulation crashed" >&2; exit 1; }; done

# summary NAME PASS_LINE LOG...: every log must pass, and together they must cover every case
summary() {
    local name=$1 pass=$2 log n total=0
    shift 2
    for log in "$@"; do
        grep -qx "$pass" "$log" || { cat "$log"; echo "error: $name failed" >&2; exit 1; }
        n=$(sed -n 's/^\([0-9]*\) images, [0-9]* checks, 0 errors$/\1/p' "$log")
        total=$((total + n))
    done
    [ "$total" = "$cases" ] || { echo "error: $name ran $total of $cases images" >&2; exit 1; }
    echo "$name: $total of $cases images correct"
}
summary "proofchip_core" "M4 TB PASS" "$out"/list.??.core.log
summary "F2 wrapper" "F2 TB PASS" "$out"/list.??.f2.log

grep -qx 'M4 TB FAIL' "$out/wrong.core.log" && grep -q '^1 images, .*, 2 errors$' "$out/wrong.core.log" ||
    { echo "error: the core run with a wrong A0 did not fail as planned" >&2; exit 1; }
grep -qx 'F2 TB FAIL' "$out/wrong.f2.log" && grep -q '^1 images, .*, 1 errors$' "$out/wrong.f2.log" ||
    { echo "error: the F2 run with a wrong A0 did not fail as planned" >&2; exit 1; }
echo "negative tests: 2 of 2 failed as they should"
if [ -n "${RVCC:-}" ]; then echo "run-rvcc: PASS"; else echo "run-rvcc: PASS (committed images, rvcc not run)"; fi

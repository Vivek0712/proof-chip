#!/usr/bin/env bash
# RTL simulation of every rvcc batch on proofchip_rvcc_tn4k (with the real
# proofchip_core), and of the negative variants, which must fail with their code.
# Exit 0 only if all batches PASS with every image run and every negative fails.
set -euo pipefail
cd "$(dirname "$0")/../../.."
out=sim/build/gowin-rvcc
python3 sim/gowin/rvcc/mkbatches.py sim/m4/images "$out" > "$out.pack.txt" || exit 1
cat "$out.pack.txt"
fail=0
sim() {   # TAG -> prints the TB line
    local tag=$1 n
    n=$(cat "$out/$tag.n")
    iverilog -g2005 -Wall -Wno-timescale -DROM="\"$out/$tag.rom.hex\"" -DN=$n \
        -o "$out/$tag.vvp" sim/gowin/rvcc/tb_rvcc.v rtl/gowin/proofchip_rvcc_tn4k.v rtl/gowin/led_report.v rtl/proofchip_core.v 2> "$out/$tag.iverilog.log" ||
        { cat "$out/$tag.iverilog.log"; return 1; }
    vvp -n "$out/$tag.vvp" | grep '^RVCC TB'
}
total=0
for b in $(cat "$out/batches"); do
    line=$(sim "$b"); n=$(cat "$out/$b.n")
    echo "$b ($n images): $line"
    if [ "$line" = "RVCC TB code 0 images $n pass_led 1 fail_led 0" ]; then total=$((total + n)); else fail=1; fi
done
for t in a0:1 pc:5 ret:6 rom:1; do
    line=$(sim "neg-${t%%:*}")
    echo "neg-${t%%:*} (want code ${t##*:}): $line"
    case "$line" in "RVCC TB code ${t##*:} images 1 pass_led 0 fail_led 1") ;; *) fail=1 ;; esac
done
echo "images passed: $total of $(wc -l < sim/m4/images/expected.txt | tr -d ' ')"
[ "$fail" = 0 ] && [ "$total" = "$(wc -l < sim/m4/images/expected.txt | tr -d ' ')" ] && { echo "run-sim: PASS"; exit 0; }
echo "run-sim: FAIL"; exit 1

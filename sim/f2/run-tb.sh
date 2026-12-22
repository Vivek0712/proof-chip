#!/usr/bin/env bash
# Portable check of the F2 Custom Logic (docs/f2.md section 10.1).
# Builds fib, sort and primes, loads them over the AXI4-Lite slave of
# proofchip_f2 and checks the results. Exits 0 only if all checks pass and
# three runs with a wrong expected value fail.
set -euo pipefail
cd "$(dirname "$0")/../.."

for t in iverilog vvp python3; do
    command -v "$t" >/dev/null || { echo "error: $t not found" >&2; exit 1; }
done

sim/f2/build-programs.sh
out=sim/f2/build

iverilog -g2012 -Wall -Wno-timescale -Irtl/f2/verif/tests -s tb_cl -o "$out/tb_cl" \
    sim/f2/tb_cl.sv rtl/f2/proofchip_f2.v rtl/f2/f2_axil_slave.v rtl/f2/f2_ram.v \
    rtl/proofchip_core.v

args=()
for p in fib sort primes test_mmio; do args+=("+${p}_image=$out/$p.hex"); done
while read -r line; do args+=("+$line"); done < "$out/symbols.txt"

# The good run and the three negative runs are independent, so run them together.
pids=()
for c in 0 1 2 3; do
    vvp -n "$out/tb_cl" "${args[@]}" "+corrupt=$c" > "$out/tb_cl.$c.log" 2>&1 &
    pids+=($!)
done
rc=0
for pid in "${pids[@]}"; do wait "$pid" || rc=1; done

cat "$out/tb_cl.0.log"
[ "$rc" = 0 ] || { echo "error: a simulation did not finish normally" >&2; exit 1; }
grep -qx 'F2 TB PASS' "$out/tb_cl.0.log"

for c in 1 2 3; do
    # Exactly the planted error, and nothing else.
    if ! grep -qx 'F2 TB FAIL' "$out/tb_cl.$c.log" ||
       ! grep -qx '[0-9]* checks, 1 errors' "$out/tb_cl.$c.log"; then
        echo "error: the run with wrong expected value $c did not fail as planned" >&2
        exit 1
    fi
done
echo "negative tests: 3 of 3 failed as they should"
echo "run-tb: PASS"

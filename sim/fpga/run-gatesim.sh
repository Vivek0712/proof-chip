#!/usr/bin/env bash
# Run every program on three versions of proofchip_icebreaker and check the
# UART text and LEDs at the pins (sim/fpga/tb_fpga.v):
#   rtl     rtl/ and rtl/fpga/
#   synth   the yosys netlist that was placed, with the iCE40 cell models
#   routed  the netlist that icebox_vlog extracts from the routed design
# Exits 0 only if every run passes and every negative test fails as intended.
# There are no delays in these simulations; timing comes from build.sh.
#
# Runs build.sh first. Use --no-build to reuse build/fpga/ as it is.
set -euo pipefail
cd "$(dirname "$0")/../.."

for t in iverilog vvp yosys-config; do
    command -v "$t" >/dev/null || { echo "error: $t not found" >&2; exit 1; }
done

case "${1:-}" in
    "")         sim/fpga/build.sh ;;
    --no-build) ;;
    *)          echo "usage: $0 [--no-build]" >&2; exit 2 ;;
esac

out=build/fpga
sim=$out/sim
cells=$(yosys-config --datdir)/ice40/cells_sim.v
rm -rf "$sim"
mkdir -p "$sim"

# run DESIGN PROGRAM [N]: simulate, and leave the verdict in a .result file.
# Without N the run must pass. With N, expected character N is made wrong and
# the run must fail at exactly that character.
run() {
    local design=$1 prog=$2 corrupt=${3:-} name=$1-$2${3:+-corrupt}
    local exe=$sim/$name.vvp log=$sim/$name.log result=FAIL note=
    {
        case $design in
            rtl)    iverilog -g2005 -Wall -Wno-timescale -DRTL_IMAGE="\"$out/$prog.hex\"" -o "$exe" \
                        sim/fpga/tb_fpga.v rtl/proofchip_core.v rtl/fpga/*.v ;;
            synth)  iverilog -g2012 -DICE40_U -o "$exe" \
                        sim/fpga/tb_fpga.v "$out/$prog.synth.v" "$cells" ;;
            routed) iverilog -g2012 -DICE40_U -o "$exe" \
                        sim/fpga/tb_fpga.v "$out/$prog.routed.v" "$cells" ;;
        esac &&
        vvp -n "$exe" "+prog=$prog" ${corrupt:+"+corrupt=$corrupt"}
    } > "$log" 2>&1 || echo "FPGA FAIL: a command failed" >> "$log"

    if [ -z "$corrupt" ]; then
        if grep -qx 'FPGA PASS' "$log" && ! grep -q 'FAIL' "$log"; then result=PASS; fi
    else
        note=" (negative test: wrong expected character $corrupt is caught)"
        if grep -qx 'FPGA FAIL' "$log" &&
           grep -q "^FAIL run 1: text differs at character $corrupt " "$log"; then
            result=PASS
        fi
    fi
    printf '%-7s %-7s %s\n' "$design" "$prog" "$result$note" > "$sim/$name.result"
}

# The simulations are independent; leave some processors for other work.
jobs=$(( $(getconf _NPROCESSORS_ONLN) - 2 ))
if [ "$jobs" -lt 1 ]; then jobs=1; elif [ "$jobs" -gt 8 ]; then jobs=8; fi

list=
for design in rtl synth routed; do
    for prog in fib sort primes bus trap done; do list+="$design $prog"$'\n'; done
    list+="$design fib 7"$'\n'
done

export out sim cells
export -f run
printf '%s' "$list" | xargs -P "$jobs" -L 1 bash -euo pipefail -c 'run "$@"' _

# Report in a fixed order. A missing result counts as a failure.
failed=0
summary=
while read -r design prog corrupt; do
    name=$design-$prog${corrupt:+-corrupt}
    line=$(cat "$sim/$name.result" 2>/dev/null || echo "$name: FAIL (no result)")
    summary+=$line$'\n'
    if [ -z "$corrupt" ] || [[ $line == *FAIL* ]]; then
        echo "== $name"
        cat "$sim/$name.log" || true
    fi
    if [[ $line != *PASS* ]]; then failed=1; fi
done < <(printf '%s' "$list")

echo
echo "$summary"
if [ "$failed" = 0 ]; then echo "GATESIM PASS"; else echo "GATESIM FAIL"; exit 1; fi

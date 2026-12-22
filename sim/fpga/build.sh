#!/usr/bin/env bash
# Build the iCEBreaker bitstreams: compile each program, synthesise, place and
# route, pack, and report. See docs/fpga.md sections 8 and 10.
#
# Results in build/fpga/: NAME.bin per program, proofchip.bin (= fib.bin),
# report.txt, and the netlists that run-gatesim.sh simulates.
# Exits non-zero if any step fails or timing is not met at 12 MHz.
set -euo pipefail
cd "$(dirname "$0")/../.."

programs="fib sort primes"        # demo programs
tests="bus trap done"                  # hardware tests, sim/fpga/test_NAME.c
mhz=12
seed=1
out=build/fpga

cross=
for p in riscv64-elf- riscv64-unknown-elf-; do
    if command -v "${p}gcc" >/dev/null; then cross=$p; break; fi
done
if [ -z "$cross" ]; then
    echo "error: need riscv64-elf-gcc (macOS) or riscv64-unknown-elf-gcc (Debian)" >&2
    exit 1
fi
for t in yosys nextpnr-ice40 icepack icetime icebox_vlog python3; do
    command -v "$t" >/dev/null || { echo "error: $t not found" >&2; exit 1; }
done

# The Homebrew icestorm puts the chip database where icetime does not look.
chipdb=$(dirname "$(command -v icetime)")/../share/icestorm/chipdb/chipdb-5k.txt
if [ ! -f "$chipdb" ]; then chipdb=; fi

# The programs are built in parallel; leave some processors for other work.
jobs=$(( $(getconf _NPROCESSORS_ONLN) - 2 ))
if [ "$jobs" -lt 1 ]; then jobs=1; elif [ "$jobs" -gt 5 ]; then jobs=5; fi

# Start clean, so that a failed build cannot leave old results behind.
rm -rf "$out"
mkdir -p "$out"

# compile NAME SOURCE...: writes NAME.elf, NAME.dis and the RAM image NAME.hex
compile() {
    local name=$1; shift
    "${cross}gcc" -march=rv32i -mabi=ilp32 -O1 -Wall -Wextra -Werror \
        -ffreestanding -nostdlib -nostartfiles -static -Wl,--build-id=none \
        -Isim/fpga -T sim/fpga/link.ld -o "$out/$name.elf" \
        sim/fpga/crt0.S sim/fpga/uart.c "$@"
    "${cross}objdump" -d "$out/$name.elf" > "$out/$name.dis"
    "${cross}objcopy" -O binary "$out/$name.elf" "$out/$name.rawbin"
    python3 sim/fpga/mkimage.py "$out/$name.rawbin" "$out/$name.hex"
}

# implement NAME: writes NAME.bin and the reports for the image NAME.hex
implement() {
    local base=$out/$1
    echo "== $1: synthesis"
    # keep_hierarchy keeps the core a separate module, so that proofs/equiv can
    # check the very netlist that is placed. Everything else is flattened.
    # -defer waits for IMAGE, so there is no default image to pick up by mistake.
    yosys -q -l "$base.yosys.log" -p "
        read_verilog rtl/proofchip_core.v rtl/fpga/uart_tx.v
        read_verilog -defer rtl/fpga/soc_ram.v rtl/fpga/proofchip_soc.v
        read_verilog -defer rtl/fpga/proofchip_icebreaker.v
        hierarchy -check -top proofchip_icebreaker -chparam IMAGE \"$base.hex\"
        setattr -mod -set keep_hierarchy 1 proofchip_core
        synth_ice40 -device u -top proofchip_icebreaker -json $base.json
        check -assert
        write_verilog -noattr $base.synth.v
        tee -q -o $base.stat.json stat -json"
    echo "== $1: place and route"
    # No --timing-allow-fail: nextpnr fails if the clock constraint is missed.
    nextpnr-ice40 --up5k --package sg48 --freq "$mhz" --seed "$seed" \
        --json "$base.json" --pcf rtl/fpga/icebreaker.pcf \
        --asc "$base.asc" --report "$base.pnr.json" --log "$base.pnr.log" --quiet
    icepack "$base.asc" "$base.bin"
    icetime ${chipdb:+-C "$chipdb"} -d up5k -P sg48 -p rtl/fpga/icebreaker.pcf -c "$mhz" -t \
        -r "$base.icetime.txt" "$base.asc" > "$base.icetime.log"
    icebox_vlog -s -n proofchip_icebreaker -d sg48 -p "$out/pins.pcf" \
        "$base.asc" | python3 sim/fpga/fix_ports.py > "$base.routed.v"
}

# icebox_vlog cannot parse set_io options; it only needs the pin names.
sed 's/ -pullup yes / /' rtl/fpga/icebreaker.pcf > "$out/pins.pcf"

for name in $programs; do
    compile "$name" "sim/programs/$name.c" "sim/fpga/report_$name.c"
done
for name in $tests; do
    compile "$name" "sim/fpga/test_$name.c"
done
export out mhz seed chipdb
export -f implement
# xargs fails if any of the builds fails.
printf '%s\n' $programs $tests |
    xargs -P "$jobs" -n 1 bash -euo pipefail -c 'implement "$1"' _
cp "$out/fib.bin" "$out/proofchip.bin"

# report.py runs on its own, so that its failure stops the build. Inside
# `{ ...; } || ...` bash would ignore set -e and lose it.
# shellcheck disable=SC2086
if ! python3 sim/fpga/report.py "$out" "$mhz" $programs $tests > "$out/figures.txt"; then
    cat "$out/figures.txt"
    echo "error: no valid resource and timing figures" >&2
    exit 1
fi
{
    echo "proofchip_icebreaker on iCE40 UP5K (SG48), constraint $mhz MHz, nextpnr seed $seed"
    echo "From synthesis, place and route and static timing. Not measured on a board."
    echo
    cat "$out/figures.txt"
    echo
    echo "LUT4, FF and carry count netlist cells. Fmax is the maximum clock frequency."
    echo "bus, trap and done are hardware tests, see run-gatesim.sh."
    echo
    yosys -V
    nextpnr-ice40 --version 2>&1
    "${cross}gcc" --version | head -n 1
} > "$out/report.partial"
# The report gets its final name only when it is complete.
mv "$out/report.partial" "$out/report.txt"
cat "$out/report.txt"

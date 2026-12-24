#!/usr/bin/env bash
# Build the Tang Nano 4K bitstream with the open-source Gowin flow:
# suite firmware -> yosys synth_gowin -> nextpnr-himbaechel (fixed seed)
# -> gowin_pack -> .fs. See docs/gowin.md sections 1, 3, 4 and 11.1.
#
# usage: sim/gowin/build.sh [--no-variants]
#
# Results in sim/build/gowin/ (git ignores it):
#   proofchip.fs            the bitstream to load (suite firmware, UNIT_LOG2 22)
#   proofchip.json          synthesis netlist that nextpnr places (core kept
#                           as its own module, keep_hierarchy)
#   proofchip.synth.v       the same netlist as Verilog
#   proofchip.pnr.json      routed netlist written back by nextpnr --write
#   proofchip.report.json   nextpnr utilisation and timing report
#   proofchip.pnr.log       nextpnr log (critical path, Fmax)
#   proofchip.stat.json     yosys cell counts
#   suite.hex, suite_break2.hex, suite_trap.hex   RAM images (+ .elf, .dis)
#   report.txt              utilisation and timing summary
# Variants for the negative gate-level tests, unless --no-variants:
#   suite_break2.*, suite_trap.*   same flow, firmware that reports FAIL sort
#                           (2 pulses) or traps (4 pulses), UNIT_LOG2 $VARIANT_UNIT_LOG2
#                           (default 12) so the blink code is short to simulate.
#                           These are for simulation; they are not shipped.
# Bench options (environment), both for the board bring-up (docs/bench.md):
#   UART_PIN=N        put UART_TX on FPGA pin N instead of 47 (for example 42,
#                     if pin 47 turns out noisy). The pin moves in a copy of the
#                     CST; the logic and the netlist the proofs check are unchanged.
#   LED_ACTIVE_LOW=0  the on-board LED is active high (default 1, active low).
#                     This changes the LED driver, so rerun proofs/equiv-gowin.
# Exits non-zero if any step fails, an IO is unconstrained, or the routed
# Fmax is below 27 MHz.
set -euo pipefail
cd "$(dirname "$0")/../.."

variants=1
case "${1:-}" in
    "") ;;
    --no-variants) variants=0 ;;
    *) echo "usage: $0 [--no-variants]" >&2; exit 2 ;;
esac

mhz=27
seed=1
device=GW1NSR-LV4CQN48PC6/I5
family=GW1NS-4
cst=rtl/gowin/tangnano4k.cst
out=sim/build/gowin
uart_pin=${UART_PIN:-47}
led_active_low=${LED_ACTIVE_LOW:-1}
case "$uart_pin" in ''|*[!0-9]*) echo "error: UART_PIN must be a pin number" >&2; exit 2 ;; esac
case "$led_active_low" in 0|1) ;; *) echo "error: LED_ACTIVE_LOW must be 0 or 1" >&2; exit 2 ;; esac
variant_unit=${VARIANT_UNIT_LOG2:-12}

cross=
for p in riscv64-elf- riscv64-unknown-elf-; do
    if command -v "${p}gcc" >/dev/null; then cross=$p; break; fi
done
if [ -z "$cross" ]; then
    echo "error: need riscv64-elf-gcc (macOS) or riscv64-unknown-elf-gcc (Debian)" >&2
    exit 1
fi
for t in yosys nextpnr-himbaechel gowin_pack python3; do
    command -v "$t" >/dev/null || { echo "error: $t not found" >&2; exit 1; }
done

# sha256 FILE: shasum on macOS, sha256sum on Linux images without perl.
sha256() {
    if command -v sha256sum >/dev/null; then sha256sum "$@"; else shasum -a 256 "$@"; fi
}

# Start clean, so that a failed build cannot leave old results behind.
rm -rf "$out"
mkdir -p "$out"
if [ "$uart_pin" != 47 ]; then
    sed 's/^IO_LOC  "UART_TX" 47;/IO_LOC  "UART_TX" '"$uart_pin"';/' rtl/gowin/tangnano4k.cst > "$out/tangnano4k.cst"
    grep -q "^IO_LOC  \"UART_TX\" $uart_pin;" "$out/tangnano4k.cst" ||
        { echo "error: could not move UART_TX to pin $uart_pin" >&2; exit 1; }
    cst=$out/tangnano4k.cst
    echo "== UART_TX on pin $uart_pin (CST copy $cst)"
fi

# compile NAME CFLAGS...: the suite firmware as NAME.elf, NAME.dis, NAME.hex.
# The M2 programs and reports are compiled unchanged; -D gives their symbols
# unique names (sort.c and primes.c both define out[] and main).
compile() {
    local name=$1; shift
    local obj=$out/obj-$name
    local cc=("${cross}gcc" -march=rv32i -mabi=ilp32 -O1 -Wall -Wextra -Werror
              -ffreestanding -nostdlib -nostartfiles -static -Isim/fpga "$@")
    mkdir -p "$obj"
    "${cc[@]}" -c -o "$obj/fib.o"      sim/programs/fib.c    -Dmain=fib_main
    "${cc[@]}" -c -o "$obj/sort.o"     sim/programs/sort.c   -Dmain=sort_main   -Dout=sort_out
    "${cc[@]}" -c -o "$obj/primes.o"   sim/programs/primes.c -Dmain=primes_main -Dout=primes_out
    "${cc[@]}" -c -o "$obj/r_fib.o"    sim/fpga/report_fib.c    -Dreport=report_fib
    "${cc[@]}" -c -o "$obj/r_sort.o"   sim/fpga/report_sort.c   -Dreport=report_sort   -Dout=sort_out
    "${cc[@]}" -c -o "$obj/r_primes.o" sim/fpga/report_primes.c -Dreport=report_primes -Dout=primes_out
    "${cc[@]}" -c -o "$obj/uart.o"     sim/fpga/uart.c
    "${cc[@]}" -c -o "$obj/suite.o"    sim/gowin/suite.c
    "${cc[@]}" -c -o "$obj/crt0.o"     sim/gowin/crt0.S
    "${cc[@]}" -Wl,--build-id=none -T sim/fpga/link.ld -o "$out/$name.elf" \
        "$obj/crt0.o" "$obj/suite.o" "$obj/uart.o" "$obj"/r_*.o \
        "$obj/fib.o" "$obj/sort.o" "$obj/primes.o"
    "${cross}objdump" -d "$out/$name.elf" > "$out/$name.dis"
    "${cross}objcopy" -O binary "$out/$name.elf" "$out/$name.rawbin"
    python3 sim/fpga/mkimage.py "$out/$name.rawbin" "$out/$name.hex"
}

# implement NAME IMAGE UNIT_LOG2: synthesis, place and route, pack.
implement() {
    local base=$out/$1 image=$out/$2.hex unit=$3
    [ -s "$image" ] || { echo "error: $image missing or empty" >&2; return 1; }
    echo "== $1: synthesis ($2.hex, UNIT_LOG2 $unit)"
    # -nolutram: GW1NS-4 has no bels for RAM16SDP4 (docs/gowin.md section 1).
    # keep_hierarchy keeps the core a separate module, so that the proof can
    # check the netlist that is placed. -defer waits for IMAGE.
    yosys -q -l "$base.yosys.log" -p "
        read_verilog rtl/proofchip_core.v rtl/fpga/uart_tx.v rtl/gowin/led_report.v
        read_verilog -defer rtl/fpga/soc_ram.v rtl/fpga/proofchip_soc.v
        read_verilog -defer rtl/gowin/proofchip_tangnano4k.v
        hierarchy -check -top proofchip_tangnano4k -chparam IMAGE \"$image\" -chparam UNIT_LOG2 $unit -chparam LED_ACTIVE_LOW $led_active_low
        setattr -mod -set keep_hierarchy 1 proofchip_core
        synth_gowin -nolutram -top proofchip_tangnano4k -json $base.json
        check -assert
        write_verilog -noattr $base.synth.v
        tee -q -o $base.stat.json stat -json"
    echo "== $1: place and route"
    # No --timing-allow-fail; report.py also checks Fmax.
    nextpnr-himbaechel --device "$device" --vopt family="$family" \
        --vopt cst="$cst" --freq "$mhz" --seed "$seed" \
        --json "$base.json" --write "$base.pnr.json" \
        --report "$base.report.json" --log "$base.pnr.log" --quiet
    # nextpnr itself fails on a port the CST does not constrain. A CST name
    # that matches no port is only an Info line ("Cell NAME not found"; the
    # O_hpram_* lines are nextpnr's own names for the in-package PSRAM), so
    # check the CST's own names here, and any warning about constraints.
    local cst_name
    for cst_name in $(sed -n 's/^IO_LOC *"\([^"]*\)".*/\1/p' "$cst"); do
        if grep -F "Cell $cst_name not found" "$base.pnr.log"; then
            echo "error: $1: $cst names $cst_name, which is not a port" >&2
            return 1
        fi
    done
    if grep -iE "warning:.*(constrain|cst|IO_LOC|IO_PORT)" "$base.pnr.log"; then
        echo "error: $1: IO constraint warning in $base.pnr.log" >&2
        return 1
    fi
    echo "== $1: pack"
    # --mspi_as_gpio frees pin 47 (MSPI_DO) for UART_TX, as apicula's example.
    gowin_pack -d "$family" --mspi_as_gpio -o "$base.fs" "$base.pnr.json"
}

compile suite
compile suite_break2 -DSUITE_BREAK=2
compile suite_trap -DSUITE_TRAP

export out mhz seed device family cst led_active_low
export -f implement
names=(proofchip)
jobs=("proofchip suite 22")
if [ "$variants" = 1 ]; then
    names+=(suite_break2 suite_trap)
    jobs+=("suite_break2 suite_break2 $variant_unit" "suite_trap suite_trap $variant_unit")
fi
# xargs fails if any of the builds fails.
printf '%s\n' "${jobs[@]}" |
    xargs -P 3 -L 1 bash -euo pipefail -c 'implement "$1" "$2" "$3"' _

# report.py runs on its own, so that its failure stops the build.
if ! python3 sim/gowin/report.py "$out" "$mhz" "${names[@]}" > "$out/figures.txt"; then
    cat "$out/figures.txt"
    echo "error: no valid resource and timing figures, or timing not met" >&2
    exit 1
fi
{
    echo "proofchip_tangnano4k on $device ($family), constraint $mhz MHz, nextpnr seed $seed"
    echo "From synthesis, place and route and nextpnr's timing model. Not measured on a board."
    echo
    cat "$out/figures.txt"
    echo
    echo "UART_TX pin $uart_pin, LED_ACTIVE_LOW $led_active_low"
    echo "proofchip.fs is the bitstream to load (suite firmware, LED unit 2^22 cycles)."
    [ "$variants" = 1 ] && echo "suite_break2 and suite_trap are simulation variants (LED unit 2^$variant_unit), not for the board."
    echo
    echo "sha256:"
    for n in "${names[@]}"; do (cd "$out" && sha256 "$n.fs"); done
    echo
    yosys -V
    echo "nextpnr-himbaechel $(nextpnr-himbaechel --version 2>&1 | head -n 1)"
    # gowin_pack is a Python script; ask its own interpreter for the version.
    packpy=$(head -n 1 "$(command -v gowin_pack)" | sed -n 's/^#! *//p')
    echo "apicula (gowin_pack) $(${packpy:-python3} -c 'import importlib.metadata as m; print(m.version("apycula"))' 2>/dev/null || echo unknown)"
    "${cross}gcc" --version | head -n 1
} > "$out/report.partial"
mv "$out/report.partial" "$out/report.txt"
cat "$out/report.txt"
echo "bitstream: $out/proofchip.fs"

#!/usr/bin/env bash
# Compile sim/programs/fib.c for RV32I and run it on proofchip_core.
# Exits 0 only if the testbench prints PROGRAM PASS.
# Extra arguments go to the simulation, e.g. +corrupt=7 (see docs/programs.md).
set -euo pipefail
cd "$(dirname "$0")/.."

cross=
for p in riscv64-elf- riscv64-unknown-elf-; do
    if command -v "${p}gcc" >/dev/null; then cross=$p; break; fi
done
if [ -z "$cross" ]; then
    echo "error: need riscv64-elf-gcc (macOS) or riscv64-unknown-elf-gcc (Debian)" >&2
    exit 1
fi
for t in iverilog vvp; do
    command -v "$t" >/dev/null || { echo "error: $t not found" >&2; exit 1; }
done

out=sim/build
elf=$out/fib.elf
mkdir -p "$out"

"${cross}gcc" -march=rv32i -mabi=ilp32 -O1 -Wall -Wextra -Werror \
    -ffreestanding -nostdlib -nostartfiles -static -Wl,--build-id=none \
    -T sim/programs/link.ld -o "$elf" sim/programs/crt0.S sim/programs/fib.c
"${cross}objcopy" -O verilog "$elf" "$out/fib.hex"
"${cross}objdump" -d "$elf" > "$out/fib.dis"

symbol() { "${cross}nm" "$elf" | awk -v s="$1" '$3 == s { print $1 }'; }
fib_addr=$(symbol fib)
halt_addr=$(symbol _halt)

iverilog -g2005 -Wall -DRISCV_FORMAL -o "$out/prog" sim/tb_prog.v rtl/proofchip_core.v
vvp -n "$out/prog" "+image=$out/fib.hex" "+fib_addr=$fib_addr" \
    "+halt_addr=$halt_addr" "$@" | tee "$out/prog.log"
grep -qx 'PROGRAM PASS' "$out/prog.log"

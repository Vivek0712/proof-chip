#!/usr/bin/env bash
# Build the RV32I programs for proofchip_f2 into sim/f2/build/:
#   NAME.elf, NAME.bin and NAME.hex (one 32-bit word per line), and
#   symbols.txt with the addresses the testbench needs.
# With --update-svh, also regenerate the fib image used by the HDK test.
set -euo pipefail
cd "$(dirname "$0")/../.."

cross=
for p in riscv64-elf- riscv64-unknown-elf-; do
    if command -v "${p}gcc" >/dev/null; then cross=$p; break; fi
done
if [ -z "$cross" ]; then
    echo "error: need riscv64-elf-gcc (macOS) or riscv64-unknown-elf-gcc (Debian)" >&2
    exit 1
fi

out=sim/f2/build
mkdir -p "$out"

build() {   # name source
    "${cross}gcc" -march=rv32i -mabi=ilp32 -O1 -Wall -Wextra -Werror \
        -ffreestanding -nostdlib -nostartfiles -static -Wl,--build-id=none \
        -T sim/programs/link.ld -o "$out/$1.elf" sim/f2/crt0.S "$2"
    "${cross}objcopy" -O binary "$out/$1.elf" "$out/$1.bin"
    python3 sim/f2/mkimage.py "$out/$1.bin" "$out/$1.hex"
}
symbol() {  # name symbol
    "${cross}nm" "$out/$1.elf" | awk -v s="$2" '$3 == s { print $1; n++ } END { exit n != 1 }'
}

build fib       sim/programs/fib.c
build sort      sim/programs/sort.c
build primes    sim/programs/primes.c
build test_mmio sim/f2/test_mmio.S

{
    echo "fib_array=$(symbol fib fib)"
    echo "sort_array=$(symbol sort out)"
    echo "primes_array=$(symbol primes out)"
    for p in fib sort primes test_mmio; do echo "${p}_halt=$(symbol $p _halt)"; done
} > "$out/symbols.txt"

if [ "${1:-}" = --update-svh ]; then
    python3 sim/f2/mkimage.py "$out/fib.bin" rtl/f2/verif/tests/fib_image.svh \
        --svh fib "$(symbol fib fib)" "$(symbol fib _halt)"
fi

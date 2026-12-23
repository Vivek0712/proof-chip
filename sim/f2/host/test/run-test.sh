#!/usr/bin/env bash
# Run proofchip_run.c against a Verilator model of proofchip_f2 and check its
# exit codes and output. No SDK and no FPGA are involved.
set -euo pipefail
cd "$(dirname "$0")/../../../.."
out=sim/f2/build
host=sim/f2/host

sim/f2/build-programs.sh
"${CC:-cc}" -std=gnu11 -Wall -Wextra -Werror -g -c -I$host/test -o "$out/proofchip_run.o" $host/proofchip_run.c
verilator --cc --exe --build -j 2 -Wno-fatal -Wno-lint --top-module proofchip_f2 \
    --Mdir "$out/host_obj" -o proofchip_run_sim -CFLAGS "-I$PWD/$host/test" \
    rtl/f2/proofchip_f2.v rtl/f2/f2_axil_slave.v rtl/f2/f2_ram.v rtl/proofchip_core.v \
    "$PWD/$host/test/sim_device.cpp" "$PWD/$out/proofchip_run.o" > "$out/host_build.log" 2>&1 ||
    { cat "$out/host_build.log" >&2; exit 1; }

printf '0000006f\n' > "$out/loop.hex"          # j .
printf '00000000\n' > "$out/illegal.hex"
printf 'xyz\n'      > "$out/notes.hex"
: > "$out/empty.bin"
head -c 65540 /dev/zero > "$out/big.bin"
cp "$out/fib.bin" "$out/fib.dat"

bad=0
t() {   # description, expected exit code, expected text, arguments...
    local what=$1 want=$2 text=$3 rc=0
    shift 3
    "$out/host_obj/proofchip_run_sim" "$@" > "$out/host.log" 2>&1 || rc=$?
    if [ "$rc" != "$want" ] || ! grep -qF -- "$text" "$out/host.log" ||
       { grep -q 'sim: detach' "$out/host.log" &&
         ! grep -qx 'sim: detach with CONTROL=1' "$out/host.log"; }; then
        echo "FAIL $what: exit $rc, expected $want and \"$text\""
        cat "$out/host.log"
        bad=1
    else
        echo "ok   $what"
    fi
}
sym() { sed -n "s/^$1=/0x/p" "$out/symbols.txt"; }

t "fib .hex"             0 'a0:       359945'  --expect-a0 359945 "$out/fib.hex"
t "fib .bin"             0 'cycles:   2039'    --slot 0 --expect-a0 0x57e09 "$out/fib.bin"
t "sort"                 0 '= 99 (0x00000063)' --expect-a0 32 --dump "$(sym sort_array):12" "$out/sort.bin"
t "primes"               0 '= 97 (0x00000061)' --expect-a0 25 --dump "$(sym primes_array):25" "$out/primes.bin"
t "wrong --expect-a0"    1 'FAIL: a0 is not'   --expect-a0 359946 "$out/fib.bin"
t "illegal instruction"  1 'HALTED TRAPPED'    "$out/illegal.hex"
t "bus error"            1 'BUS_ERR'           "$out/test_mmio.bin"
t "endless loop"         1 'no halt within'    --timeout-ms 100 "$out/loop.hex"
t "bad hex line"         2 'line 1'            "$out/notes.hex"
t "empty file"           2 'is empty'          "$out/empty.bin"
t "image too large"      2 'larger than'       "$out/big.bin"
t "missing file"         2 'No such file'      "$out/none.bin"
t "unknown file type"    2 'must end in'       "$out/fib.dat"
t "no arguments"         2 'usage:'
t "bad slot"             2 'usage:'            --slot 8 "$out/fib.bin"
t "bad dump range"       2 'usage:'            --dump 0xfffc:2 "$out/fib.bin"
SIM_FAULT=noafi   t "no AFI"             2 'no AFI is loaded'  "$out/fib.bin"
SIM_FAULT=badmem  t "memory read-back"   2 'memory at 0x00014' "$out/fib.bin"
SIM_FAULT=readerr t "read error"         2 'simulated error'   "$out/fib.bin"

[ "$bad" = 0 ] && echo "host test: PASS (simulated device, not an FPGA)"
exit "$bad"

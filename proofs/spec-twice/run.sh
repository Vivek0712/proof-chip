#!/usr/bin/env bash
# Track B of M4, the part that needs no Rattle: sort4 on proofchip_core.
# What the results mean, and what they do not cover: docs/m4.md, sections 1 and 7.
#
# Usage: proofs/spec-twice/run.sh
# Checks, with one PASS or FAIL line each:
#   rom      rv/sort4.hex is what rv/sort4.S assembles to; the proof uses this binary
#   prove    SBY, every input symbolic: halts within 78 cycles, and the outputs meet the specification
#   prove2   the same with a second engine, ABC, that shares no solver with the first
#   cover    every cover case is reached, so the proof is not vacuous
#   bug_*    binaries with a planted bug are rejected, by the assertion that the bug breaks.
#            bug_lost2 is bug_lost with the second engine.
#   vectors  vectors/vectors.txt is what vectors/gen.py makes
#   agree    the AnTT and SystemVerilog specifications give the same verdicts, and Rattle's sort4 and
#            the core give the same outputs. The Rattle side is vectors/rattle.txt, made by box.sh.
# Environment: RTL (default rtl/proofchip_core.v), OUT (default sim/build/m4-spec-twice),
#              LIMIT (seconds for each SBY run, default 1800)
# Exit 0 only if every line is PASS.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
RTL="${RTL:-$ROOT/rtl/proofchip_core.v}"
OUT="${OUT:-$ROOT/sim/build/m4-spec-twice}"
LIMIT="${LIMIT:-1800}"
[ $# = 0 ] || { sed -n '2,18p' "$0"; exit 2; }
[ -f "$RTL" ] || { echo "error: no core at $RTL" >&2; exit 2; }
cross=""
for p in riscv64-elf- riscv64-unknown-elf- riscv32-unknown-elf-; do
  if command -v "${p}gcc" >/dev/null; then cross=$p; break; fi
done
[ -n "$cross" ] || { echo "error: no RISC-V GCC" >&2; exit 2; }
mkdir -p "$OUT"; rm -f "$OUT"/*.status "$OUT"/*.out "$OUT"/*.hex "$OUT"/sv.txt

bad=0
result() {   # result NAME 0|1 TEXT
  if [ "$2" = 0 ]; then echo "PASS  $1: $3"; else echo "FAIL  $1: $3"; bad=1; fi
}

build() {   # build NAME [GCC_FLAG]: OUT/NAME.hex and OUT/NAME.v; prints the number of instructions
  "${cross}gcc" -march=rv32i -mabi=ilp32 -nostdlib -nostartfiles -Wl,-Ttext=0 -Wl,--build-id=none \
    ${2:+"$2"} -o "$OUT/$1.elf" "$HERE/rv/sort4.S"
  "${cross}objcopy" -O binary -j .text "$OUT/$1.elf" "$OUT/$1.bin"
  python3 "$HERE/rv/mkrom.py" "$OUT/$1.bin" "$OUT/$1.hex" "$OUT/$1.v"
}

run_sby() {   # run_sby NAME ROM.v N MODE ENGINE...: OUT/NAME.status and OUT/NAME.seconds
  local name="$1" rom="$2" n="$3" mode="$4" start; shift 4
  cat > "$OUT/$name.sby" <<END
[options]
mode $mode
depth $((2 * n + 5))
timeout $LIMIT
[engines]
$*
[script]
read_verilog proofchip_core.v
read_verilog rom.v
read_verilog -sv -formal sort4_props.sv
chparam -set N $n sort4_props
prep -flatten -top sort4_props
memory_map
opt -full
[files]
proofchip_core.v $RTL
rom.v $rom
$HERE/rv/sort4_props.sv
$HERE/rv/sort4_spec.svh
END
  start=$(date +%s)
  sby -f -d "$OUT/$name" "$OUT/$name.sby" > "$OUT/$name.out" 2>&1 || true
  echo $(($(date +%s) - start)) > "$OUT/$name.seconds"
  cut -d' ' -f1 "$OUT/$name/status" > "$OUT/$name.status" 2>/dev/null || echo ERROR > "$OUT/$name.status"
}

echo "core   $(shasum -a 256 "$RTL" | cut -d' ' -f1)"
echo "tools  $(yosys -V | cut -d'(' -f1), $(sby --version), Bitwuzla $(bitwuzla --version), $("${cross}gcc" --version | head -1)"

N=$(build good)
r=0; cmp -s "$OUT/good.hex" "$HERE/rv/sort4.hex" || r=1
result rom $r "$N instructions, SHA-256 of sort4.hex $(shasum -a 256 "$HERE/rv/sort4.hex" | cut -c1-16)"

# NAME:MACRO:ASSERTION, where ASSERTION is the one that has to fail
BUGS="signed:BUG_SIGNED:a_ascending network:BUG_NETWORK:a_ascending
lost:BUG_LOST:a_same address:BUG_ADDRESS:a_accesses"

run_sby prove  "$OUT/good.v" "$N" bmc   smtbmc bitwuzla &
run_sby prove2 "$OUT/good.v" "$N" bmc   abc bmc3 &
run_sby cover  "$OUT/good.v" "$N" cover smtbmc bitwuzla &
for b in $BUGS; do
  IFS=: read -r name macro _ <<< "$b"
  n=$(build "bug_$name" "-D$macro")
  run_sby "bug_$name" "$OUT/bug_$name.v" "$n" bmc smtbmc bitwuzla &
  if [ "$name" = lost ]; then run_sby bug_lost2 "$OUT/bug_lost.v" "$n" bmc abc bmc3 & fi
done
V="$HERE/vectors"
iverilog -g2012 -I "$HERE/rv" -o "$OUT/tb_vectors" "$RTL" "$HERE/rv/tb_vectors.sv"
vvp -n "$OUT/tb_vectors" "+rom=$HERE/rv/sort4.hex" "+vectors=$V/vectors.txt" "+out=$OUT/sv.txt" \
  > "$OUT/tb_vectors.out" 2>&1 && echo PASS > "$OUT/tb_vectors.status" &
wait

report() {   # report NAME TEXT
  local s r=1; s=$(cat "$OUT/$1.status"); [ "$s" != PASS ] || r=0
  result "$1" $r "$2: $s, $(cat "$OUT/$1.seconds") s"
}
report prove  "halts within $((2 * N)) cycles, outputs meet the specification (Bitwuzla)"
report prove2 "the same (ABC bmc3)"
report cover  "every cover case is reached"
for b in $BUGS lost2:BUG_LOST:a_same; do
  IFS=: read -r name _ want <<< "$b"
  s=$(cat "$OUT/bug_$name.status")
  got=$(grep -ohE 'a_(halts|at_ebreak|accesses|ascending|same)' "$OUT/bug_$name.out" | sort -u | tr '\n' ' ' || true)
  r=1
  if [ "$s" = FAIL ]; then case " $got" in *" $want "*) r=0 ;; esac; fi
  result "bug_$name" $r "planted bug: $s (FAIL expected), failed assertion: ${got:-none }, $(cat "$OUT/bug_$name.seconds") s"
done

r=0; python3 "$V/gen.py" > "$OUT/vectors.out"; cmp -s "$OUT/vectors.out" "$V/vectors.txt" || r=1
result vectors $r "$(wc -l < "$OUT/vectors.out" | tr -d ' ') vectors, SHA-256 $(shasum -a 256 "$OUT/vectors.out" | cut -c1-16)"
r=0; [ -f "$OUT/tb_vectors.status" ] || r=1
python3 "$V/compare.py" "$V/vectors.txt" "$OUT/sv.txt" "$V/rattle.txt" > "$OUT/agree.out" 2>&1 || r=1
result agree $r "$(tail -1 "$OUT/agree.out")"

[ "$bad" = 0 ] || { echo "spec-twice: NOT OK, see the .out files in $OUT" >&2; exit 1; }
echo "spec-twice: PASS"

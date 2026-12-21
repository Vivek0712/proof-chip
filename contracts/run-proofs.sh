#!/usr/bin/env bash
# Frozen gate: proves the core in rtl/ against riscv-formal's RV32I specification.
# Owner-only (contracts/). Agents may not edit this file, checks.cfg or the pinned commit.
# Usage: contracts/run-proofs.sh [jobs] [solver]    exit 0 only if every generated check PASSes.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
JOBS="${1:-$(getconf _NPROCESSORS_ONLN)}"
SOLVER="${2:-bitwuzla}"
RVF_COMMIT=c992aa61fdfe0846c5ed90324c596202a1c69b76
B="$ROOT/build/riscv-formal"
if [ ! -d "$B/.git" ]; then
  git clone -q https://github.com/YosysHQ/riscv-formal.git "$B"
fi
git -C "$B" checkout -q "$RVF_COMMIT"
C="$B/cores/proofchip"
rm -rf "$C"; mkdir -p "$C/rtl"
cp "$ROOT/contracts/checks.cfg" "$C/checks.cfg"
sed -i.bak "s/^solver .*/solver $SOLVER/" "$C/checks.cfg"
cp "$ROOT/proofs/wrapper.sv" "$C/wrapper.sv"
cp "$ROOT"/rtl/*.v "$C/rtl/"
cd "$C"
python3 ../../checks/genchecks.py >/dev/null
make -k -C checks -j"$JOBS" >/dev/null 2>&1 || true
total=0; pass=0; : > "$ROOT/build/proof-status.txt"
for d in checks/*/; do
  n=$(basename "$d"); s=$(cut -d' ' -f1 "$d/status" 2>/dev/null || echo MISSING)
  echo "$n $s" >> "$ROOT/build/proof-status.txt"; total=$((total+1)); [ "$s" = PASS ] && pass=$((pass+1))
done
echo "proofs: $pass/$total PASS"
[ "$total" -gt 0 ] && [ "$pass" -eq "$total" ]

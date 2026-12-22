#!/usr/bin/env bash
# Reviewer's extra checks (not the gate). Run from the repository root.
#   prove: unbounded (k-induction)   regs: BMC, 18 cycles  cover: vacuity check
# Then the three bugs docs/proofs.md lists as invisible to the gate, plus two
# reset/handshake bugs; each must FAIL.
set -uo pipefail
B=tests/review/build; mkdir -p "$B"
P="$PWD/tests/review/review_props.sv"
job() { # name rtl mode depth defines
  cat > "$B/$1.sby" <<SBY
[options]
mode $3
depth $4
[engines]
smtbmc bitwuzla
[script]
read_verilog -DRISCV_FORMAL core.v
read_verilog -sv -formal $5 review_props.sv
prep -top review_props
[files]
core.v $PWD/$2
$P
SBY
  (cd "$B" && sby -f "$1.sby" > "$1.log" 2>&1); echo "$1: $(cat "$B/$1/status" 2>/dev/null || echo MISSING)"
}
R=rtl/proofchip_core.v
job prove $R prove 3 ""
job regs  $R bmc 18 "-DREGS"
job cover $R cover 16 "-DREGS"
mut() { # name from to
  python3 - "$R" "$B/$1.v" "$2" "$3" <<'PY'
import sys
s = open(sys.argv[1]).read(); assert s.count(sys.argv[3]) == 1, sys.argv[3]
open(sys.argv[2], "w").write(s.replace(sys.argv[3], sys.argv[4]))
PY
  job "mut_$1" "$B/$1.v" bmc 12 ""
}
mut ecall_nop   "wire legal  = " "wire legal  = (insn_q == 32'h00000073) || "
mut fence_traps "is_store || is_fence ||" "is_store ||"
mut imem_addr   "assign imem_addr  = pc_q;" "assign imem_addr  = ~pc_q;"
mut rst_gate    "assign dmem_valid = !rst && " "assign dmem_valid = "
mut wmask_x     "(is_store && !trap) ? lanes" "(is_store && !trap && dmem_ready) ? lanes"

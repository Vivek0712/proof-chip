#!/usr/bin/env bash
# Breaks the compiler and the interpreter on purpose, one place at a time, and checks that the proof refuses
# each. It runs on the Rattle box, in a copy: this folder is not changed. A mutant takes some seconds.
# Usage: mutants.sh [FIRST [LAST]]      BAZEL_ARGS adds options, such as another --override_module=rattle=..
# Exit status: 0 if the unchanged copy passes its trial and every mutant is refused. A refusal can name
# an open goal, or a proof that no longer fits the changed code; the reason is printed.
set -euo pipefail
cd "$(dirname "$0")"
here=$PWD
copy="${MUTANTS_DIR:-$HOME/work/m4-mutants}"
first="${1:-1}"; last="${2:-99}"

# FILE | exact text, which occurs once | replacement | what it breaks
mutants=(
  'src/lib.rt|wrapping_add(2048)|wrapping_add(0)|LUI without rounding for a negative ADDI'
  'src/lib.rt|0x400 + 4 *|0x404 + 4 *|inputs one word too high'
  'src/lib.rt|emit(r, d + 1, out);|emit(r, d, out);|right operand overwrites the left one'
  'src/lib.rt|BinOp::Sar => (32, 5)|BinOp::Sar => (0, 5)|SRL in place of SRA'
  'src/lib.rt|11 + d, 10 + d, funct3|10 + d, 11 + d, funct3|operands swapped'
  'src/lib.rt|requires { need expr.now ≤ 21 }|requires { need expr.now ≤ 22 }|one register too many allowed'
  'src/machine.rt|wrapping_add(0x8000_0000) < y|wrapping_add(0) < y|SLT compares unsigned'
  'src/machine.rt|return 0;|return 1;|x0 reads as 1'
  'src/machine.rt|imm + 0xFFFF_F000|imm + 0xFFFF_E000|sign extension off by a bit'
  'src/machine.rt|return Outcome::Outside;|return Outcome::Stop;|store outside memory reported as a trap'
  'src/machine.rt|if m.pc % 4 != 0|if m.pc % 2 != 0|misaligned pc accepted'
)

rm -rf "$copy/src" "$copy/specs" "$copy/proofs"
mkdir -p "$copy"
cp -r MODULE.bazel BUILD.bazel .bazelversion src specs proofs "$copy/"
cd "$copy"

trial() {   # prints passed, refused or broken
  # shellcheck disable=SC2086
  bazel run --noshow_progress --ui_event_filters=-info --symlink_prefix=/ ${BAZEL_ARGS:-} //:rvc.dev > trial.log 2>&1 || true
  if grep -aq 'rvc passes its trial' trial.log; then echo passed
  elif grep -aqE 'has goals that its tactic|^error' trial.log; then echo refused
  else echo broken; fi
}

got=$(trial)
echo "unchanged: $got"
[ "$got" = passed ] || { tail -20 trial.log; exit 1; }

bad=0; ran=0
for i in "${!mutants[@]}"; do
  n=$((i + 1))
  if [ "$n" -lt "$first" ] || [ "$n" -gt "$last" ]; then continue; fi
  row=${mutants[$i]//'\|'/$'\x01'}
  IFS='|' read -r file old new why <<< "$row"
  old=${old//$'\x01'/|}; new=${new//$'\x01'/|}
  OLD=$old NEW=$new python3 -I - "$here/$file" "$copy/$file" <<'EOF'
import os, sys
text = open(sys.argv[1], encoding="utf-8").read()
if text.count(os.environ["OLD"]) != 1:
    sys.exit(f"mutant text occurs {text.count(os.environ['OLD'])} times in {sys.argv[1]}")
open(sys.argv[2], "w", encoding="utf-8").write(text.replace(os.environ["OLD"], os.environ["NEW"]))
EOF
  got=$(trial); ran=$((ran + 1))
  reason=$(grep -aE '^error' trial.log | head -1 | cut -c1-100 || true)
  echo "$n. $why: $got ($reason)"
  [ "$got" = refused ] || bad=$((bad + 1))
  cp "$here/$file" "$copy/$file"
done
echo "$ran mutants, $bad not refused"
[ "$bad" = 0 ] && [ "$ran" -gt 0 ]

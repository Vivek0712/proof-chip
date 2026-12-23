#!/usr/bin/env bash
# Track B of M4, the Rattle part. Runs only on the Rattle box (x86-64 Linux).
# Usage: proofs/spec-twice/box.sh [--negative]
#   1. refuses any way of skipping a proof in the crate's files
#   2. `bazel build //...`: proves sort4 and its verdict functions against specs/Lib.antt
#   3. writes vectors/rattle.txt: the AnTT side's verdicts, and Rattle's sort4, for vectors/vectors.txt
#   --negative: instead, checks that copies of the crate with a planted bug have open goals,
#               and that an unchanged copy has none. A copy stands in OUT, not in the crate.
# Copy vectors/rattle.txt back to the checkout; run.sh compares it with the SystemVerilog side.
# Environment: JOBS (default 4), OUT (default sim/build/m4-spec-twice-bugs)
# Exit 0 only if all of it succeeds.
set -euo pipefail
cd "$(dirname "$0")"
JOBS="${JOBS:-4}"
OUT="${OUT:-$PWD/../../sim/build/m4-spec-twice-bugs}"

if [ "${1:-}" = --negative ]; then
  mkdir -p "$OUT"
  cp MODULE.bazel "$OUT/"
  python3 - "$OUT" <<'END'
import pathlib, shutil, sys
out = pathlib.Path(sys.argv[1])
bugs = {
    "control": None,
    "network": ("    let (b, c) = order(b, c);\n", ""),
    "lost": ("    [a, b, c, d]\n}", "    [a, b, c, c]\n}"),
    "swapped": ("(a ^ change, b ^ change)", "(b ^ change, a ^ change)"),
    "strict": ("a <= b && b <= c", "a < b && b <= c"),
}
for name, change in bugs.items():
    for part in ("src", "specs", "proofs"):
        shutil.copytree(part, out / name / part, dirs_exist_ok=True)
    shutil.copy("BUILD.bazel", out / name)
    if change:
        source = out / name / "src/lib.rt"
        text = source.read_text()
        assert text.count(change[0]) == 1, name
        source.write_text(text.replace(*change))
END
  cd "$OUT"
  bad=0
  for name in control network lost swapped strict; do
    r=0; bazel run --jobs="$JOBS" "//$name:sort4.dev" > "$name.log" 2>&1 || r=$?
    goals=$(grep -oE 'goal [a-z_-]+, line [0-9]+|^error: [^:]*' "$name.log" | sort -u | tr '\n' ';' || true)
    if grep -q 'sort4 passes its trial' "$name.log"; then got=trial_passes
    elif [ $r != 0 ] && grep -qE '^found [0-9]+ error' "$name.log"; then got=rejected
    else got=unclear; fi
    want=rejected; [ "$name" != control ] || want=trial_passes
    if [ $got = $want ]; then echo "PASS  $name: $got  $goals"; else echo "FAIL  $name: $got  $goals"; bad=1; fi
  done
  exit $bad
fi

if grep -nE 'proved *=|unproved|axiom|assume' -r BUILD.bazel MODULE.bazel src specs proofs \
    verdicts/BUILD.bazel verdicts/src; then
  echo "FAIL  a file names a way to skip a proof" >&2; exit 1
fi
start=$(date +%s)
bazel build --jobs="$JOBS" //...
echo "PASS  bazel build //...: $(($(date +%s) - start)) s"
bazel-bin/verdicts/verdicts < vectors/vectors.txt > vectors/rattle.txt.new
[ "$(wc -l < vectors/rattle.txt.new)" = "$(wc -l < vectors/vectors.txt)" ]
mv vectors/rattle.txt.new vectors/rattle.txt
echo "PASS  vectors/rattle.txt: $(wc -l < vectors/rattle.txt) lines, SHA-256 $(sha256sum vectors/rattle.txt | cut -c1-16)"

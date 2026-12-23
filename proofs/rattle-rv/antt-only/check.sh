#!/usr/bin/env bash
# Checks specs/ and the proofs that need no Rattle goal, with AnTT alone (about 1 s).
# Works before Rattle is bootstrapped. It is a working aid: the verdict is `bazel build //...`.
# Usage, on the box: antt-only/check.sh [PROOF ...]   e.g. check.sh Machine Gen  for proofs/Machine.antt ..
# Such a file must not import RattleGenerated or a goal, and has no `mod NAME .. where` header.
# List them so that each comes after the ones it imports.
set -euo pipefail
cd "$(dirname "$0")/.."
R="${RATTLE:-$HOME/rattle}"
ANTT="${ANTT:-$R/rattle/build/cargo/release/antt}"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/src"
printf '{"name": "demo", "mounts": {"std": "%s/antt/lib", "native": "%s/antt/lib/native"}, "native-extensions": ["nat"]}\n' "$R" "$R" > "$T/antt-project.json"
add() {   # add FILE: rename the crate's modules to this project's
  sed -E 's/Rattle\.rvc\.(specs|crate\.proofs)\./demo./g; s/Rattle\.rvc\.types/demo.Types/g' "$1" > "$T/src/$(basename "$1")"
  echo "pub mod $(basename "$1" .antt)" >> "$T/src/Lib.antt"
}
add antt-only/Types.antt; add specs/RV32I.antt; add specs/Compile.antt; add specs/Interpret.antt; add antt-only/Check.antt
for p in "$@"; do add "proofs/$p.antt"; done
"$ANTT" check ${FLAGS:---no-cache} "$T/src"

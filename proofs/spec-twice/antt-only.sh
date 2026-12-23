#!/usr/bin/env bash
# Checks specs/Lib.antt and proofs/Sorting.antt with AnTT alone (about 1 s). A working aid for the
# Rattle box, also before Rattle is bootstrapped. The verdict is `bazel build //...`.
# Usage, on the box: antt-only.sh [ANTT_OPTIONS]    e.g. --allow-holes
set -euo pipefail
cd "$(dirname "$0")"
R="${RATTLE:-$HOME/rattle}"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir "$T/src"
printf '{"name": "demo", "mounts": {"std": "%s/antt/lib", "native": "%s/antt/lib/native"}, "native-extensions": ["nat"]}\n' "$R" "$R" > "$T/antt-project.json"
sed 's/Rattle\.sort4\.specs/demo.Spec/' specs/Lib.antt > "$T/src/Spec.antt"
sed 's/Rattle\.sort4\.specs/demo.Spec/' proofs/Sorting.antt > "$T/src/Sorting.antt"
printf 'pub mod Spec\npub mod Sorting\n' > "$T/src/Lib.antt"
"${ANTT:-$R/rattle/build/cargo/release/antt}" check "$@" "$T/src"

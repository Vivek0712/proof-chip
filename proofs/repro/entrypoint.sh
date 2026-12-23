#!/usr/bin/env bash
# Container entry point (installed as /usr/local/bin/reproduce by the Dockerfile).
#
#   reproduce [m2|m5|all] [reproduce.sh options]
#
# Makes a fresh clone of the repository and runs proofs/repro/reproduce.sh in it.
# The clone comes from /src if a checkout is mounted there (docker run -v
# "$PWD:/src:ro"), else from $PROOFCHIP_REPO. $PROOFCHIP_REF selects the branch,
# tag or commit (default: main; for a mounted checkout, its current HEAD).
# Results stay in /home/repro/proof-chip; mount a volume there to keep them.
set -euo pipefail
dest=/home/repro/proof-chip
cat /opt/PINNED
if [ -e "$dest/.git" ]; then
    echo "error: $dest already holds a clone; reproduce needs a fresh one" >&2
    exit 2
fi
if [ -d /src/.git ] || [ -f /src/.git ]; then
    # A mounted checkout may belong to another user id; git refuses it otherwise.
    git config --global --add safe.directory '*'
    ref=${PROOFCHIP_REF:-$(git -C /src rev-parse HEAD)}
    echo "cloning /src at $ref"
    git clone -q --no-local /src "$dest"
else
    ref=${PROOFCHIP_REF:-main}
    echo "cloning $PROOFCHIP_REPO at $ref"
    git clone -q "$PROOFCHIP_REPO" "$dest"
fi
git -C "$dest" checkout -q "$ref"
cd "$dest"
exec proofs/repro/reproduce.sh "$@"

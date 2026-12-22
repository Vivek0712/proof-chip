#!/usr/bin/env bash
# Create the HDK directory hdk/cl/examples/cl_proofchip in an aws-fpga clone:
# the HDK's own template, plus the design and test files of this repository
# (docs/f2.md section 9). Needs GNU sed, because create_new_cl.py does.
#
# Usage: make-cl-dir.sh <aws-fpga clone> [--update]
#   --update  the directory exists: copy our files into it again. Nothing is
#             deleted, so build results and other files stay.
set -euo pipefail

usage() { echo "usage: $0 <aws-fpga clone> [--update]" >&2; exit 2; }
[ $# = 1 ] || { [ $# = 2 ] && [ "$2" = --update ]; } || usage
[ -f "$1/hdk/cl/examples/create_new_cl.py" ] || { echo "error: $1 is not an aws-fpga clone" >&2; exit 2; }
update=${2:-}
aws=$(cd "$1" && pwd)
repo=$(cd "$(dirname "$0")/../.." && pwd)
cl=$aws/hdk/cl/examples/cl_proofchip

if [ -e "$cl" ]; then
    [ "$update" = --update ] || { echo "error: $cl exists; use --update to copy our files again" >&2; exit 1; }
else
    [ -z "$update" ] || { echo "error: $cl does not exist; run without --update" >&2; exit 1; }
    (cd "$aws" && python3 hdk/cl/examples/create_new_cl.py --new_cl_name cl_proofchip)
fi

# Every design/ file except headers goes into the simulation file list, and
# only its top level goes into the build. So: flat, and RTL only.
cp "$repo"/rtl/f2/*.sv "$repo"/rtl/f2/*.v "$repo"/rtl/f2/*.vh "$repo"/rtl/proofchip_core.v "$cl/design/"
cp "$repo"/rtl/f2/verif/*.sv "$repo"/rtl/f2/verif/*.svh "$cl/verif/tests/"
cp "$repo"/rtl/f2/verif/scripts/Makefile.tests "$cl/verif/scripts/"

for f in build/scripts/synth_cl_proofchip.tcl verif/scripts/Makefile verif/scripts/top.xsim.f \
         design/cl_proofchip.sv design/proofchip_core.v verif/tests/cl_proofchip_base_test.sv; do
    [ -f "$cl/$f" ] || { echo "error: $cl/$f is missing" >&2; exit 1; }
done
# The template has a test of the same name that checks nothing and passes.
cmp "$repo/rtl/f2/verif/cl_proofchip_base_test.sv" "$cl/verif/tests/cl_proofchip_base_test.sv" ||
    { echo "error: the HDK directory does not have this repository's test" >&2; exit 1; }
if grep -rl CL_TEMPLATE "$cl/build/scripts" "$cl/verif/scripts"; then
    echo "error: the files above still name CL_TEMPLATE" >&2
    exit 1
fi

echo "ready: $cl"
echo "from proof-chip commit $(git -C "$repo" rev-parse HEAD)"
[ -z "$(git -C "$repo" status --porcelain -- rtl)" ] || echo "warning: rtl/ has uncommitted changes"

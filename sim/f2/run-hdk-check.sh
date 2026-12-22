#!/usr/bin/env bash
# Checks on the Mac that need an aws-fpga clone but no Vivado:
#   1. Verilator lint of cl_proofchip.sv with the HDK's cl_ports.vh
#   2. cl_proofchip_base_test.sv against cl_proofchip.sv, with a stub for the
#      HDK's tb module (sim/f2/hdk_stub/tb.sv)
# This does not replace the owner's XSIM run.
# Usage: run-hdk-check.sh <aws-fpga clone>
set -euo pipefail
[ $# = 1 ] && [ -d "$1/hdk" ] || { echo "usage: $0 <aws-fpga clone>" >&2; exit 2; }
hdk=$(cd "$1/hdk" && pwd)
cd "$(dirname "$0")/../.."

out=sim/f2/build
mkdir -p "$out"
shell=$hdk/common/shell_stable/design
rtl=(rtl/f2/cl_proofchip.sv rtl/f2/proofchip_f2.v rtl/f2/f2_axil_slave.v rtl/f2/f2_ram.v
     rtl/proofchip_core.v "$shell/sh_ddr/sh_ddr.stub.sv")

verilator --lint-only -sv -I"$shell/interfaces" -Irtl/f2 "${rtl[@]}" --top-module cl_proofchip
echo "lint: no warnings"

# Verilator cannot resolve "tb." from the HDK's file-scope task, so use a copy
# of that header with the full path.
mkdir -p "$out/hdk_inc"
sed 's/!tb\./!stub_top.tb./' "$hdk/common/verif/include/common_base_test.svh" \
    > "$out/hdk_inc/common_base_test.svh"

verilator --binary --timing -j 2 -sv -Wno-fatal -Wno-lint -Wno-TIMESCALEMOD \
    -I"$shell/interfaces" -Irtl/f2 -Irtl/f2/verif/tests -I"$out/hdk_inc" \
    --Mdir "$out/hdk_obj" -o hdk_test --top-module stub_top \
    "$hdk/common/verif/tb/sv/tb_type_defines_pkg.sv" "${rtl[@]}" \
    sim/f2/hdk_stub/tb.sv rtl/f2/verif/tests/cl_proofchip_base_test.sv \
    > "$out/hdk_build.log" 2>&1 || { cat "$out/hdk_build.log" >&2; exit 1; }
"$out/hdk_obj/hdk_test" | tee "$out/hdk_test.log"
grep -qF '*** TEST PASSED ***' "$out/hdk_test.log"
echo "run-hdk-check: PASS (stub, not XSIM)"

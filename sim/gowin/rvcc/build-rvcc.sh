#!/usr/bin/env bash
# Bitstreams of proofchip_rvcc_tn4k, one per rvcc batch plus neg-rom (a batch 0
# with one code bit flipped, which must show FAIL 1 on the board). Same flow
# and flags as sim/gowin/build.sh. Fails if the routed Fmax is below 27 MHz.
set -euo pipefail
cd "$(dirname "$0")/../../.."
out=sim/build/gowin-rvcc
python3 sim/gowin/rvcc/mkbatches.py sim/m4/images "$out"
export out
one() {
    local tag=$1 n base=$out/$1
    n=$(cat "$out/$tag.n")
    yosys -q -l "$base.yosys.log" -p "
        read_verilog rtl/proofchip_core.v rtl/gowin/led_report.v
        read_verilog -defer rtl/gowin/proofchip_rvcc_tn4k.v
        hierarchy -check -top proofchip_rvcc_tn4k -chparam ROM \"$out/$tag.rom.hex\" -chparam N_IMAGES $n
        setattr -mod -set keep_hierarchy 1 proofchip_core
        synth_gowin -nolutram -top proofchip_rvcc_tn4k -json $base.json
        check -assert
        write_verilog -noattr $base.synth.v"
    nextpnr-himbaechel --device GW1NSR-LV4CQN48PC6/I5 --vopt family=GW1NS-4 \
        --vopt cst=rtl/gowin/tangnano4k.cst --freq 27 --seed 1 \
        --json "$base.json" --write "$base.pnr.json" --log "$base.pnr.log" --quiet
    gowin_pack -d GW1NS-4 --mspi_as_gpio -o "$base.fs" "$base.pnr.json"
    local f
    f=$(grep -o "Max frequency for clock '[^']*': [0-9.]* MHz" "$base.pnr.log" | tail -1 | grep -o '[0-9.]* MHz' | cut -d' ' -f1)
    awk -v f="$f" 'BEGIN { exit !(f >= 27) }' || { echo "$tag: Fmax $f MHz below 27" >&2; return 1; }
    echo "$tag: $n images, Fmax $f MHz, $(shasum -a 256 "$base.fs" | cut -c1-16)"
}
export -f one
{ cat "$out/batches"; echo neg-rom; } | xargs -P 3 -I{} bash -euo pipefail -c 'one {}'

#!/usr/bin/env bash
# Rebuild and re-check the circuit evidence for M2 (iCE40, iCEBreaker) and M5
# (Gowin, Tang Nano 4K), then print a PASS/FAIL table and the bitstream sha256s.
# What each line means and the expected output: docs/reproduce.md.
#
# Usage: proofs/repro/reproduce.sh [m2|m5|rvf|all] [--no-repeat] [--rvf-jobs N]
#   m2           iCE40: build, gate-level simulation, equivalence proof (+ negatives)
#   m5           Gowin: build, gate-level simulation, equivalence proofs (+ negatives)
#   rvf          only the 44 riscv-formal checks of the core
#   all          m2, m5 and rvf, in that order (default)
#   --no-repeat  skip the second build that checks the bitstreams are reproducible
#   --rvf-jobs N parallel jobs for contracts/run-proofs.sh (default 8)
#
# Runs natively when the tools are on PATH, and inside the image built from
# proofs/repro/Dockerfile. Logs: sim/build/repro/run/<item>.log. The table is
# also written to sim/build/repro/run/summary.txt.
# Exit 0 only if every line of the table is PASS.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT" || exit 1

what=all repeat=1 rvf_jobs=8
while [ $# -gt 0 ]; do
    case "$1" in
        m2|m5|rvf|all) what=$1; shift ;;
        --no-repeat) repeat=0; shift ;;
        --rvf-jobs)  rvf_jobs=${2:?}; shift 2 ;;
        -h|--help)   sed -n '2,17p' "$0"; exit 0 ;;
        *) echo "usage: $0 [m2|m5|rvf|all] [--no-repeat] [--rvf-jobs N]" >&2; exit 2 ;;
    esac
done

LOG="$ROOT/sim/build/repro/run"
rm -rf "$LOG"
mkdir -p "$LOG"

sha256() {   # sha256 FILE -> hex digest
    if command -v sha256sum >/dev/null; then sha256sum "$1" | cut -d' ' -f1
    else shasum -a 256 "$1" | cut -d' ' -f1; fi
}

# ---- table -------------------------------------------------------------------
rows=() failed=0
row() {   # row ITEM RESULT SECONDS DETAIL
    rows+=("$(printf '%-14s %-5s %6s  %s' "$1" "$2" "$3" "$4")")
    [ "$2" = PASS ] || failed=1
    printf '%-14s %-5s %6ss  %s\n' "$1" "$2" "$3" "$4"
}

# step ITEM SCRIPT [ARGS...]: run SCRIPT, log to LOG/ITEM.log, set $rc and $secs.
step() {
    local item=$1 script=$2; shift 2
    echo "== $item: $script $*" | tee "$LOG/$item.log" >/dev/null
    if [ ! -f "$script" ]; then
        echo "missing: $script" >> "$LOG/$item.log"
        rc=127 secs=0
        return
    fi
    local t0; t0=$(date +%s)
    bash "$script" "$@" >> "$LOG/$item.log" 2>&1
    rc=$?
    secs=$(( $(date +%s) - t0 ))
}
# verdict ITEM DETAIL: one table line from $rc and the step's log
verdict() {
    if [ "$rc" = 127 ] && grep -q '^missing: ' "$LOG/$1.log"; then
        row "$1" FAIL 0 "$(sed -n 's/^missing: /not in this checkout: /p' "$LOG/$1.log")"
    elif [ "$rc" = 0 ]; then
        row "$1" PASS "$secs" "$2"
    else
        row "$1" FAIL "$secs" "exit $rc; $2; see sim/build/repro/run/$1.log"
    fi
}
count() { grep -cE "$1" "$2" 2>/dev/null || true; }

# hashes PATTERN...: "name sha256" lines for the files that exist, sorted
hashes() {
    local f
    for f in "$@"; do [ -f "$f" ] && echo "$(sha256 "$f")  ${f#"$ROOT"/}"; done | sort -k2
}

# ---- header and tool check -----------------------------------------------------
cross=
for p in riscv64-elf- riscv64-unknown-elf-; do
    if command -v "${p}gcc" >/dev/null; then cross=$p; break; fi
done
need=(git make python3 yosys yosys-config sby bitwuzla iverilog vvp)
case $what in m2|all) need+=(nextpnr-ice40 icepack icetime icebox_vlog) ;; esac
case $what in m5|all) need+=(nextpnr-himbaechel gowin_pack verilator) ;; esac
missing=()
for t in "${need[@]}"; do command -v "$t" >/dev/null || missing+=("$t"); done
[ -n "$cross" ] || missing+=("riscv64-elf-gcc or riscv64-unknown-elf-gcc")

{
    echo "proofchip reproduce.sh $what   $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
    echo "commit   $(git rev-parse HEAD 2>/dev/null || echo unknown)$(git diff --quiet HEAD 2>/dev/null || echo ' (with local changes)')"
    echo "host     $(uname -sm)"
    echo "core     $(sha256 rtl/proofchip_core.v)  rtl/proofchip_core.v"
    [ -f /opt/PINNED ] && sed 's/^/image    /' /opt/PINNED
    echo "yosys    $(yosys -V 2>/dev/null)"
    echo "sby      $(sby --version 2>/dev/null)"
    echo "bitwuzla $(bitwuzla --version 2>/dev/null)"
    echo "iverilog $(iverilog -V 2>/dev/null | head -n 1)"
    echo "nextpnr  ice40: $(nextpnr-ice40 --version 2>&1 | head -n 1)"
    echo "nextpnr  himbaechel: $(nextpnr-himbaechel --version 2>&1 | head -n 1)"
    echo "gcc      $(${cross:-false}gcc --version 2>/dev/null | head -n 1)"
    echo "python3  $(python3 --version 2>&1)"
} | tee "$LOG/tools.log"
echo
t_all=$(date +%s)
if [ ${#missing[@]} = 0 ]; then
    row tools PASS 0 "all ${#need[@]} tools and a RISC-V gcc found"
else
    row tools FAIL 0 "missing: ${missing[*]}"
fi

# ---- M2: iCE40 ---------------------------------------------------------------
if [ "$what" = m2 ] || [ "$what" = all ]; then
    step m2-build sim/fpga/build.sh
    n=$(find build/fpga -maxdepth 1 -name '*.bin' ! -name proofchip.bin 2>/dev/null | wc -l | tr -d ' ')
    fmax=$(awk '$1 == "fib" { print $8 " MHz (nextpnr), " $10 " MHz (icetime)" }' build/fpga/report.txt 2>/dev/null)
    verdict m2-build "$n bitstreams; constraint 12 MHz, fib Fmax ${fmax:-unknown}"
    m2_first=$(hashes build/fpga/*.bin)

    step m2-gatesim sim/fpga/run-gatesim.sh --no-build
    verdict m2-gatesim "$(count '^(rtl|synth|routed) +[a-z]+ +PASS' "$LOG/m2-gatesim.log") of 21 runs PASS (rtl, synth, routed x fib sort primes bus trap done + 1 negative)"

    step m2-equiv proofs/equiv/run-equiv.sh --netlist build/fpga/fib.json --negative \
        --out sim/build/repro/equiv-m2
    verdict m2-equiv "prove $(sed -n 's/^equivalence.*: *//p' "$LOG/m2-equiv.log"), cover $(sed -n 's/^cover.*: *//p' "$LOG/m2-equiv.log"), $(count '^broken netlist .*: FAIL \(FAIL expected\)' "$LOG/m2-equiv.log") of $(count '^broken netlist' "$LOG/m2-equiv.log") broken netlists rejected"

    if [ "$repeat" = 1 ]; then
        step m2-repeat sim/fpga/build.sh
        m2_second=$(hashes build/fpga/*.bin)
        if [ "$rc" = 0 ] && [ -n "$m2_first" ] && [ "$m2_first" = "$m2_second" ]; then
            verdict m2-repeat "second build gives the same $(echo "$m2_first" | wc -l | tr -d ' ') bitstream hashes"
        else
            [ "$rc" = 0 ] && rc=1
            { echo "first:"; echo "$m2_first"; echo "second:"; echo "$m2_second"; } >> "$LOG/m2-repeat.log"
            verdict m2-repeat "bitstream hashes differ between two builds"
        fi
    fi
fi

# ---- M5: Gowin ---------------------------------------------------------------
if [ "$what" = m5 ] || [ "$what" = all ]; then
    step m5-build sim/gowin/build.sh
    n=$(find sim/build/gowin -maxdepth 1 -name '*.fs' 2>/dev/null | wc -l | tr -d ' ')
    fmax=$(awk '$1 == "proofchip" && $NF == "MHz" { print $(NF-1) " MHz" }' sim/build/gowin/report.txt 2>/dev/null)
    verdict m5-build "$n .fs (proofchip + 2 simulation variants); constraint 27 MHz, proofchip Fmax ${fmax:-unknown}"
    m5_first=$(hashes sim/build/gowin/*.fs)

    step m5-gatesim sim/gowin/run-gatesim.sh
    sim_re='^(iv|vl|neg)-[^ ]+ +(iverilog|verilator) +(rtl|synth|routed) +[a-z_0-9]+ +'
    verdict m5-gatesim "$(count "${sim_re}PASS" "$LOG/m5-gatesim.log") of $(count "$sim_re" "$LOG/m5-gatesim.log") runs PASS (rtl, synth, routed; PASS, FAIL-code and trap images; negatives)"

    step m5-equiv proofs/equiv-gowin/run.sh
    # One line per mutant: "P1  broken netlist NAME: ..." or "P2  broken routed netlist NAME: ...".
    # A rejection is a counterexample or a state-element MISMATCH; a mutant proven
    # equal to the RTL is counted apart. Detail only: the verdict is run.sh's exit status.
    mut='^P[0-9s]+ +broken (routed )?netlist [a-z0-9_]+: '
    # One line per mutant: "P1  broken netlist NAME: ..." or "P2  broken routed netlist NAME: ...".
    # A rejection is a counterexample or a state-element MISMATCH; a mutant proven
    # equal to the RTL is counted apart. Detail only: the verdict is run.sh's exit status.
    mut='^P[0-9s]+ +broken (routed )?netlist [a-z0-9_]+: '
    verdict m5-equiv "$(count '^P[0-9s]+ +=> PASS' "$LOG/m5-equiv.log") of 3 items PASS (P1 placed core, P1s standalone core, P2 routed = synth); $(count "${mut}FAIL (counterexample|\\(counterexample|\\(state elements do not correspond: MISMATCH)" "$LOG/m5-equiv.log") of $(count "$mut" "$LOG/m5-equiv.log") mutants rejected, $(count "${mut}EQUIVALENT mutant" "$LOG/m5-equiv.log") proven equivalent"

    if [ "$repeat" = 1 ]; then
        step m5-repeat sim/gowin/build.sh
        m5_second=$(hashes sim/build/gowin/*.fs)
        if [ "$rc" = 0 ] && [ -n "$m5_first" ] && [ "$m5_first" = "$m5_second" ]; then
            verdict m5-repeat "second build gives the same $(echo "$m5_first" | wc -l | tr -d ' ') bitstream hashes"
        elif [ "$rc" != 127 ]; then
            [ "$rc" = 0 ] && rc=1
            { echo "first:"; echo "$m5_first"; echo "second:"; echo "$m5_second"; } >> "$LOG/m5-repeat.log"
            verdict m5-repeat "bitstream hashes differ between two builds, or there are none"
        else
            verdict m5-repeat ""
        fi
    fi
fi

# ---- riscv-formal: the core against the RV32I specification --------------------
if [ "$what" = rvf ] || [ "$what" = all ]; then
    step rvformal contracts/run-proofs.sh "$rvf_jobs" bitwuzla
    verdict rvformal "$(grep -m1 '^proofs: ' "$LOG/rvformal.log" || echo 'no result line')"
fi

# ---- summary -------------------------------------------------------------------
total=$(( $(date +%s) - t_all ))
{
    echo
    echo "RESULTS ($what)"
    printf '%-14s %-5s %6s  %s\n' item result sec detail
    printf '%s\n' "${rows[@]}"
    echo
    echo "BITSTREAMS (sha256)"
    if [ "$what" = m2 ] || [ "$what" = all ]; then hashes "$ROOT"/build/fpga/*.bin; fi
    if [ "$what" = m5 ] || [ "$what" = all ]; then hashes "$ROOT"/sim/build/gowin/*.fs; fi
    echo
    echo "wall time ${total}s"
    if [ "$failed" = 0 ]; then echo "REPRODUCE PASS"; else echo "REPRODUCE FAIL"; fi
} | tee "$LOG/summary.txt"
cat "$LOG/tools.log" "$LOG/summary.txt" > "$LOG/summary.full.txt"
[ "$failed" = 0 ]

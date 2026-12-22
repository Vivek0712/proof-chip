#!/usr/bin/env python3
"""Print the resource and timing report of one or more FPGA builds.

usage: report.py DIR MIN_MHZ PROGRAM...

Reads, for each program, the files that build.sh leaves in DIR:
  PROGRAM.stat.json     yosys `stat -json` of the netlist
  PROGRAM.pnr.json      nextpnr --report
  PROGRAM.icetime.txt   icetime -t
Exits 1 if any figure is missing or any Fmax is below MIN_MHZ.
"""
import json
import re
import sys

directory, min_mhz, programs = sys.argv[1], float(sys.argv[2]), sys.argv[3:]
ok = True

print("%-8s %6s %6s %6s %6s %6s %11s %15s %15s" % (
    "program", "LUT4", "FF", "carry", "BRAM", "SPRAM", "LC (placed)",
    "nextpnr Fmax", "icetime Fmax"))
for program in programs:
    base = "%s/%s" % (directory, program)
    with open(base + ".stat.json") as f:
        cells = json.load(f)["design"]["num_cells_by_type"]
    with open(base + ".pnr.json") as f:
        pnr = json.load(f)
    with open(base + ".icetime.txt") as f:
        icetime = re.findall(r"^Total path delay: .*\(([\d.]+) MHz\)", f.read(), re.M)

    # The design has one clock; more than one here would need a closer look.
    clocks = list(pnr["fmax"].values())
    if len(clocks) != 1 or len(icetime) != 1:
        sys.exit("error: %s: expected exactly one clock in each report" % program)
    fmax, icetime = clocks[0]["achieved"], float(icetime[0])
    if clocks[0]["constraint"] < min_mhz - 0.01:
        sys.exit("error: %s: nextpnr constraint is below %g MHz" % (program, min_mhz))

    def count(prefix):
        return sum(n for name, n in cells.items() if name.startswith(prefix))

    used = pnr["utilization"]
    print("%-8s %6d %6d %6d %6s %6s %11s %11.2f MHz %11.2f MHz" % (
        program, count("SB_LUT4"), count("SB_DFF"), count("SB_CARRY"),
        "%(used)d/%(available)d" % used["ICESTORM_RAM"],
        "%(used)d/%(available)d" % used["ICESTORM_SPRAM"],
        "%(used)d/%(available)d" % used["ICESTORM_LC"], fmax, icetime))
    if min(fmax, icetime) < min_mhz:
        print("TIMING FAIL: %s is below %g MHz" % (program, min_mhz))
        ok = False

if ok:
    print("\nTiming met at %g MHz for every program." % min_mhz)
sys.exit(0 if ok else 1)

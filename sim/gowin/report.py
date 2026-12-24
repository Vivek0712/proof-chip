#!/usr/bin/env python3
"""Print the resource and timing report of one or more Tang Nano 4K builds.

usage: report.py DIR MIN_MHZ NAME...

Reads, for each NAME, the file that build.sh leaves in DIR:
  NAME.report.json   nextpnr-himbaechel --report (placed utilisation, Fmax)
Exits 1 if any figure is missing or any Fmax is below MIN_MHZ.
"""
import json
import sys

directory, min_mhz, names = sys.argv[1], float(sys.argv[2]), sys.argv[3:]
ok = True
KINDS = ["LUT4", "DFF", "ALU", "MUX2_LUT5", "BSRAM", "IOB"]

print("%-13s %s %13s" % ("build", " ".join("%-15s" % k for k in KINDS), "Fmax"))
for name in names:
    with open("%s/%s.report.json" % (directory, name)) as f:
        pnr = json.load(f)
    # The design has one clock; more than one here would need a closer look.
    clocks = list(pnr["fmax"].values())
    if len(clocks) != 1:
        sys.exit("error: %s: expected exactly one clock, got %d" % (name, len(clocks)))
    fmax, constraint = clocks[0]["achieved"], clocks[0]["constraint"]
    if constraint < min_mhz - 0.01:
        sys.exit("error: %s: nextpnr constraint %g is below %g MHz" % (name, constraint, min_mhz))
    used = pnr["utilization"]
    cols = []
    for k in KINDS:
        u = used[k]
        cols.append("%-15s" % ("%d/%d %d%%" % (u["used"], u["available"],
                                               round(100.0 * u["used"] / u["available"]))))
    print("%-13s %s %9.2f MHz" % (name, " ".join(cols), fmax))
    if fmax < min_mhz:
        print("TIMING FAIL: %s is below %g MHz" % (name, min_mhz))
        ok = False

if ok:
    print("\nTiming met at %g MHz for every build (nextpnr timing model, slowest grade C6)." % min_mhz)
sys.exit(0 if ok else 1)

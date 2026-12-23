#!/usr/bin/env python3
"""Writes the Gowin cell models used by the M5 proofs and simulations to stdout:
Yosys's gowin/cells_sim.v, minus the blackbox modules that bsram_models.v replaces,
followed by bsram_models.v.

Usage: cells.py YOSYS_DATDIR BSRAM_MODELS.v
"""
import re
import sys

datdir, models = sys.argv[1:]
text = open(f"{datdir}/gowin/cells_sim.v").read()
mine = re.findall(r"^module (\w+)", open(models).read(), re.M)
for name in mine:
    # Remove the module and any attribute line just before it, so the attribute
    # does not attach to the next module.
    pat = r"(\(\*[^*]*\*\)\s*)?^module " + name + r"\b.*?^endmodule\s*"
    text, n = re.subn(pat, "", text, flags=re.S | re.M)
    if n > 1:
        sys.exit(f"cells.py: {name} defined {n} times in cells_sim.v")
sys.stdout.write(text)
sys.stdout.write("\n// ---- proofs/equiv-gowin/bsram_models.v ----\n")
sys.stdout.write(open(models).read())

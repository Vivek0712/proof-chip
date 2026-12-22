#!/usr/bin/env python3
"""Make icebox_vlog output acceptable to Icarus Verilog (stdin to stdout).

icebox_vlog declares each port in the module header and again as a wire, which
Icarus rejects. This moves the directions from the header into separate
declarations (the Verilog-1995 style, where the wire is allowed). Only the
header line changes; the logic is copied as it is.
"""
import re
import sys

text = sys.stdin.read()
header = re.search(r"^module (\w+) \((.*)\);$", text, re.M)
if not header:
    sys.exit("error: no module header found")
ports = [p.strip() for p in header.group(2).split(",")]
for port in ports:
    if not re.fullmatch(r"(input|output|inout) \w+", port):
        sys.exit("error: unexpected port declaration: " + port)
new = "module %s (%s);\n%s" % (
    header.group(1), ", ".join(p.split()[1] for p in ports),
    "\n".join(p + ";" for p in ports))
sys.stdout.write(text[:header.start()] + new + text[header.end():])

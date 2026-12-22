#!/usr/bin/env python3
"""Writes a deliberately broken copy of a proofchip_core netlist to stdout.

Usage: break_netlist.py --list
       break_netlist.py MUTATION NETLIST.v MODULE

run-equiv.sh --negative checks that each copy gives a counterexample.
The LUTs are picked by position, evenly spread, not for being easy to detect.
"""
import re
import sys

LUTS = 8
MUTATIONS = [f"lut{i}" for i in range(LUTS)] + ["ram_we", "ram_raddr", "forward"]


def nth(pattern, text, n, new):
    """Replaces match number n (from 0) of pattern; new is a function of the match."""
    hits = list(re.finditer(pattern, text, re.S))
    if len(hits) <= n:
        sys.exit(f"break_netlist: no match {n} for {pattern!r}")
    m = hits[n]
    return text[: m.start()] + new(m) + text[m.end() :]


def main():
    if sys.argv[1:] == ["--list"]:
        print("\n".join(MUTATIONS))
        return
    kind, path, module = sys.argv[1:]
    text = open(path).read()
    m = re.search(r"^module \\?" + re.escape(module) + r"\s*\(.*?^endmodule", text, re.S | re.M)
    if not m:
        sys.exit(f"break_netlist: module {module} not found in {path}")
    head, body, tail = text[: m.start()], m.group(0), text[m.end() :]

    if kind.startswith("lut"):
        # Invert the output of one LUT.
        lut = r"\.LUT_INIT\(16'h([0-9a-f]{4})\)"
        count = len(re.findall(lut, body))
        n = (2 * int(kind[3:]) + 1) * count // (2 * LUTS)
        body = nth(lut, body, n, lambda m: f".LUT_INIT(16'h{int(m[1], 16) ^ 0xFFFF:04x})")
    elif kind == "ram_we":
        # The third register-file block RAM loses writes while imem_ready is low.
        body = nth(r"\.WE\(1'h1\)", body, 2, lambda m: ".WE(imem_ready)")
    elif kind == "ram_raddr":
        # The low read address bit of the first block RAM is replaced by rst.
        body = nth(r"(\.RADDR\(\{.*?), [^,]*? \}\)", body, 0, lambda m: m[1] + ", rst })")
    elif kind == "forward":
        # One forwarding data flip-flop captures 0.
        body = nth(
            r"(SB_DFF \\regs\.\S*_RDATA\S*\s+\(\s*\.C\([^)]*\),\s*)\.D\([^)]*\)",
            body, 0, lambda m: m[1] + ".D(1'h0)")
    else:
        sys.exit(f"break_netlist: unknown mutation {kind}")
    sys.stdout.write(head + body + tail)


main()

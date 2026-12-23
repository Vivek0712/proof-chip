#!/usr/bin/env python3
"""Writes a deliberately broken copy of a Gowin proofchip_core netlist to stdout.

Usage: break_netlist.py --list
       break_netlist.py MUTATION NETLIST.v MODULE

NETLIST.v is `write_verilog -noattr` output of a synth_gowin netlist.
proofs/equiv-gowin/equiv-core.sh --negative checks that each copy is rejected with a
counterexample from reset. Cells are picked by position, evenly spread, not for being
easy to detect. Every mutation must find its target, or the script stops with an
error (which the caller counts as a failure, never as a rejection).
"""
import re
import sys

LUTS = 6
MUTATIONS = [f"lut{i}" for i in range(LUTS)] + [
    "alu_mode",      # one ALU cell: ADDSUB (2) becomes SUB (1)
    "dffre_to_dffe", # one DFFRE loses its synchronous reset (cell type swap)
    "dffe_ce",       # one DFFE has its clock enable tied high
    "ram_we",        # register-file BSRAM 2 loses writes to byte lane 0
    "ram_raddr",     # register-file BSRAM 1: lowest read word-address bit replaced by rst
    "forward",       # one register-file forwarding flip-flop captures 0
    "mux_swap",      # one MUX2_LUT5 has its data inputs swapped
]


def cells(body, ctype):
    """Spans of every instance of cell type ctype (with or without parameters)."""
    pat = r"^  " + re.escape(ctype) + r"\b(?: #\(.*?\))? \\?\S+\s*\(.*?^  \);"
    return [m.span() for m in re.finditer(pat, body, re.S | re.M)]


def pick(spans, n_of, k):
    if not spans:
        sys.exit("break_netlist: no target cell")
    return spans[(2 * k + 1) * len(spans) // (2 * n_of)]


def edit(body, span, fn):
    a, b = span
    new = fn(body[a:b])
    if new == body[a:b]:
        sys.exit("break_netlist: mutation changed nothing")
    return body[:a] + new + body[b:]


def concat_items(s):
    """Splits the inside of a Verilog { a, b, c } at top-level commas."""
    items, depth, cur = [], 0, ""
    for ch in s:
        if ch in "[(":
            depth += 1
        elif ch in "])":
            depth -= 1
        if ch == "," and depth == 0:
            items.append(cur.strip())
            cur = ""
        else:
            cur += ch
    items.append(cur.strip())
    return items


def set_bit(cell, port, bit, width, value):
    """In cell text, replace bit `bit` of a { ... } connection to `port` by value."""
    m = re.search(r"\." + port + r"\(\{(.*?)\}\)", cell, re.S)
    if not m:
        sys.exit(f"break_netlist: port {port} is not a concatenation")
    items = concat_items(m[1])
    # Items are single nets, part-selects or sized constants; expand them to bits.
    flat = []
    for it in items:
        r = re.fullmatch(r"(\\?\S+?)\s*\[(\d+):(\d+)\]", it)
        c = re.fullmatch(r"(\d+)'h([0-9a-fx]+)", it)
        if r:
            hi, lo = int(r[2]), int(r[3])
            step = -1 if hi >= lo else 1
            flat += [f"{r[1]} [{i}]" for i in range(hi, lo + step, step)]
        elif c:
            w = int(c[1])
            if c[2] == "x":
                flat += ["1'bx"] * w
            else:
                v = int(c[2], 16)
                flat += [f"1'b{(v >> i) & 1}" for i in range(w - 1, -1, -1)]
        else:
            flat.append(it)
    if len(flat) != width:
        sys.exit(f"break_netlist: port {port} has {len(flat)} bits, not {width}")
    flat[width - 1 - bit] = value
    return cell[: m.start(1)] + " " + " , ".join(flat) + " " + cell[m.end(1):]


def main():
    if sys.argv[1:] == ["--list"]:
        print("\n".join(MUTATIONS))
        return
    kind, path, module = sys.argv[1:]
    text = open(path).read()
    m = re.search(r"^module \\?" + re.escape(module) + r"\s*\(.*?^endmodule", text, re.S | re.M)
    if not m:
        sys.exit(f"break_netlist: module {module} not found in {path}")
    head, body, tail = text[: m.start()], m.group(0), text[m.end():]

    if kind.startswith("lut"):
        # Invert the output of one LUT (all LUT1..LUT4 cells, in file order).
        spans = sorted(s for t in ("LUT1", "LUT2", "LUT3", "LUT4") for s in cells(body, t))
        def inv(c):
            return re.sub(r"\.INIT\((\d+)'h([0-9a-f]+)\)",
                          lambda x: f".INIT({x[1]}'h{int(x[2], 16) ^ ((1 << int(x[1])) - 1):0{(int(x[1]) + 3) // 4}x})", c)
        body = edit(body, pick(spans, LUTS, int(kind[3:])), inv)
    elif kind == "alu_mode":
        # ADDSUB (2) adds when I3 = 1 and subtracts when I3 = 0. Yosys ties I3 high
        # where it only adds, so ADDSUB -> ADD there would change nothing (an
        # equivalent mutant: the first version of this script did that, and the
        # proof rightly did not reject it). ADDSUB -> SUB (1) makes the adding
        # half subtract, which is a real change.
        # The mode is written ALU_MODE(2) or ALU_MODE(32'd2) depending on the source.
        mode2 = r"\.ALU_MODE\((?:32'd)?2\)"
        spans = [s for s in cells(body, "ALU") if re.search(mode2, body[s[0]:s[1]])]
        body = edit(body, pick(spans, 1, 0), lambda c: re.sub(mode2, ".ALU_MODE(1)", c))
    elif kind == "dffre_to_dffe":
        def f(c):
            c = re.sub(r"^  DFFRE\b", "  DFFE", c)
            return re.sub(r",\s*\.RESET\([^)]*\)", "", c)
        body = edit(body, pick(cells(body, "DFFRE"), 1, 0), f)
    elif kind == "dffe_ce":
        body = edit(body, pick(cells(body, "DFFE"), 1, 0),
                    lambda c: re.sub(r"\.CE\([^)]*\)", ".CE(1'h1)", c))
    elif kind == "ram_we":
        spans = cells(body, "SDPX9B")
        if len(spans) != 2:
            sys.exit(f"break_netlist: {len(spans)} SDPX9B cells, expected 2")
        body = edit(body, spans[1], lambda c: set_bit(c, "ADA", 0, 14, "1'h0"))
    elif kind == "ram_raddr":
        spans = cells(body, "SDPX9B")
        if len(spans) != 2:
            sys.exit(f"break_netlist: {len(spans)} SDPX9B cells, expected 2")
        body = edit(body, spans[0], lambda c: set_bit(c, "ADB", 5, 14, "rst"))
    elif kind == "forward":
        # Flip-flops that Yosys adds beside the BSRAM to forward write data on a
        # read-during-write collision: plain DFFs named after a BSRAM output.
        spans = [s for s in cells(body, "DFF")
                 if re.match(r"  DFF \\regs\.\S*_DO\S*_DFF_Q", body[s[0]:s[1]])]
        body = edit(body, pick(spans, 1, 0), lambda c: re.sub(r"\.D\([^)]*\)", ".D(1'h0)", c))
    elif kind == "mux_swap":
        def sw(c):
            i0 = re.search(r"\.I0\(([^)]*)\)", c)[1]
            i1 = re.search(r"\.I1\(([^)]*)\)", c)[1]
            if i0 == i1:
                return c
            c = c.replace(f".I0({i0})", ".I0(@@I1@@)").replace(f".I1({i1})", f".I1({i0})")
            return c.replace(".I0(@@I1@@)", f".I0({i1})")
        body = edit(body, pick(cells(body, "MUX2_LUT5"), 1, 0), sw)
    else:
        sys.exit(f"break_netlist: unknown mutation {kind}")
    sys.stdout.write(head + body + tail)


main()

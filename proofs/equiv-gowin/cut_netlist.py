#!/usr/bin/env python3
"""Proof P2 helper: turns the synthesised and the routed netlist of the whole board
design into two combinational netlists with the same ports, so that a SAT miter can
check that place and route changed no logic.

Usage: cut_netlist.py SYNTH_FLAT.json ROUTED.json OUTDIR

SYNTH_FLAT.json  the netlist nextpnr was given (sim/build/gowin/proofchip.json),
                 flattened by Yosys (one module)
ROUTED.json      nextpnr --write output (proofchip.pnr.json), one module "top"

Every flip-flop (DFF*) and block RAM (SDPX9B/SPX9 in synthesis, SDP/SP after
routing) is CUT: its output pins become module inputs and its input pins become
module outputs, named after the instance and pin. Both sides must then have exactly
the same cut instances (same names), with the same cell type (SDP = SDPX9B,
SP = SPX9) and the same parameters, including every INIT_RAM row and FF INIT. If the
remaining combinational logic computes the same outputs from the same inputs
(checked by SAT in routed-equiv.sh), the two sequential circuits are equivalent from
the same initial state, for every input sequence: an unbounded result, with the
FF/BSRAM cells as opaque state elements.

Also applied to the routed side, and printed:
  - ALU cells whose CIN is unconnected (chain heads that nextpnr inserted) get
    CIN = 0 (the assumption stated in routed_models.v);
  - GSR must have GSRI tied to VCC, and is then dropped;
  - SDP pins WREA, WREB, OCEB must be tied to VCC (routed_models.v), then dropped;
  - routed ALUs are renamed ALU_ROUTED (model in routed_models.v), BUFG kept.
Input pins of cut cells that are x/unconnected in synthesis are don't-cares and are
not compared (listed in the summary). Exits non-zero on any mismatch.
"""
import json
import os
import re
import sys

FF = re.compile(r"^DFF[A-Z]*$")
RAM_SYN = {"SDPX9B": "SDPX9B", "SPX9": "SPX9"}
RAM_PNR = {"SDP": "SDPX9B", "SP": "SPX9"}
OUT_PINS = {"Q", "DO"}
errors = []


def load(path):
    d = json.load(open(path))
    mods = {n: m for n, m in d["modules"].items() if m.get("cells")}
    tops = [n for n, m in mods.items() if m.get("attributes", {}).get("top")]
    name = tops[0] if tops else ("top" if "top" in mods else next(iter(mods)))
    return d, name, mods[name]


def norm_param(v):
    """Parameter as an integer if it is a bit string or number, else a string."""
    if isinstance(v, int):
        return v
    if isinstance(v, str) and v and set(v) <= set("01"):
        return int(v, 2)
    if isinstance(v, str) and v and set(v) <= set("01xz"):
        return v
    return str(v).strip()


def pin_bits(cell, routed):
    """{(pin, index): bit} for every pin bit of a cut cell."""
    out = {}
    for pin, bits in cell["connections"].items():
        m = re.fullmatch(r"([A-Z]+[A-Z_]*?)(\d+)", pin) if routed and cell["type"] in RAM_PNR else None
        if m and m[1] in ("ADA", "ADB", "AD", "DI", "DO", "BLKSELA", "BLKSELB", "BLKSEL"):
            out[(m[1], int(m[2]))] = bits[0] if bits else None
        else:
            for i, b in enumerate(bits):
                out[(pin, i)] = b
            if not bits:
                out[(pin, 0)] = None
    return out


def net_names(mod):
    names = {}
    for n, w in mod["netnames"].items():
        for b in w["bits"]:
            names.setdefault(b, n)
    return names


# apicula 0.36, apycula/chipdb.py add_alu_mode: the 16-bit table of each ALU mode.
ALU_TABLE = {
    "0": "0110000001101010", "1": "1001000010011010", "2": "0110000010011010",
    "3": "1001000010011111", "4": "1001000010011010", "6": "1010000010100000",
    "7": "0101000001011111", "8": "1010111101011010", "9": "0111100010001000",
    "C2L": "0000000000000000", "ONE2C": "0000000000001111",
}


def alu_lut(inst, params):
    """The 16-bit table gowin_pack would program for this routed ALU (as
    apycula/gowin_pack.py does: RAW_ALU_LUT first, else the ALU_MODE table)."""
    raw = params.get("RAW_ALU_LUT")
    if raw:
        raw = str(raw)
        lut = raw[-16:] if len(raw) > 16 else raw * (16 // len(raw))
    else:
        mode = str(params.get("ALU_MODE", "0"))
        if set(mode) <= set("01") and len(mode) > 1:
            mode = str(int(mode, 2))
        if mode not in ALU_TABLE:
            errors.append(f"ALU {inst}: unknown ALU_MODE {mode}")
            return "0" * 16
        lut = ALU_TABLE[mode]
    if len(lut) != 16 or set(lut) - set("01"):
        errors.append(f"ALU {inst}: bad table {lut}")
    return lut


def constants(mod):
    """Replaces constant-driver cells (GND, VCC, GOWIN_GND, GOWIN_VCC) by the
    constants "0"/"1" in every connection and port. nextpnr's drivers have $-names
    that Yosys does not keep reliably through `miter -flatten`; this is exact."""
    sub = {}
    for inst, c in list(mod["cells"].items()):
        out = {"GND": ("G", "0"), "VCC": ("V", "1"), "GOWIN_GND": ("G", "0"), "GOWIN_VCC": ("V", "1")}.get(c["type"])
        if out:
            for b in c["connections"].get(out[0], []):
                sub[b] = out[1]
            del mod["cells"][inst]
    for c in mod["cells"].values():
        for p, bits in c["connections"].items():
            c["connections"][p] = [sub.get(b, b) for b in bits]
    for p in mod["ports"].values():
        p["bits"] = [sub.get(b, b) for b in p["bits"]]
    return len(sub)


def cut(mod, routed, do_cut=True):
    """Removes the cut cells; returns {instance: (type, params, {(pin, i): bit})}."""
    names = net_names(mod)
    constants(mod)
    cells = mod["cells"]
    sig = {}
    for inst, c in list(cells.items()):
        t = c["type"]
        if routed and t == "ALU" and not c["connections"].get("CIN"):
            c["connections"]["CIN"] = ["0"]
            c.setdefault("port_directions", {})["CIN"] = "input"
            sig.setdefault("_alu_cin_tied", []).append(inst)
        if routed and t == "ALU":
            c["type"] = "ALU_ROUTED"
            # As a JSON integer: Yosys's read_json took the bit string as text.
            c["parameters"] = {"LUT": int(alu_lut(inst, c["parameters"]), 2)}
        if routed and t in ("IBUF", "OBUF", "BUFG"):
            # NET_I / NET_O are nextpnr routing annotations, not cell behaviour.
            c["parameters"] = {}
        if routed and t == "GSR":
            g = c["connections"].get("GSRI", [])
            if g != ["1"]:
                errors.append(f"GSR {inst}: GSRI is {g}, not VCC")
            del cells[inst]
            continue
        kind = None
        if not do_cut:
            continue
        if FF.match(t):
            kind = t
        elif not routed and t in RAM_SYN:
            kind = RAM_SYN[t]
        elif routed and t in RAM_PNR:
            kind = RAM_PNR[t]
        if kind is None:
            continue
        pins = pin_bits(c, routed)
        if routed and t == "SDP":
            for p in ("WREA", "WREB", "OCEB"):
                b = pins.pop((p, 0), None)
                if b != "1":
                    errors.append(f"SDP {inst}: {p} is not tied to VCC")
        params = {k: norm_param(v) for k, v in c.get("parameters", {}).items()}
        sig[inst] = (kind, params, pins)
        del cells[inst]
    return sig


def port_name(io, inst, pin, i):
    s = re.sub(r"[^A-Za-z0-9_]", "_", f"{io}__{inst}__{pin}__{i}")
    return s


def prep(pnr_path, out_path):
    """--prep: the routed netlist for simulation, with the same routed-cell
    treatment as P2 (ALU tables, chain-head CIN, GSR check, constants) and no cut."""
    pd, pname, pmod = load(pnr_path)
    cut(pmod, True, do_cut=False)
    for n in [n for n in pmod["cells"] if n in pmod["netnames"] or n in pmod["ports"]]:
        pmod["cells"][n + "$cell"] = pmod["cells"].pop(n)
    pd["modules"] = {"proofchip_tangnano4k": pmod}
    json.dump(pd, open(out_path, "w"))
    if errors:
        for e in errors:
            print("MISMATCH", e)
        sys.exit(1)


def main():
    if sys.argv[1] == "--prep":
        return prep(*sys.argv[2:])
    syn_path, pnr_path, outdir = sys.argv[1:]
    sd, sname, smod = load(syn_path)
    pd, pname, pmod = load(pnr_path)
    ssig = cut(smod, False)
    psig = cut(pmod, True)
    tied = psig.pop("_alu_cin_tied", [])
    ssig.pop("_alu_cin_tied", None)

    s_names, p_names = set(ssig), set(psig)
    for n in sorted(s_names - p_names):
        errors.append(f"state element {n} ({ssig[n][0]}) is in synthesis but not after routing")
    for n in sorted(p_names - s_names):
        errors.append(f"state element {n} ({psig[n][0]}) is after routing but not in synthesis")

    dont_care = 0
    compared = 0
    n_ff = n_ram = 0
    for inst in sorted(s_names & p_names):
        st, sp, spins = ssig[inst]
        pt, pp, ppins = psig[inst]
        if st != pt:
            errors.append(f"{inst}: type {st} in synthesis, {pt} after routing")
            continue
        if st in ("SDPX9B", "SPX9"):
            n_ram += 1
        else:
            n_ff += 1
        # Parameters: every parameter given on either side must be equal (missing =
        # the cell's default, which is only accepted if both sides omit it).
        for k in sorted(set(sp) | set(pp)):
            if sp.get(k) != pp.get(k):
                a, b = str(sp.get(k))[:40], str(pp.get(k))[:40]
                errors.append(f"{inst}: parameter {k} differs ({a} vs {b})")
        for key in sorted(set(spins) | set(ppins)):
            pin, i = key
            sb, pb = spins.get(key), ppins.get(key)
            outp = pin in OUT_PINS
            if outp:
                # Outputs become shared free inputs; an output used on one side only
                # is fine (it is unconstrained on the other).
                for mod, b in ((smod, sb), (pmod, pb)):
                    if isinstance(b, int):
                        mod["ports"][port_name("q", inst, pin, i)] = {"direction": "input", "bits": [b]}
                continue
            if sb is None or sb == "x":
                dont_care += 1
                continue
            if pb is None:
                errors.append(f"{inst}: input pin {pin}[{i}] connected in synthesis but not after routing")
                continue
            compared += 1
            smod["ports"][port_name("d", inst, pin, i)] = {"direction": "output", "bits": [sb]}
            pmod["ports"][port_name("d", inst, pin, i)] = {"direction": "output", "bits": [pb]}
    # Shared free inputs: every q port must exist on both sides.
    for a, b in ((smod, pmod), (pmod, smod)):
        for n, p in list(a["ports"].items()):
            if n not in b["ports"] and p["direction"] == "input":
                b["ports"][n] = {"direction": "input", "bits": [max_bit(b) + 1]}

    # RTLIL keeps wires and cells in one namespace; nextpnr names some inserted
    # cells like their nets. Rename such cells (the logic is unchanged).
    for m in (smod, pmod):
        clash = [n for n in m["cells"] if n in m["netnames"] or n in m["ports"]]
        for n in clash:
            m["cells"][n + "$cell"] = m["cells"].pop(n)

    os.makedirs(outdir, exist_ok=True)
    sd["modules"] = {"gold": smod}
    pd["modules"] = {"gate": pmod}
    for m in (smod, pmod):
        m.setdefault("attributes", {}).pop("top", None)
    json.dump(sd, open(f"{outdir}/gold_cut.json", "w"))
    json.dump(pd, open(f"{outdir}/gate_cut.json", "w"))
    print(f"cut: {n_ff} flip-flops and {n_ram} block RAMs matched by name, type and parameters; "
          f"{compared} input pins compared, {dont_care} don't-care pins (x in synthesis); "
          f"{len(tied)} routed chain-head ALUs with CIN tied to 0")
    if errors:
        for e in errors[:40]:
            print("MISMATCH", e)
        print(f"cut: {len(errors)} mismatches")
        sys.exit(1)


def max_bit(mod):
    m = 1
    for w in mod["netnames"].values():
        for b in w["bits"]:
            if isinstance(b, int):
                m = max(m, b)
    for p in mod["ports"].values():
        for b in p["bits"]:
            if isinstance(b, int):
                m = max(m, b)
    mod["_max"] = max(m, mod.get("_max", 0))
    mod["_max"] += 1
    return mod["_max"]


main()

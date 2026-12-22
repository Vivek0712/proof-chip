#!/usr/bin/env python3
"""Check that tb_cl.sv finds bugs: each broken copy of the RTL must fail.

Run sim/f2/run-tb.sh first; this uses its program images. Exits 0 only if every
broken copy is caught. The RTL in rtl/f2/ is not changed.
"""
import os
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), "../.."))
BUILD = "sim/f2/build"
OUT = BUILD + "/mutants"
FILES = {"top": "rtl/f2/proofchip_f2.v", "axi": "rtl/f2/f2_axil_slave.v", "ram": "rtl/f2/f2_ram.v"}

# name, file, original text (must occur exactly once), broken text
MUTANTS = [
    ("port A byte lane", "ram", "if (a_we[2]) mem", "if (a_we[1]) mem"),
    ("port B byte lane", "ram", "if (b_we[3]) mem", "if (b_we[0]) mem"),
    ("host write during a run", "top", "(h_write && core_rst) ? h_wstrb", "h_write ? h_wstrb"),
    ("store after core reset", "top", "= s1 && !core_rst;", "= s1;"),
    ("fetch reads DONE", "top", "hit_done   = !fetch_q &&", "hit_done   ="),
    ("DONE from any lane", "top", "hit_done && wmask_q[0] && wdata_q[0]", "hit_done && (|wmask_q)"),
    ("RAM aliases above 64 KiB", "top", "(addr_q[31:16] == 16'd0)", "(addr_q[31:17] == 15'd0)"),
    ("counts cycles after halt", "top", "if (!halted)\n", "if (1)\n"),
    ("host window aliases", "top", "(h_addr[25:16] == 10'd1)", "(h_addr[19:16] == 4'd1)"),
    ("BUS_ERR never cleared", "top", "bus_err <= 1'b0;", "bus_err <= bus_err;"),
    ("DONE never cleared", "top", "done    <= 1'b0;", "done    <= done;"),
    ("CONTROL ignores strobe", "top", "4'd2 && h_wstrb[0]", "4'd2"),
    ("AW ready in reset", "axi", "s_axil_awready <= 1'b0;", "s_axil_awready <= 1'b1;"),
    ("AR ready in reset", "axi", "s_axil_arready <= 1'b0;", "s_axil_arready <= 1'b1;"),
    ("read data one cycle early", "axi", "rd_t2 <= rd_t1;", "rd_t2 <= h_valid && !h_write;"),
    ("read before write", "axi", "&& !w_issued;", "&& !w_issued && !(ar_held && !r_issued);"),
    ("response before the write", "axi", "if (h_valid && h_write)\n", "if (aw_hs)\n"),
    ("BVALID not held", "axi", "else if (b_hs)", "else"),
    ("RVALID not held", "axi", "else if (r_hs)", "else"),
]


def main():
    source = {k: open(v).read() for k, v in FILES.items()}
    os.makedirs(OUT, exist_ok=True)
    args = ["+%s_image=%s/%s.hex" % (p, BUILD, p) for p in ("fib", "sort", "primes", "test_mmio")]
    args += ["+" + line.strip() for line in open(BUILD + "/symbols.txt")] + ["+mutant"]

    def run(item):
        n, (name, where, old, new) = item
        if source[where].count(old) != 1:
            return name, None, "original text not found exactly once"
        paths = []
        for k in FILES:
            paths.append("%s/%02d-%s.v" % (OUT, n, k))
            with open(paths[-1], "w") as f:
                f.write(source[k].replace(old, new) if k == where else source[k])
        exe = "%s/%02d" % (OUT, n)
        subprocess.run(["iverilog", "-g2012", "-Irtl/f2/verif/tests", "-s", "tb_cl", "-o", exe,
                        "sim/f2/tb_cl.sv", *paths, "rtl/proofchip_core.v"], check=True)
        log = subprocess.run(["vvp", "-n", exe, *args], capture_output=True, text=True).stdout
        lines = log.splitlines()
        caught = "F2 TB FAIL" in lines and "F2 TB PASS" not in lines
        return name, caught, next((x for x in lines if x.startswith("ERROR")), "")

    with ThreadPoolExecutor(4) as pool:
        results = list(pool.map(run, enumerate(MUTANTS)))
    for name, caught, why in results:
        print("%-10s %-28s %s" % ("caught" if caught else "NOT CAUGHT", name, why))
    good = sum(1 for r in results if r[1])
    print("check-tb: %d of %d broken copies caught" % (good, len(results)))
    return 0 if good == len(results) else 1


sys.exit(main())

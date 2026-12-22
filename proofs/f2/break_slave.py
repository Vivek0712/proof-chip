#!/usr/bin/env python3
"""Makes a broken copy of f2_axil_slave.v, to show that the checks can fail.

Usage: break_slave.py --list | break_slave.py MUTATION SLAVE.v > broken.v
Each mutation replaces one text that must occur exactly once in the slave.
"""
import sys

MUTATIONS = {
    # name: (old, new)
    "b_before_pulse": ("if (h_valid && h_write)", "if (issue_w)"),
    "b_not_held": ("else if (b_hs)", "else"),
    "r_not_held": ("else if (r_hs)", "else"),
    "write_repeats": ("w_issued <= (w_issued || issue_w) && !b_hs;", "w_issued <= 1'b0;"),
    "write_without_data": ("issue_w = aw_held && w_held &&", "issue_w = aw_held &&"),
    "read_waits_for_half_write": ("!r_issued && !issue_w;", "!r_issued && !aw_held;"),
    "write_waits_for_rready": ("w_held && !w_issued;", "w_held && !w_issued && !s_axil_rvalid;"),
    "aw_waits_for_w_slot": ("s_axil_awready <= !aw_held_n;", "s_axil_awready <= !aw_held_n && !w_held_n;"),
    "rdata_one_cycle_early": ("if (rd_t2)\n                s_axil_rdata", "if (rd_t1)\n                s_axil_rdata"),
    "addresses_swapped": ("issue_w ? awaddr_q : araddr_q", "issue_w ? araddr_q : awaddr_q"),
    "strobes_ignored": ("h_wstrb <= wstrb_q;", "h_wstrb <= 4'hf;"),
    "bvalid_survives_reset": ("            s_axil_bvalid  <= 1'b0;\n", ""),
    # Checked by the structural test, not by SBY.
    "comb_path": ("s_axil_bresp = 2'b00", "s_axil_bresp = {1'b0, s_axil_bready}"),
}

if sys.argv[1:] == ["--list"]:
    print("\n".join(MUTATIONS))
elif len(sys.argv) == 3 and sys.argv[1] in MUTATIONS:
    old, new = MUTATIONS[sys.argv[1]]
    text = open(sys.argv[2]).read()
    if text.count(old) != 1:
        sys.exit(f"{sys.argv[1]}: expected one match in {sys.argv[2]}, found {text.count(old)}")
    sys.stdout.write(text.replace(old, new))
else:
    sys.exit(__doc__)

#!/usr/bin/env python3
"""Plain check of the SRA-as-SRL survivors of proofs/e2e/run.sh --negatives (docs/e2e.md).

For each program named, evaluate the expression with >>s as arithmetic and as logical shift
on 200,000 random input vectors (with 0, 0xffffffff, 0x80000000 and small values mixed in),
and report whether the two ever differ. A program whose two values never differ cannot see
the planted bug. This is a test, not a proof; the PROVED lines on the buggy core are the proof.
usage: sra-survivors.py EXPRS N [N...]
"""
import random, sys
M = 0xFFFFFFFF
def ev(expr, xs, sra):
    st = []
    for t in expr.split():
        if t in ("+", "-", "&", "|", "^", "<<", ">>", ">>s"):
            y, x = st.pop(), st.pop(); s = y & 31
            if t == ">>s":
                r = ((x - (1 << 32) if x >> 31 else x) >> s) if sra else x >> s
            else:
                r = {"+": x + y, "-": x - y, "&": x & y, "|": x | y, "^": x ^ y, "<<": x << s, ">>": x >> s}[t]
            st.append(r & M)
        elif t.startswith("x"): st.append(xs[int(t[1:])])
        else: st.append(int(t, 0) & M)
    return st[0]
lines = open(sys.argv[1]).read().split("\n")
random.seed(1)
for n in map(int, sys.argv[2:]):
    e = lines[2 * n]; differ = False
    for _ in range(200000):
        xs = [random.choice([random.getrandbits(32), 0, M, 0x80000000, random.getrandbits(5)]) for _ in range(256)]
        if ev(e, xs, True) != ev(e, xs, False): differ = True; break
    print(f"{n:03d} {'DIFFERS' if differ else 'same on 200,000 inputs'}: {e[:90]}")

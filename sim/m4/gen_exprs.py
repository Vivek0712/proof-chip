#!/usr/bin/env python3
"""Write the cases of exprs.txt to standard output: edge cases first, then random ones.

    gen_exprs.py > exprs.txt

After a change, run `run-rvcc.sh --regen` on the box: the images depend on this file.
"""
import random

SEED = 20261223
RANDOM_CASES = 40
OPS = ["+", "-", "&", "|", "^", "<<", ">>", ">>s"]
EDGES = [0, 1, 0x7FF, 0x800, 0xFFF, 0x1000, 0x7FFFF800, 0x7FFFFFFF, 0x80000000, 0xFFFFF800, 0xFFFFFFFF]

HAND = [
    # constants: the low 12 bits decide whether LUI has to round up
    ("0", ""),
    ("0xffffffff", ""),
    ("0x7ff", ""),
    ("0x800", ""),
    ("0xfff", ""),
    ("0x123457ff", ""),
    ("0x12345800", ""),
    ("0x12345fff", ""),
    ("0x7fffffff", ""),
    ("0x80000000", ""),
    ("4294965248", ""),                                   # 0xfffff800
    # inputs, up to the last one; missing inputs are 0
    ("x0", "0xdeadbeef"),
    ("x255", " ".join(["7"] * 255 + ["0xcafef00d"])),
    ("x255 1 +", "5"),
    # overflow
    ("x0 x1 +", "0xffffffff 1"),
    ("x0 x1 +", "0x7fffffff 1"),
    ("x0 x1 +", "0x80000000 0x80000000"),
    ("x0 x1 -", "0 1"),
    ("x0 x1 -", "0x80000000 1"),
    ("x0 x1 -", "1 0xffffffff"),
    # shift counts 0, 31, 32 and 33; only the low 5 bits count
    *[(f"x0 {k} {op}", x) for op, x in (("<<", "0x80000003"), (">>", "0xc0000001"), (">>s", "0xc0000001"))
      for k in (0, 31, 32, 33)],
    ("x0 x1 >>s", "0x7fffffff 31"),
    ("x0 x1 >>s", "0x40000000 4"),
    ("x0 x1 >>s", "0xffffffff 0xffffffff"),
    # operand order
    ("x0 x1 x2 - -", "100 30 7"),
    ("x0 x1 - x2 -", "100 30 7"),
    ("x0 5 + 0x10 >>s", "0x7ffffffe"),
    # bitwise
    ("x0 x1 & x0 x1 | ^ x0 x1 ^ -", "0xf0f0a5a5 0x0ff05a5a"),
]


def deep(ops):
    """Leans right: 22 inputs on the stack, so `need` is 21, the limit."""
    return " ".join([f"x{i}" for i in range(22)] + ops)


def tree(rng, budget):
    """A random expression of `budget` operators, with a need of at most 21."""
    if budget == 0:
        kind = rng.randrange(4)
        if kind == 0:
            return str(rng.randrange(64)), 0
        if kind == 1:
            return f"{rng.choice([rng.choice(EDGES), rng.getrandbits(32)]):#x}", 0
        return f"x{rng.choice([rng.randrange(8), rng.randrange(256)])}", 0
    while True:
        left = rng.randrange(budget)
        (l, nl), (r, nr) = tree(rng, left), tree(rng, budget - 1 - left)
        if max(nl, 1 + nr) <= 21:
            return f"{l} {r} {rng.choice(OPS)}", max(nl, 1 + nr)


def inputs(rng, count):
    return " ".join(f"{rng.choice([rng.getrandbits(32), rng.choice(EDGES), rng.randrange(64)]):#x}"
                    for _ in range(count))


def main():
    rng = random.Random(SEED)
    cases = list(HAND)
    cases.append((deep(["+"] * 21), " ".join(str(1 << i) for i in range(22))))
    cases.append((deep([rng.choice(["+", "-", "^"]) for _ in range(21)]), inputs(rng, 22)))
    # a left chain needs one register, however long it is
    chain = ["x0"]
    for i in range(240):
        chain += [f"x{rng.randrange(256)}" if i % 3 else str(rng.randrange(1, 4096)),
                  rng.choice(["+", "-", "^", "+", "-", "|", "&", ">>s"])]
    cases.append((" ".join(chain), inputs(rng, 256)))
    for i in range(RANDOM_CASES):
        cases.append((tree(rng, 1 + i)[0], inputs(rng, 256)))
    for expr, values in cases:
        print(expr)
        print(values)


if __name__ == "__main__":
    main()

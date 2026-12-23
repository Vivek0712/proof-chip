#!/usr/bin/env python3
"""Random straight-line RV32I programs for the cross-check (docs/m4.md, section 8).

Writes one program per line, as 8-digit hexadecimal words:
    n  pc  x1..x31  mem[0]..mem[255]
and prints the seed, the count and the number of each instruction.
It does not execute anything, so it is not a third model of the ISA.
"""
import argparse
import collections
import random

MEM_WORDS = 256
M32 = 0xFFFFFFFF
EDGES = (0, 1, 0x7FFFFFFF, 0x80000000, 0xFFFFFFFF)

# name: (funct7, funct3)
ALU = {
    "ADD": (0, 0), "SUB": (32, 0), "SLL": (0, 1), "SLT": (0, 2), "SLTU": (0, 3),
    "XOR": (0, 4), "SRL": (0, 5), "SRA": (32, 5), "OR": (0, 6), "AND": (0, 7),
}
INSNS = ["LUI", "ADDI", "LW", "SW", *ALU]


def reg_value(rng):
    kind = rng.randrange(3)
    if kind == 0:
        return rng.getrandbits(32)
    if kind == 1:
        return rng.randrange(-40, 41) & M32
    return rng.choice(EDGES)


def imm12(rng):
    kind = rng.randrange(3)
    if kind == 0:
        return rng.randrange(-2048, 2048)
    if kind == 1:
        return rng.randrange(-40, 41)
    return rng.choice((0, 1, -1, 2047, -2048))


def program(rng, counts):
    n = rng.randint(1, 32)
    start = rng.randint(0, MEM_WORDS - n)
    regs = [0] + [reg_value(rng) for _ in range(31)]
    mem = [reg_value(rng) for _ in range(MEM_WORDS)]
    outside = [i for i in range(MEM_WORDS) if not start <= i < start + n]

    # Registers whose value is still known, so that an address can be aimed.
    # Any target in the memory is within 12 bits of these, and some addresses wrap.
    pointers = {}
    for r in rng.sample(range(1, 32), 8):
        pointers[r] = rng.randint(-1024, 2047)
        regs[r] = pointers[r] & M32

    for k in range(n):
        name = rng.choice(INSNS)
        counts[name] += 1
        rd, rs1, rs2 = (rng.randrange(32) for _ in range(3))
        if name == "LUI":
            imm = rng.choice((rng.getrandbits(20), rng.getrandbits(20), 0, 0x7FFFF, 0x80000, 0xFFFFF))
            word = imm << 12 | rd << 7 | 0x37
        elif name == "ADDI":
            word = (imm12(rng) & 0xFFF) << 20 | rs1 << 15 | rd << 7 | 0x13
        elif name in ("LW", "SW"):
            # x0 is always usable, and the only choice when no pointer is left.
            base = rng.choice([0, *pointers, *pointers, *pointers])
            target = 4 * (rng.choice(outside) if name == "SW" else rng.randrange(MEM_WORDS))
            offset = target - pointers.get(base, 0)
            assert -2048 <= offset < 2048
            imm = offset & 0xFFF
            if name == "LW":
                word = imm << 20 | base << 15 | 2 << 12 | rd << 7 | 0x03
            else:
                word = (imm >> 5) << 25 | rs2 << 20 | base << 15 | 2 << 12 | (imm & 31) << 7 | 0x23
        else:
            f7, f3 = ALU[name]
            word = f7 << 25 | rs2 << 20 | rs1 << 15 | f3 << 12 | rd << 7 | 0x33
        if name != "SW":
            pointers.pop(rd, None)
        mem[start + k] = word
    return [n, 4 * start, *regs[1:], *mem]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--seed", type=int, required=True)
    ap.add_argument("--count", type=int, required=True)
    ap.add_argument("--out", required=True)
    args = ap.parse_args()
    rng = random.Random(args.seed)
    counts = collections.Counter()
    with open(args.out, "w") as f:
        for _ in range(args.count):
            f.write(" ".join(f"{w:08x}" for w in program(rng, counts)) + "\n")
    print(f"seed={args.seed} programs={args.count} instructions={sum(counts.values())}")
    print(" ".join(f"{name}={counts[name]}" for name in INSNS))
    if args.count >= 10000 and min(counts[name] for name in INSNS) < 1000:
        raise SystemExit("error: an instruction occurs fewer than 1000 times")


if __name__ == "__main__":
    main()

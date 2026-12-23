#!/usr/bin/env python3
"""Compare the final states of two runs and print a reproducer for the shortest mismatch.

    compare.py VECTORS A.txt B.txt COUNT

Exits 0 if both files hold COUNT complete programs and every word is equal, 1 if some
program differs, and 2 if a file is malformed. Every word counts: pc, x1..x31 and all memory.
"""
import re
import sys

LINE = re.compile(r"[0-9a-f]{8}( [0-9a-f]{8}){287}")
NAMES = ["pc"] + [f"x{i}" for i in range(1, 32)] + [f"mem[{4*i:#05x}]" for i in range(256)]


def main():
    vectors, a_path, b_path = sys.argv[1:4]
    count = int(sys.argv[4])
    inputs = open(vectors).read().splitlines()
    a, b = (open(p).read().splitlines() for p in (a_path, b_path))
    for path, lines in ((vectors, inputs), (a_path, a), (b_path, b)):
        if len(lines) != count:
            print(f"error: {path} has {len(lines)} programs, want {count}")
            sys.exit(2)

    bad = []
    for i, (la, lb) in enumerate(zip(a, b)):
        for path, line in ((a_path, la), (b_path, lb)):
            if not LINE.fullmatch(line):
                # An x or z from the simulator is an error too, on either side.
                print(f"error: {path} line {i + 1} is not 288 words of 8 hexadecimal digits")
                sys.exit(2)
        if la != lb:
            bad.append(i)

    print(f"compared {count} programs: {len(bad)} mismatches")
    if bad:
        # The shortest program is the easiest to read.
        i = min(bad, key=lambda k: int(inputs[k].split()[0], 16))
        words = inputs[i].split()
        n, pc = int(words[0], 16), int(words[1], 16)
        print(f"program {i}: n={n} pc={pc:#x}")
        for k in range(n):
            print(f"  {pc + 4*k:#05x}: {words[33 + pc//4 + k]}")
        print("  " + " ".join(f"x{r}={words[1 + r]}" for r in range(1, 32)))
        for name, wa, wb in zip(NAMES, a[i].split(), b[i].split()):
            if wa != wb:
                print(f"  {name}: {a_path}: {wa}  {b_path}: {wb}")
        sys.exit(1)


if __name__ == "__main__":
    main()

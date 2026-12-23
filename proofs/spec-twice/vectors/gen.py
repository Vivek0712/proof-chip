#!/usr/bin/env python3
"""gen.py [--seed S] [--count N]: vectors to compare the two specifications of sort4.

Each line is a vector of 8 hexadecimal words: 4 inputs, then 4 claimed outputs. About half of the
claims are right. The others are changed in one way, but can still be right by chance, for example
if two equal words are swapped. This program does not say which claims are right.
"""
import argparse
import random

EDGES = [0, 1, 2, 0x7FFFFFFE, 0x7FFFFFFF, 0x80000000, 0x80000001, 0xFFFFFFFE, 0xFFFFFFFF]


def signed(w):
    return w - (1 << 32) if w >> 31 else w


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--seed", type=int, default=20261223)
    p.add_argument("--count", type=int, default=4000)
    a = p.parse_args()
    r = random.Random(a.seed)

    def word():
        kind = r.randrange(3)
        return r.getrandbits(32) if kind == 0 else r.choice(EDGES) if kind == 1 else r.randrange(4)

    for _ in range(a.count):
        xs = [word() for _ in range(4)]
        if r.random() < 0.3:  # equal words
            xs[r.randrange(4)] = r.choice(xs)
        ys = sorted(xs)
        if r.random() < 0.5:
            i, j = r.sample(range(4), 2)
            kind = r.randrange(6)
            if kind == 0:  # two words swapped
                ys[i], ys[j] = ys[j], ys[i]
            elif kind == 1:  # one word changed
                ys[i] = word()
            elif kind == 2:  # one bit changed
                ys[i] ^= 1 << r.randrange(32)
            elif kind == 3:  # one value duplicated, another lost
                ys[i] = ys[j]
                ys.sort()
            elif kind == 4:  # sorted as signed numbers
                ys.sort(key=signed)
            else:  # not sorted at all
                ys = list(xs)
        print(" ".join(f"{w:08x}" for w in xs + ys))


main()

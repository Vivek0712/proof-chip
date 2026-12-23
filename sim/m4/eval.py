#!/usr/bin/env python3
"""Independent reading of the expression language (docs/m4.md, sections 2 and 5).

It shares no code with rvcc: it is the second opinion on what an expression means.

    eval.py expected EXPRS            print `NNN.hex A0 HALT_PC RETIRED` for each case
    eval.py table EXPRS               print `NNN A0 LEN` for each case, to compare with rvcc
    eval.py images EXPRS DIR          check the fixed parts and the inputs of each image

EXPRS holds two lines for each case, as rvcc reads them: a postfix expression, then the inputs.
"""
import os
import sys

M32 = 0xFFFFFFFF
INPUTS, CODE = 0x400 // 4, 0x800 // 4
PROLOGUE = [0x00010137, 0x7FC0006F]
EPILOGUE = [0x100002B7, 0x00A2A823, 0x00100313, 0x0062A623, 0x00100073]


def signed(x):
    return x - (1 << 32) if x & 0x80000000 else x


OPS = {
    "+": lambda x, y: x + y,
    "-": lambda x, y: x - y,
    "&": lambda x, y: x & y,
    "|": lambda x, y: x | y,
    "^": lambda x, y: x ^ y,
    "<<": lambda x, y: x << (y & 31),
    ">>": lambda x, y: x >> (y & 31),
    ">>s": lambda x, y: signed(x) >> (y & 31),
}


def number(token):
    value = int(token, 16) if token.startswith("0x") else int(token, 10)
    if not 0 <= value <= M32:
        raise ValueError(f"{token} is not a 32-bit word")
    return value


class Case:
    """The value, code length and register need of one expression."""

    def __init__(self, expr, inputs):
        self.inputs = [number(t) for t in inputs.split()]
        assert len(self.inputs) <= 256
        self.inputs += [0] * (256 - len(self.inputs))
        self.length = self.ops = 0
        stack = []   # (value, need)
        for token in expr.split():
            if token in OPS:
                (y, need_y), (x, need_x) = stack.pop(), stack.pop()
                stack.append((OPS[token](x, y) & M32, max(need_x, 1 + need_y)))
                self.length += 1
                self.ops += 1
            elif token.startswith("x"):
                index = int(token[1:])
                assert 0 <= index < 256
                stack.append((self.inputs[index], 0))
                self.length += 1
            else:
                stack.append((number(token), 0))
                self.length += 2
        [(self.value, self.need)] = stack

    @property
    def halt_pc(self):
        return 0x800 + 4 * self.length + 16

    @property
    def retired(self):
        return self.length + 7


def read_cases(path):
    lines = open(path).read().split("\n")
    assert lines.pop() == "" and len(lines) % 2 == 0, "two lines for each case"
    return [Case(lines[i], lines[i + 1]) for i in range(0, len(lines), 2)]


def check_image(case, path):
    lines = open(path).read().split("\n")
    assert lines.pop() == "", "no newline at the end"
    assert all(len(w) == 8 and set(w) <= set("0123456789abcdef") for w in lines), "bad word"
    words = [int(w, 16) for w in lines]
    assert len(words) == CODE + case.length + 5, f"{len(words)} words"
    assert words[:2] == PROLOGUE, "prologue"
    assert not any(words[2:INPUTS]), "words between the prologue and the inputs"
    assert words[INPUTS:CODE] == case.inputs, "inputs"
    assert words[-5:] == EPILOGUE, "epilogue"
    for w in words[CODE:-5]:   # only LUI, ADDI, LW and register operations: no store, no jump
        assert w & 127 in (0x37, 0x13, 0x03, 0x33), f"unexpected instruction {w:08x}"


def main():
    command, path = sys.argv[1:3]
    cases = read_cases(path)
    if command == "expected":
        for i, c in enumerate(cases):
            print(f"{i:03d}.hex {c.value:08x} {c.halt_pc:08x} {c.retired}")
    elif command == "table":
        for i, c in enumerate(cases):
            print(f"{i:03d} {c.value:08x} {c.length}")
    elif command == "images":
        want = {f"{i:03d}.hex" for i in range(len(cases))}
        have = {f for f in os.listdir(sys.argv[3]) if f.endswith(".hex")}
        if want != have:
            sys.exit(f"error: missing images {sorted(want - have)}, extra images {sorted(have - want)}")
        for i, c in enumerate(cases):
            try:
                check_image(c, os.path.join(sys.argv[3], f"{i:03d}.hex"))
            except AssertionError as e:
                sys.exit(f"error: image {i:03d}.hex: {e}")
        print(f"image layout: {len(cases)} of {len(cases)} as documented")
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()

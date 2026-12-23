#!/usr/bin/env python3
"""compare.py VECTORS SV RATTLE: the last line of the output is a summary. Exit 0 only on agreement.

Requires at least 1,000 vectors, identical lines from both sides, and at least 100 vectors for each
of these verdicts: both clauses true, only `ascending` false, only `same` false.
"""
import sys
from collections import Counter

try:
    vectors, sv, rattle = ([line.split() for line in open(name)] for name in sys.argv[1:4])
except FileNotFoundError as error:
    print(f"PROBLEM: missing {error.filename}")
    sys.exit(1)
problems = []
if not len(vectors) == len(sv) == len(rattle):
    problems.append(f"line counts differ: {len(vectors)} vectors, {len(sv)} SV, {len(rattle)} Rattle")
if len(vectors) < 1000:
    problems.append("fewer than 1,000 vectors")
if any(len(a) != 6 for a in sv + rattle):
    problems.append("a line does not have 6 fields")
verdicts = sum(a[:2] != b[:2] for a, b in zip(sv, rattle))
outputs = sum(a[2:] != b[2:] for a, b in zip(sv, rattle))
for n, (x, a, b) in enumerate(zip(vectors, sv, rattle), 1):
    if a != b:
        print(f"line {n}: vector {' '.join(x)}: SV {' '.join(a)}, Rattle {' '.join(b)}")
kinds = Counter(tuple(a[:2]) for a in sv)
for kind in (("1", "1"), ("0", "1"), ("1", "0")):
    if kinds[kind] < 100:
        problems.append(f"verdict {kind} occurs only {kinds[kind]} times")
count = ", ".join(f"{''.join(k)}: {n}" for k, n in sorted(kinds.items()))
print(f"{len(vectors)} vectors, {verdicts} different verdicts, {outputs} different outputs, "
      f"verdicts (ascending, same) {count}" + "".join(f"; PROBLEM: {p}" for p in problems))
sys.exit(1 if problems or verdicts or outputs else 0)

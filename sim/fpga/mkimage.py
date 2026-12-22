#!/usr/bin/env python3
"""Convert a raw binary to the RAM image of proofchip_soc.

usage: mkimage.py program.bin image.hex

Writes 2048 little-endian 32-bit words, one per line, for $readmemh. Words the
program does not provide (.bss, stack) are filled with a5a5a5a5, so that
missing start-up code shows up.
"""
import sys

WORDS = 2048
FILL = 0xA5

if len(sys.argv) != 3:
    sys.exit(__doc__)
with open(sys.argv[1], "rb") as f:
    data = f.read()
if not data:
    sys.exit("error: %s is empty" % sys.argv[1])
if len(data) > 4 * WORDS:
    sys.exit("error: %s is %d bytes, the RAM has %d"
             % (sys.argv[1], len(data), 4 * WORDS))

data = data.ljust(4 * WORDS, bytes([FILL]))
with open(sys.argv[2], "w") as f:
    for i in range(0, len(data), 4):
        f.write("%08x\n" % int.from_bytes(data[i:i + 4], "little"))

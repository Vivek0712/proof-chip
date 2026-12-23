#!/usr/bin/env python3
"""mkrom.py IMAGE.bin OUT.hex OUT.v: a flat RV32I binary as hex words, and as a Verilog ROM.

An address outside the image reads 0, which is an illegal instruction, so the core stops there.
Prints the number of words.
"""
import struct
import sys

data = open(sys.argv[1], "rb").read()
assert data and len(data) % 4 == 0
words = struct.unpack(f"<{len(data) // 4}I", data)
with open(sys.argv[2], "w") as f:
    f.writelines(f"{w:08x}\n" for w in words)
with open(sys.argv[3], "w") as f:
    f.write("module rom(input wire [31:0] addr, output reg [31:0] data);\nalways @* case (addr)\n")
    f.writelines(f"32'd{4 * i}: data = 32'h{w:08x};\n" for i, w in enumerate(words))
    f.write("default: data = 32'h0;\nendcase\nendmodule\n")
print(len(words))

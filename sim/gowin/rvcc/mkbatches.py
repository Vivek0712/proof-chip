#!/usr/bin/env python3
"""Pack the rvcc images of M4 into ROM batches for proofchip_rvcc_tn4k.

usage: mkbatches.py IMAGES_DIR OUT_DIR [ROM_WORDS]

Reads IMAGES_DIR/expected.txt (NAME A0 HALT_PC RETIRED) and the images. Each
image is stored as: words 0..1 (prologue), its inputs (words 256 up to the
last non-zero input) and its code (words 512..). Every other word of the image
must be 0, which is checked. The ROM starts with the table (5 words per
image: base, ln<<16 | c, a0, halt pc, retired), then the image blocks. Writes OUT_DIR/bK.rom.hex, bK.tab.hex, bK.n and
bK.list, and negative variants of batch 0 for the tests: neg-a0, neg-pc,
neg-ret (one wrong expected value each) and neg-rom (one code word changed).
"""
import os, sys

src, out = sys.argv[1], sys.argv[2]
cap = int(sys.argv[3]) if len(sys.argv) > 3 else 4096
os.makedirs(out, exist_ok=True)

imgs = []
for line in open(os.path.join(src, "expected.txt")):
    name, a0, pc, ret = line.split()
    w = [int(x, 16) for x in open(os.path.join(src, name)).read().split()]
    assert len(w) > 512, name
    inputs = w[256:512]
    ln = max([i + 1 for i, v in enumerate(inputs) if v] or [0])
    for i in list(range(2, 256)):
        assert w[i] == 0, f"{name}: word {i} is not 0"
    block = w[0:2] + inputs[:ln] + w[512:]
    imgs.append(dict(name=name, a0=int(a0, 16), pc=int(pc, 16), ret=int(ret),
                     ln=ln, c=len(w) - 512, block=block))

batches, cur, used = [], [], 0
for im in imgs:
    n = len(im["block"]) + 5          # its block and its table entry
    assert n <= cap
    if used + n > cap:
        batches.append(cur); cur, used = [], 0
    cur.append(im); used += n
if cur:
    batches.append(cur)

def write(tag, batch, tweak=None):
    rom, tab, base = [], [], 5 * len(batch)
    for k, im in enumerate(batch):
        block = list(im["block"])
        a0, pc, ret = im["a0"], im["pc"], im["ret"]
        if tweak and k == 0:
            if tweak == "a0":  a0 ^= 1
            if tweak == "pc":  pc += 4
            if tweak == "ret": ret += 1
            if tweak == "rom": block[2 + im["ln"]] ^= 1 << 20   # first code word: imm bit
        rom += block
        tab += [base, (im["ln"] << 16) | im["c"], a0, pc, ret]
        base += len(block)
    rom = tab + rom
    assert len(rom) <= cap
    rom += [0] * (cap - len(rom))
    open(f"{out}/{tag}.rom.hex", "w").write("".join(f"{v:08x}\n" for v in rom))
    open(f"{out}/{tag}.tab.hex", "w").write("".join(f"{v & 0xffffffff:08x}\n" for v in tab))
    open(f"{out}/{tag}.n", "w").write(f"{len(batch)}\n")
    open(f"{out}/{tag}.list", "w").write("".join(im["name"] + "\n" for im in batch))

for b, batch in enumerate(batches):
    write(f"b{b}", batch)
for t in ("a0", "pc", "ret", "rom"):
    write(f"neg-{t}", batches[0], t)
open(f"{out}/batches", "w").write("".join(f"b{b}\n" for b in range(len(batches))))
print(f"{len(imgs)} images in {len(batches)} batches of at most {cap} words:",
      " ".join(str(len(b)) for b in batches))

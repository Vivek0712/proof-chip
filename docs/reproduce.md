# Reproducing the proofchip circuit evidence

This page is for an engineer outside the project who wants to check, on their own
machine, the circuit claims of M2 (iCE40, iCEBreaker) and M5 (Gowin, Sipeed Tang
Nano 4K). One command rebuilds both FPGA designs from source and re-runs every check
behind those claims. It prints a PASS/FAIL table and the sha256 of each bitstream.

No FPGA board is needed, and none was used. Nothing in the table is a hardware
result. What the checks do and do not cover is in [fpga.md](fpga.md) section 12
(M2), [gowin.md](gowin.md) sections 7 and 12 (M5), and [proofs.md](proofs.md)
(riscv-formal).

## 1. Quick start (Docker)

You need git, Docker (with BuildKit, the default since Docker 23) and about 6 GB
of disk. Linux or macOS on x86-64 or arm64.

```sh
git clone https://github.com/Vivek0712/proof-chip.git
cd proof-chip
docker build -t proofchip-repro proofs/repro            # downloads 1.1 GB from github.com
docker run --rm -v "$PWD:/src:ro" proofchip-repro all   # the full run
```

The container never writes to your checkout. It makes a fresh `git clone` of the
mounted directory at its current commit (`/src`, read-only), and runs
`proofs/repro/reproduce.sh` inside that clone. To check a commit or branch other
than the one checked out, add `-e PROOFCHIP_REF=<commit>`. Without the `-v`
option, it clones `https://github.com/Vivek0712/proof-chip.git` at `main`
instead (`-e PROOFCHIP_REPO=...` changes the URL).

To keep the logs and bitstreams, run it with a name and copy them out:

```sh
docker run --name repro -v "$PWD:/src:ro" proofchip-repro all
docker cp repro:/home/repro/proof-chip/sim/build/repro/run ./repro-logs
docker cp repro:/home/repro/proof-chip/build/fpga ./repro-ice40
docker cp repro:/home/repro/proof-chip/sim/build/gowin ./repro-gowin
docker rm repro
```

`m2` or `m5` instead of `all` runs only that half; `rvf` runs only the 44
riscv-formal checks. `all` is exactly `m2`, then `m5`, then `rvf`, so on a machine
with many cores the three can be run at the same time, in three containers, to
save time. `--no-repeat` skips the second build that checks that the bitstreams
are reproducible. It is for quick trials only: a run with it does not check the
reproducibility claim.

### How long it takes

Measured for M5 on one 14-core Apple-silicon Mac that was shared with other
heavy jobs (load average 40 to 140 on 14 cores), so an idle machine should be
several times faster:

| Step | Native (Homebrew) | Container (linux/arm64 VM on the same Mac) |
|---|---|---|
| `docker build` | - | 2568 s (most of it the 1.1 GB download and unpacking) |
| `m2-build`, `m2-repeat` | 169 s, 238 s | 234 to 261 s, 87 s |
| `m2-gatesim` | 531 s | 862 s |
| `m2-equiv` | 2277 s | 2422 s |
| `m5-build`, `m5-repeat` | 204 to 260 s, 230 s | 139 to 231 s |
| `m5-gatesim` | not completed through `reproduce.sh` (section 5.3); prover estimates about 60 min under this load | stopped after 6 of 16 runs, about 30 min (section 5.3) |
| `m5-equiv` | not completed through `reproduce.sh` (section 5.3); prover reports about 25 min idle | not run (section 5.3) |
| `rvformal` | 180 s | 351 s |

The long steps are the two equivalence proofs (with their broken-netlist runs)
and the M5 gate-level simulation. To make it fit in about an hour, run `m2`, `m5`
and `rvf` at the same time (three terminals or three containers) on a machine
with 8 or more free cores. That figure is an estimate. No run on an idle machine
was made, so it has not been measured.

## 2. What is pinned

`proofs/repro/Dockerfile` pins every input. The build stops if a checksum differs.

| Input | Pin |
|---|---|
| Base image | Debian 12 with git, make, curl, perl and python3: `ghcr.io/astral-sh/uv:python3.12-bookworm@sha256:85d4cb1a...` (the official `python:3.12-bookworm` image plus the `uv` binary, which is not used). Any Debian 12 image with those tools can be used instead: `--build-arg BASE=python:3.12-bookworm@sha256:<digest>`. |
| FPGA and proof tools | YosysHQ oss-cad-suite, dated build `2026-12-22`, from github.com, with its sha256 for linux-arm64 and linux-x64. It provides yosys, sby, bitwuzla, z3, iverilog, verilator, nextpnr-ice40, nextpnr-himbaechel (gowin), icestorm (icepack, icetime, icebox_vlog), apicula (`gowin_pack`) and openFPGALoader. |
| RISC-V compiler | xPack `riscv-none-elf-gcc` 15.2.0-1 from github.com, with its sha256. The image links it as `riscv64-unknown-elf-gcc`, the name the build scripts look for. |
| riscv-formal | commit `c992aa61fdfe`, pinned inside `contracts/run-proofs.sh`, cloned from github.com at run time. |
| Seeds | nextpnr seed 1 in both builds. No step uses randomness otherwise. |

Why this base image: the image was built while network access was limited to
github.com and pypi.org, so apt mirrors could not be used, and Debian's slim images
have no git or make. A Debian 12 image that already had them was used, pinned by
digest. The image's own file `/opt/PINNED` lists the archives and checksums, and
`reproduce.sh` prints it in its header.

## 3. Running natively (no container)

`reproduce.sh` runs the same way on a machine that has the tools on its PATH. On
macOS with Homebrew, the project was checked with: yosys 0.72, sby 0.72, bitwuzla
0.11.1, z3 5.5.0, icarus-verilog 13.0, nextpnr-ice40 and nextpnr-himbaechel 0.11.1,
icestorm 1.2, apicula 0.36, verilator 5.054 (for the M5 simulations),
riscv64-elf-gcc 16.2.0 (binutils 2.47), git, make and python3. Then, from a fresh clone:

```sh
git clone https://github.com/Vivek0712/proof-chip.git && cd proof-chip
proofs/repro/reproduce.sh all
```

The first line of the table, `tools`, fails if a tool is missing, and names it.
The other lines still run, so the logs show what else depends on it.

## 4. The table, line by line

Every line is PASS or FAIL, followed by its wall time in seconds and a short
detail. The full output of each step is in `sim/build/repro/run/<item>.log`; the
table is also in `sim/build/repro/run/summary.txt`. `reproduce.sh` exits 0 only if
every line is PASS. A step whose script is not in the checkout is a FAIL ("not in
this checkout"), never skipped.

| Line | Command it runs | PASS means |
|---|---|---|
| `tools` | (version check) | Every tool needed for the chosen half is on the PATH. The header lists their versions. |
| `m2-build` | `sim/fpga/build.sh` | The six iCE40 bitstreams (fib, sort, primes and three hardware tests) were synthesised, placed and routed with seed 1, and nextpnr met the 12 MHz constraint (it is run without `--timing-allow-fail`). |
| `m2-gatesim` | `sim/fpga/run-gatesim.sh --no-build` | 21 of 21 simulations passed: each of the six programs on the RTL, on the synthesised netlist and on the routed netlist that `icebox_vlog` extracts from the bitstream's ASCII form, with the UART text and LEDs checked at the pins; plus one negative test per level (a wrong expected character must be caught). |
| `m2-equiv` | `proofs/equiv/run-equiv.sh --netlist build/fpga/fib.json --negative` | The `proofchip_core` module in the netlist that nextpnr placed is proved equal to `rtl/proofchip_core.v` for all time (2-induction, Bitwuzla); the cover check shows the proof is not vacuous; and every deliberately broken netlist (11) is rejected with a counterexample from reset. |
| `m2-repeat` | `sim/fpga/build.sh` again | The second build gives byte-identical bitstreams. |
| `m5-build` | `sim/gowin/build.sh` | The Tang Nano 4K `.fs` bitstream was built (yosys `synth_gowin`, nextpnr-himbaechel with a fixed seed, `gowin_pack`) and routed Fmax meets the chosen clock. |
| `m5-gatesim` | `sim/gowin/run-gatesim.sh` | fib, sort and primes give the M2 results on the RTL, the synthesised and the routed netlist of the board design, the LED behaves as specified at the pin, and the negative tests fail as intended. |
| `m5-equiv` | `proofs/equiv-gowin/run.sh` | Three items, each PASS. P1: `proofchip_core` in the Gowin synthesis netlist that nextpnr places is proved equal to the RTL for all time (2-induction), the cover check passes, and at least ten broken netlists are rejected. P1s: the same for a standalone `synth_gowin` of the core. P2: the routed netlist written back by nextpnr is proved equal to the synthesis netlist, and its broken copies are rejected. Exactly what is proved, and which cell models are trusted, is in [gowin.md](gowin.md) section 11.2. |
| `m5-repeat` | `sim/gowin/build.sh` again | The second build gives a byte-identical `.fs`. |
| `rvformal` | `contracts/run-proofs.sh 8 bitwuzla` | All 44 riscv-formal checks of the core against the RV32I specification pass (`proofs: 44/44 PASS`). |

Below the table, `BITSTREAMS` lists the sha256 of each `build/fpga/*.bin`
(iCE40) and `sim/build/gowin/*.fs` (Gowin).

### Should my hashes match yours?

Only with the same tools. A bitstream depends on the exact versions of yosys,
nextpnr, the packer and the compiler that built the firmware in it. The Docker
image built from the Dockerfile on the same CPU architecture should give the
hashes in section 5 (only linux/arm64 was tried); a native build with other tool versions will give different
ones, and that is expected. What `reproduce.sh` does require is that two builds in
the same environment are identical (`m2-repeat`, `m5-repeat`).

## 5. Expected output

These are the outputs of the runs made for M5 on 2026-12-23, each from a fresh
`git clone`, on one Mac (Apple silicon, 14 cores). The Mac was shared with
several other jobs at the time (load average 40 to 140), so the times are 3 to 8
times longer than on an idle machine. The full logs are not committed.

### 5.1 Native, macOS (Homebrew tools listed in section 3)

`reproduce.sh all` from a fresh clone at `8e61d33`. That commit did not yet have
the M5 proof and simulation scripts, so those two lines are FAIL "not in this
checkout" here; that is the intended behaviour for a missing step. What is known
about the M5 lines is in section 5.3.

```
item           result    sec  detail
tools          PASS       0  all 15 tools and a RISC-V gcc found
m2-build       PASS     169  6 bitstreams; constraint 12 MHz, fib Fmax 16.48 MHz (nextpnr), 16.34 MHz (icetime)
m2-gatesim     PASS     531  21 of 21 runs PASS (rtl, synth, routed x fib sort primes bus trap done + 1 negative)
m2-equiv       PASS    2277  prove PASS, cover     PASS, 11 of 11 broken netlists rejected
m2-repeat      PASS     238  second build gives the same 7 bitstream hashes
m5-build       PASS     204  3 .fs (proofchip + 2 simulation variants); constraint 27 MHz, proofchip Fmax 37.39 MHz
m5-gatesim     FAIL       0  not in this checkout: sim/gowin/run-gatesim.sh
m5-equiv       FAIL       0  not in this checkout: proofs/equiv-gowin/run.sh
m5-repeat      PASS     230  second build gives the same 3 bitstream hashes
rvformal       PASS     180  proofs: 44/44 PASS

BITSTREAMS (sha256)
2228be440edde51fa447e6cf110a62f748f13c93ef117a4cfd41a6f6b7ccfa6c  build/fpga/bus.bin
5a40d3618cba42feff4295a89211caff2f2c83617e5c3bdb9f07c5575185d12f  build/fpga/done.bin
68b6ac33e3c4562a3b739309f10fe606e153addb37eb9c815961cdbe2cb5af9f  build/fpga/fib.bin
0ac978c991fa019173a54a4494b8301579c964d865e03ce25938ef6971a649e6  build/fpga/primes.bin
68b6ac33e3c4562a3b739309f10fe606e153addb37eb9c815961cdbe2cb5af9f  build/fpga/proofchip.bin
e2420eadd1393cd226795c5bf3c2e6b814d61cc0fa9af9026fd55b40a3c090e4  build/fpga/sort.bin
766d62a2d0c7bffff506d8bbd9093fc018bd5b4fa217dae90ffdc82b5d1eba39  build/fpga/trap.bin
0b1428e95b5ab759b5cb1c39197a6b65334f1655a5826c8e169b0e517c5b15bf  sim/build/gowin/proofchip.fs
21c54c93efce3b0f5ca816094dd054b12075199fdd1fd93c24ea3dd4fc3901d4  sim/build/gowin/suite_break2.fs
9f33cd39c5b1e142d12d985ed8a439ad8d9128d57aec0cbe02af37942e2099e2  sim/build/gowin/suite_trap.fs
```

(The extra spaces after `cover` were a cosmetic bug in the detail text, since
fixed.) `proofchip.bin` is a copy of `fib.bin`, so the two hashes are equal.

### 5.2 Container (`proofchip-repro`, linux/arm64)

Image built from `proofs/repro/Dockerfile` (2568 s, image id `bdf8854fd3ed`).
The tool versions it reports: Yosys 0.72+51 (git `8721d6128`), SBY 0.72,
Bitwuzla 0.9.1, Icarus Verilog 14.0 (devel), nextpnr-ice40 and
nextpnr-himbaechel `nextpnr-0.11.1-224-ga3fdf752`, xPack GCC 15.2.0, Python
3.12.12. The three parts were run at the same time in three containers, each a
fresh clone of `/src`.

`reproduce rvf` at `8043f58`, exit 0, 374 s wall:

```
tools          PASS       0  all 9 tools and a RISC-V gcc found
rvformal       PASS     351  proofs: 44/44 PASS
```

`reproduce m2` at `8043f58`, exit 0, 3652 s wall, `REPRODUCE PASS`:

```
item           result    sec  detail
tools          PASS       0  all 13 tools and a RISC-V gcc found
m2-build       PASS     261  6 bitstreams; constraint 12 MHz, fib Fmax 17.34 MHz (nextpnr), 16.38 MHz (icetime)
m2-gatesim     PASS     862  21 of 21 runs PASS (rtl, synth, routed x fib sort primes bus trap done + 1 negative)
m2-equiv       PASS    2422  prove PASS, cover PASS, 11 of 11 broken netlists rejected
m2-repeat      PASS      87  second build gives the same 7 bitstream hashes

BITSTREAMS (sha256)
8982bb14ab5724f785aba1c62388365cd1dbb0181777fe61416d3769d2fdec68  build/fpga/bus.bin
3581c740e3df536e6a1c4784f23893e4ee7f547483b2317529a539d34fa1cdc9  build/fpga/done.bin
419ab383965fc66bcc95cb7b81e383e35a86a922b32bb46f4ff8ad4635a7d437  build/fpga/fib.bin
e12d635ad6c6383f323dddb2adf18205603280ab686f43b2db59ec779903c44a  build/fpga/primes.bin
419ab383965fc66bcc95cb7b81e383e35a86a922b32bb46f4ff8ad4635a7d437  build/fpga/proofchip.bin
c99a03e91e453da6724bfb7c3136c637378b3814cb945b7cef82d15d264644b1  build/fpga/sort.bin
c7366d68de578aa3a81730c674a60185070444e4ef486d3843055584c9025e04  build/fpga/trap.bin
```

`reproduce m5` at `53ff907`: stopped by hand after about 31 minutes, see
section 5.3. Completed before the stop:

```
tools          PASS       0  all 12 tools and a RISC-V gcc found
m5-build       PASS     139  3 .fs (proofchip + 2 simulation variants); constraint 27 MHz, proofchip Fmax 30.74 MHz
```

and 6 of the 16 gate-level runs of `sim/gowin/run-gatesim.sh`, all PASS:
`iv-rtl-suite-u12`, `iv-rtl-break2`, `iv-rtl-trap`, `vl-rtl-suite`, and the
negatives `neg-rtl-char` and `neg-rtl-code` (both caught as intended). These are
all RTL-level runs; no synthesised or routed netlist run had finished.

Gowin bitstream hashes in the container:

```
7830597ac32f47f1f9715a732ba63ce99e524fa0d555c3ec07e8da3763335b34  sim/build/gowin/proofchip.fs
3eca74abb1366bc1644074202b7053115f76b42874632c3a5bd999e711bd2933  sim/build/gowin/suite_break2.fs
196bbd6b0c953fe6cf9b6e7aac5ff20ee7fb6e0832d81eef163b239d81ed97a7  sim/build/gowin/suite_trap.fs
```

An earlier container run, at `8043f58` from another fresh clone (stopped for the
reason in section 5.3), built the same `proofchip.fs` (`7830597a...`). The
design sources are the same at both commits. This is a reproducibility check in
the container, but it is not the `m5-repeat` line. The hashes differ from the
Mac's (`0b1428e9...`), as expected, because nextpnr, Yosys and GCC differ (section 4).

### 5.3 What was not completed, and why

- **`m5-gatesim` and `m5-equiv` through `reproduce.sh`, natively and in the
  container.** The first M5 runs (at `119ee3e` and `8043f58`) used a
  `run-gatesim.sh` that judged every `break2` run as FAIL, because that image
  rightly prints `suite FAIL sort`. `prover` fixed this in `a35c405`, so those
  runs were stopped. The runs started again at `53ff907` competed for the CPU with
  the prover's own final runs of the same scripts on the same netlists. The
  native run was stopped at the prover's request. The container run was stopped
  when it was clear that it could not finish before the deadline (6 of 16
  simulations after 31 minutes, with the M5 proofs still to come).
- So the table line PASS for `m5-gatesim` and `m5-equiv` has **not** been
  observed from `reproduce.sh` in a fresh clone. The prover ran the same two
  scripts directly on the shared checkout's build. Those results, and the netlist
  hashes they apply to, are in [gowin.md](gowin.md) sections 11.2 and 11.4. They
  are the prover's results, not the reproduce run's.
- **`m5-repeat`** passed natively (section 5.1, `8e61d33`). In the container it
  was not reached. The two separate container builds above gave the same hash.
- **`reproduce.sh all` as one run with every line PASS** was not observed in
  either environment.
- **The M5 design changed after these runs.** Commit `b815952` (after `53ff907`)
  added three external LED outputs to the board top and its CST, and `66a31e9`
  grew `run-gatesim.sh` from 16 to 20 runs. The Gowin hashes and the M5 lines on
  this page are for the design before `b815952`. A build at a later commit will
  give other Gowin hashes. The M2 and riscv-formal results do not depend on
  these files.

## 6. What a PASS does not show

- Nothing was run on a board. Timing is nextpnr's static estimate for one seed.
- The bitstream packers (`icepack`, `gowin_pack`), the bitstream formats, the FPGA
  chips, and the tools' cell models are trusted, not proved.
- The equivalence proofs cover the core; the SoC around it (RAM, UART, LED logic)
  is checked by simulation. M5's post-route check is described exactly in
  [gowin.md](gowin.md) section 11.2.
- riscv-formal checks the RTL against its RV32I model with bounded depths, as set
  in `contracts/checks.cfg`.

## 7. CI

`proofs/repro/github-workflow.yml` is a proposed GitHub Actions workflow. It is
not active: the owner can copy it to `.github/workflows/reproduce.yml`. It builds
the image, runs `reproduce all` on a fresh clone of the pushed commit, adds the
table to the job summary, and keeps the logs and bitstreams as an artifact. It
passes `--rvf-jobs 4` because the standard runner has 4 CPUs. It has been checked
with actionlint, but it has not been run on GitHub.

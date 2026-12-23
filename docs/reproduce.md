# Reproducing the proofchip circuit evidence

This page is for an engineer outside the project who wants to check, on their own
machine, the circuit claims of M2 (iCE40, iCEBreaker) and M5 (Gowin, Sipeed Tang
Nano 4K). One command rebuilds both FPGA designs from source and re-runs every check
behind those claims. It prints a PASS/FAIL table and the sha256 of each bitstream.

No FPGA board is needed, and none was used. Nothing in the table is a hardware
result. What the checks do and do not cover is in [fpga.md](fpga.md) section 12
(M2), [gowin.md](gowin.md) sections 7 and 12 (M5), and [proofs.md](proofs.md)
(riscv-formal).

## 1. Quick start (Docker, about RESULT_DOCKER_TOTAL)

You need git, Docker (with BuildKit, the default since Docker 23) and about 6 GB
of disk. Linux or macOS on x86-64 or arm64.

```sh
git clone https://github.com/Vivek0712/proof-chip.git
cd proof-chip
docker build -t proofchip-repro proofs/repro            # about RESULT_IMAGE_TIME, 1.1 GB download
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

`m2` or `m5` instead of `all` runs only that half, and skips riscv-formal.
`--no-repeat` skips the second build that checks that the bitstreams are
reproducible (it saves about a third of the build time).

## 2. What is pinned

`proofs/repro/Dockerfile` pins every input. The build stops if a checksum differs.

| Input | Pin |
|---|---|
| Base image | Debian 12 with git, make, curl, perl and python3: `ghcr.io/astral-sh/uv:python3.12-bookworm@sha256:85d4cb1a...` (the official `python:3.12-bookworm` image plus the `uv` binary, which is not used). Any Debian 12 image with those tools can be used instead: `--build-arg BASE=python:3.12-bookworm@sha256:<digest>`. |
| FPGA and proof tools | YosysHQ oss-cad-suite, dated build `2026-12-22`, from github.com, with its sha256 for linux-arm64 and linux-x64. It provides yosys, sby, bitwuzla, z3, iverilog, nextpnr-ice40, nextpnr-himbaechel (gowin), icestorm (icepack, icetime, icebox_vlog), apicula (`gowin_pack`) and openFPGALoader. |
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
icestorm 1.2, apicula 0.36, riscv64-elf-gcc 16.2.0 (binutils 2.47), git, make and
python3. Then, from a fresh clone:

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
| `m5-equiv` | `proofs/equiv-gowin/run.sh` | The Gowin netlist of the core is proved equal to the RTL (unbounded), the cover check passes, at least ten broken netlists are rejected, and the post-route check passes as far as docs/gowin.md section 11.2 says. |
| `m5-repeat` | `sim/gowin/build.sh` again | The second build gives a byte-identical `.fs`. |
| `rvformal` | `contracts/run-proofs.sh 8 bitwuzla` | All 44 riscv-formal checks of the core against the RV32I specification pass (`proofs: 44/44 PASS`). |

Below the table, `BITSTREAMS` lists the sha256 of each `build/fpga/*.bin`
(iCE40) and `sim/build/gowin/*.fs` (Gowin).

### Should my hashes match yours?

Only with the same tools. A bitstream depends on the exact versions of yosys,
nextpnr, the packer and the compiler that built the firmware in it. The Docker
image built from the Dockerfile on the same CPU architecture should give the
hashes in section 5; a native build with other tool versions will give different
ones, and that is expected. What `reproduce.sh` does require is that two builds in
the same environment are identical (`m2-repeat`, `m5-repeat`).

## 5. Expected output

RESULT_EXPECTED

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

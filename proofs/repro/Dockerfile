# Pinned container for proofs/repro/reproduce.sh (see docs/reproduce.md).
#
# Every input is pinned: the base image by digest, and each downloaded archive
# by URL and sha256 (the build stops if a checksum differs). Downloads come only
# from github.com. linux/amd64 and linux/arm64 are supported.
#
#   docker build -t proofchip-repro proofs/repro
#   docker run --rm -v "$PWD:/src:ro" proofchip-repro all   # fresh clone of this checkout, run all
#
# Base image: Debian 12 (bookworm) with git, make, curl, perl (shasum) and
# python3 already installed, so that no apt mirror is needed. The default is the
# image ghcr.io/astral-sh/uv:python3.12-bookworm, which is the official
# python:3.12-bookworm image plus the uv binary (uv is not used). Any Debian 12
# image with those tools works: pass --build-arg BASE=python:3.12-bookworm@sha256:...
ARG BASE=ghcr.io/astral-sh/uv:python3.12-bookworm@sha256:85d4cb1afa769a7338e095b927bee941cf5ec92266c7424b3f6c0f2748567248
FROM ${BASE}

# YosysHQ oss-cad-suite, dated build 2026-12-22: yosys, sby, nextpnr-ice40,
# nextpnr-himbaechel (gowin), icestorm (icepack, icetime, icebox_vlog), apicula
# (gowin_pack), iverilog, bitwuzla, z3, openFPGALoader, and its own python3.
ARG OSS_CAD_DATE=2026-12-22
ARG OSS_CAD_SHA256_ARM64=95a1f1d69f1fff3b9994a8c39914280d783448c21d50af893f64e927d886b50b
ARG OSS_CAD_SHA256_X64=6a023ae68253755925c649da558f60a2ec11c975f95d70f2430b51f2aae6cf07

# xPack RISC-V bare-metal GCC 15.2.0-1 (gcc and binutils). The M2 and M5 build
# scripts look for riscv64-unknown-elf-*, so the tools get those names as links.
ARG XPACK_GCC_VERSION=15.2.0-1
ARG XPACK_GCC_SHA256_ARM64=4e60e2a54c16385e4e2476d08240f857495d5a61609d97e1ee49f72875a6ec1e
ARG XPACK_GCC_SHA256_X64=aaaa8060c914851a3e5ee1ba82cc3d6f80972f90638a05c6e823a37557a33758

ARG TARGETARCH
SHELL ["/bin/bash", "-euo", "pipefail", "-c"]

RUN case "${TARGETARCH:-$(dpkg --print-architecture)}" in \
        arm64) arch=arm64; oss_sha=$OSS_CAD_SHA256_ARM64; gcc_sha=$XPACK_GCC_SHA256_ARM64 ;; \
        amd64) arch=x64;   oss_sha=$OSS_CAD_SHA256_X64;   gcc_sha=$XPACK_GCC_SHA256_X64 ;; \
        *) echo "unsupported architecture ${TARGETARCH}" >&2; exit 1 ;; \
    esac; \
    d=${OSS_CAD_DATE//-/}; \
    curl -fsSL -o /tmp/oss.tgz \
        "https://github.com/YosysHQ/oss-cad-suite-build/releases/download/${OSS_CAD_DATE}/oss-cad-suite-linux-${arch}-${d}.tgz"; \
    echo "${oss_sha}  /tmp/oss.tgz" | sha256sum -c -; \
    tar -xzf /tmp/oss.tgz -C /opt; rm /tmp/oss.tgz; \
    curl -fsSL -o /tmp/gcc.tgz \
        "https://github.com/xpack-dev-tools/riscv-none-elf-gcc-xpack/releases/download/v${XPACK_GCC_VERSION}/xpack-riscv-none-elf-gcc-${XPACK_GCC_VERSION}-linux-${arch}.tar.gz"; \
    echo "${gcc_sha}  /tmp/gcc.tgz" | sha256sum -c -; \
    mkdir -p /opt/riscv-gcc; tar -xzf /tmp/gcc.tgz -C /opt/riscv-gcc --strip-components=1; rm /tmp/gcc.tgz; \
    mkdir -p /opt/riscv-gcc/alias; \
    for t in /opt/riscv-gcc/bin/riscv-none-elf-*; do \
        ln -s "$t" "/opt/riscv-gcc/alias/riscv64-unknown-elf-${t##*/riscv-none-elf-}"; \
    done; \
    printf 'oss-cad-suite %s (%s)\nxpack riscv-none-elf-gcc %s (%s)\n' \
        "$OSS_CAD_DATE" "$oss_sha" "$XPACK_GCC_VERSION" "$gcc_sha" > /opt/PINNED

# oss-cad-suite comes first in PATH, so its tools win over anything in the base
# image. Its tools run on its own bundled python; it puts no python3 in bin/, so
# the repo's python scripts use the base image's python3 (3.12).
ENV PATH=/opt/oss-cad-suite/bin:/opt/riscv-gcc/alias:$PATH \
    LC_ALL=C.UTF-8 \
    PROOFCHIP_REPO=https://github.com/Vivek0712/proof-chip.git

COPY entrypoint.sh /usr/local/bin/reproduce
RUN chmod 755 /usr/local/bin/reproduce && useradd -m -u 1000 repro
USER repro
WORKDIR /home/repro
ENTRYPOINT ["/usr/local/bin/reproduce"]
CMD ["all"]

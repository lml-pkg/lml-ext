#!/bin/sh
# Linux host-side throughput tool. No timed execution during the build.
set -eu
cd "$(dirname "$0")/.."
runner=${LML_DIR:-../lml}/tools
std=${LML_STD_DIR:-../lml-std}
mkdir -p build
tmp=$(mktemp -d build/kernel.XXXXXX)
trap 'rm -rf "$tmp"' EXIT
# Keep core's freestanding memory symbols out of the host process.
arch=$(uname -m)
case "$arch" in
    x86_64|amd64) core_arch="$std/core/core_linux_x64.ll" ;;
    aarch64|arm64) core_arch="$std/core/core_linux_arm64.ll" ;;
    *) echo "Unsupported Linux host arch: $arch" >&2; exit 1 ;;
esac
llvm-extract --func=lml_iclamp "$std/core/core.ll" -o "$tmp/clamp.bc"
llvm-extract --func=lml_cpu_relax "$core_arch" -o "$tmp/relax.bc"
clang -std=c17 -O3 -ffp-contract=off -Wall -Wextra -Werror -Wno-override-module \
    -ffunction-sections -fdata-sections -Wl,--gc-sections -pthread -I"$runner" \
    "$runner/microbench.c" tools/kernels.c linalg/matrix.ll sampling/sampling.ll sampling/sequences.ll \
    gfx/gfx_canvas.ll "$tmp/clamp.bc" "$tmp/relax.bc" "$std"/math/*.ll -lm -o build/microbench

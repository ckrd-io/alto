#!/bin/sh
# Cross-compile Alto for t4g (Graviton 2, neoverse-n1).
# Upstream `just graviton-binaries` targets neoverse-512tvb (Graviton 3+). Do not use that for these AMIs.
set -eu
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
zig_cc=${ZIG_CC:-"$root/scripts/zig-cc"}
if [ ! -x "$zig_cc" ]; then
  echo "graviton2: missing zig linker wrapper at $zig_cc" >&2
  exit 1
fi
export CC_aarch64_unknown_linux_gnu="$zig_cc"
export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU_LINKER="$zig_cc"
export CFLAGS_aarch64_unknown_linux_gnu="${CFLAGS_aarch64_unknown_linux_gnu:--mcpu=neoverse_n1}"
export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU_RUSTFLAGS="-C target-cpu=neoverse-n1"
export CARGO_BUILD_JOBS="${CARGO_BUILD_JOBS:-1}"
mem_kb=$(awk '/MemAvailable/ {print $2}' /proc/meminfo)
if [ "${mem_kb:-0}" -lt 6000000 ] && [ -z "${CARGO_PROFILE_RELEASE_LTO:-}" ]; then
  echo "graviton2: ${mem_kb} kB available, building without release LTO so rustc can finish" >&2
  export CARGO_PROFILE_RELEASE_LTO=false
  export CARGO_PROFILE_RELEASE_CODEGEN_UNITS=16
fi
cd "$root"
pkg=${PACKAGE:-alto-indexer}
cargo build --release --target aarch64-unknown-linux-gnu -p "$pkg" "$@"

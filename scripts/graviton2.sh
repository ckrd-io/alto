#!/bin/sh
# Cross-compile Alto for t4g (Graviton 2, neoverse-n1).
# Upstream `just graviton-binaries` targets neoverse-512tvb (Graviton 3+). Do not use that for these AMIs.
set -eu
root=$(CDPATH='' cd -- "$(dirname "$0")/.." && pwd)
zig_cc=${ZIG_CC:-"$root/scripts/zig-cc"}
zig_bin=${ZIG:-/tmp/zig/zig}

export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU_RUSTFLAGS="-C target-cpu=neoverse-n1"

mem_kb=$(awk '/MemAvailable/ {print $2}' /proc/meminfo 2>/dev/null || echo 0)
if [ "${mem_kb:-0}" -gt 0 ] && [ "${mem_kb:-0}" -lt 6000000 ] && [ -z "${CARGO_PROFILE_RELEASE_LTO:-}" ]; then
  echo "graviton2: ${mem_kb} kB available, building without release LTO so rustc can finish" >&2
  export CARGO_PROFILE_RELEASE_LTO=false
  export CARGO_PROFILE_RELEASE_CODEGEN_UNITS=16
fi

build_explorer() {
  if [ "${ALTO_BUILD_EXPLORER:-0}" != "1" ]; then
    return 0
  fi
  if [ "${ALTO_FORCE_EXPLORER:-0}" != "1" ] && [ -f "$root/explorer/build/index.html" ]; then
    return 0
  fi
  if command -v npm >/dev/null 2>&1; then
    (
      cd "$root/explorer"
      npm ci --no-audit --no-fund
      npm run build:react
    )
    return 0
  fi
  if command -v podman >/dev/null 2>&1; then
    node_image=${ALTO_NODE_IMAGE:-docker.io/library/node:22-slim}
    podman run --rm --userns=keep-id \
      -e HOME=/tmp \
      -e npm_config_cache=/tmp/.npm \
      -v "$root:/work" \
      -w /work/explorer \
      "$node_image" \
      sh -c 'npm ci --no-audit --no-fund && npm run build:react'
    return 0
  fi
  echo "graviton2: cannot build explorer (neither npm nor podman found)" >&2
  exit 1
}

packages=${PACKAGES:-${PACKAGE:-alto-indexer}}

build_explorer

have_native_zig=0
if [ -x "$zig_cc" ] && [ -x "$zig_bin" ] && command -v rustup >/dev/null 2>&1; then
  if rustup target list --installed 2>/dev/null | grep -qx 'aarch64-unknown-linux-gnu'; then
    have_native_zig=1
  fi
fi

if [ "$have_native_zig" = "1" ] && [ "${ALTO_GRAVITON2_CONTAINER:-0}" != "1" ]; then
  export CC_aarch64_unknown_linux_gnu="$zig_cc"
  export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU_LINKER="$zig_cc"
  export CFLAGS_aarch64_unknown_linux_gnu="${CFLAGS_aarch64_unknown_linux_gnu:--mcpu=neoverse_n1}"
  export CARGO_BUILD_JOBS="${CARGO_BUILD_JOBS:-1}"
  cd "$root"
  pkg_args=""
  for p in $packages; do
    pkg_args="$pkg_args -p $p"
  done
  # shellcheck disable=SC2086
  exec cargo build --release --locked --target aarch64-unknown-linux-gnu $pkg_args "$@"
fi

if ! command -v podman >/dev/null 2>&1; then
  echo "graviton2: missing native zig/aarch64 rust target and podman is not available" >&2
  exit 1
fi

builder_image=${ALTO_GRAVITON2_BUILDER_IMAGE:-localhost/alto-graviton2-builder:bookworm}
base_rust_image=${ALTO_RUST_IMAGE:-docker.io/library/rust:1-bookworm}
if ! podman image exists "$builder_image" 2>/dev/null; then
  cfile_dir=$(mktemp -d)
  trap 'rm -rf "$cfile_dir"' EXIT
  cat >"$cfile_dir/Containerfile" <<EOF
FROM $base_rust_image
RUN apt-get update && apt-get install -y --no-install-recommends gcc-aarch64-linux-gnu libc6-dev-arm64-cross && rm -rf /var/lib/apt/lists/*
RUN rustup target add aarch64-unknown-linux-gnu
EOF
  podman build -t "$builder_image" -f "$cfile_dir/Containerfile" "$cfile_dir"
  rm -rf "$cfile_dir"
  trap - EXIT
fi

cargo_home=${ALTO_CARGO_HOME:-"$root/.docker-cache/cargo"}
mkdir -p "$cargo_home"
jobs=${CARGO_BUILD_JOBS:-$(nproc 2>/dev/null || echo 2)}

pkg_args=""
for p in $packages; do
  pkg_args="$pkg_args -p $p"
done

# shellcheck disable=SC2086
exec podman run --rm --userns=keep-id \
  -e CARGO_HOME=/cargo-home \
  -e CC_aarch64_unknown_linux_gnu=aarch64-linux-gnu-gcc \
  -e CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU_LINKER=aarch64-linux-gnu-gcc \
  -e CFLAGS_aarch64_unknown_linux_gnu="${CFLAGS_aarch64_unknown_linux_gnu:--mcpu=neoverse-n1}" \
  -e CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU_RUSTFLAGS="-C target-cpu=neoverse-n1" \
  -e CARGO_BUILD_JOBS="$jobs" \
  ${CARGO_PROFILE_RELEASE_LTO:+-e CARGO_PROFILE_RELEASE_LTO="$CARGO_PROFILE_RELEASE_LTO"} \
  ${CARGO_PROFILE_RELEASE_CODEGEN_UNITS:+-e CARGO_PROFILE_RELEASE_CODEGEN_UNITS="$CARGO_PROFILE_RELEASE_CODEGEN_UNITS"} \
  -v "$root:/work" \
  -v "$cargo_home:/cargo-home" \
  -w /work \
  "$builder_image" \
  cargo build --release --locked --target aarch64-unknown-linux-gnu $pkg_args "$@"

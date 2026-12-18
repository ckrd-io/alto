#!/bin/sh
# Print the devnet generate command. Set ALTO_GENERATE=1 to run it.
# Output must be outside the repo. Never commit the keys.
set -eu
root=$(CDPATH='' cd -- "$(dirname "$0")/.." && pwd)
mode=${ALTO_GENERATE_MODE:-remote}
if [ "${1:-}" = "local" ]; then
  mode=local
  shift
fi
out=${ALTO_GENERATE_DIR:-}
if [ -z "$out" ]; then
  out=$(mktemp -d)
  echo "devnet-generate: artifacts would be written to $out" >&2
fi
case "$out" in
  "$root"|"$root"/*)
    echo "devnet-generate: refusing to write keys inside the repo" >&2
    exit 1
    ;;
esac

use_container=0
if [ -n "${ALTO_DEPLOY_BIN:-}" ] && [ -x "${ALTO_DEPLOY_BIN}" ]; then
  set -- "${ALTO_DEPLOY_BIN}" generate
elif [ -x "$root/target/release/deploy" ] && [ "${ALTO_GENERATE_CONTAINER:-0}" != "1" ]; then
  set -- "$root/target/release/deploy" generate
else
  if [ "${ALTO_GENERATE_CONTAINER:-0}" = "1" ]; then
    use_container=1
  elif command -v podman >/dev/null 2>&1; then
    if ! command -v cargo >/dev/null 2>&1; then
      use_container=1
    elif command -v rustc >/dev/null 2>&1; then
      rustc_minor=$(rustc --version 2>/dev/null | awk '{split($2, v, "."); print v[2]}')
      if [ -n "${rustc_minor:-}" ] && [ "$rustc_minor" -lt 95 ] 2>/dev/null; then
        use_container=1
      fi
    fi
  fi
  set -- cargo run --locked --manifest-path "$root/Cargo.toml" --bin deploy --release -- generate
fi

set -- "$@" \
  --peers 4 \
  --bootstrappers 1 \
  --worker-threads 1 \
  --blocking-threads 8 \
  --storage-buffer-pool-max-per-class 128 \
  --network-buffer-pool-max-per-class 64 \
  --log-level info \
  --mailbox-size 256 \
  --deque-size 64 \
  --signature-threads 1 \
  --block-size 0 \
  --leader-mode stable \
  --leader-delay-ms 100 \
  --leader-term-length 1000 \
  --leader-optimistic-views 48 \
  --indexer-database /var/lib/alto-indexer/indexer.sqlite \
  --output "$out"
if [ "$mode" = "local" ]; then
  set -- "$@" local --start-port 3000 --indexers "http://127.0.0.1:8080:4"
else
  set -- "$@" remote \
    --regions us-east-1,us-east-2,us-west-1,us-west-2 \
    --instance-type t4g.micro \
    --storage-size 8 \
    --monitoring-instance-type t4g.micro \
    --monitoring-storage-size 8 \
    --dashboard "$root/deploy/dashboard.json" \
    --indexer
fi
printf '%s\n' "$*"
if [ "${ALTO_GENERATE:-0}" != "1" ]; then
  exit 0
fi
if [ -e "$out" ]; then
  if [ -n "$(ls -A "$out" 2>/dev/null || true)" ]; then
    echo "devnet-generate: $out is not empty" >&2
    exit 1
  fi
  rmdir "$out"
fi
out_parent=$(dirname "$out")
mkdir -p "$out_parent"
cd "$root"
if [ "$use_container" = "1" ]; then
  rust_image=${ALTO_RUST_IMAGE:-docker.io/library/rust:1-bookworm}
  cargo_home=${ALTO_CARGO_HOME:-"$root/.docker-cache/cargo"}
  mkdir -p "$cargo_home"
  # Drop the host manifest-path prefix and run inside the container at /work
  shift 5
  podman run --rm --userns=keep-id \
    -e CARGO_HOME=/cargo-home \
    -v "$root:/work" \
    -v "$cargo_home:/cargo-home" \
    -v "$out_parent:$out_parent" \
    -w /work \
    "$rust_image" \
    cargo run --locked --manifest-path /work/Cargo.toml "$@"
else
  "$@"
fi
echo "devnet-generate: wrote $out"

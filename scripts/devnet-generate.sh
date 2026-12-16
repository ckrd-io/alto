#!/bin/sh
# Print the devnet generate command. Set ALTO_GENERATE=1 to run it.
# Output must be outside the repo. Never commit the keys.
set -eu
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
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
set -- cargo run --locked --manifest-path "$root/Cargo.toml" --bin deploy --release -- generate \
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
if [ "${1:-}" = "local" ] || [ "${ALTO_GENERATE_MODE:-remote}" = "local" ]; then
  shift
fi
mode=${ALTO_GENERATE_MODE:-remote}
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
if [ -e "$out" ] && [ -n "$(ls -A "$out" 2>/dev/null || true)" ]; then
  echo "devnet-generate: $out is not empty" >&2
  exit 1
fi
mkdir -p "$out"
cd "$root"
"$@"
echo "devnet-generate: wrote $out"

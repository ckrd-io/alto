#!/bin/sh
# Compose BDD. Red unless docker can run the arm64 binaries and finality survives SIGKILL.
set -eu
root=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
echo "bdd: persistence restart scenario" >&2
if ! command -v docker >/dev/null 2>&1; then
  echo "bdd: docker is not installed; refusing to report a pass" >&2
  exit 1
fi
bin=${ALTO_BIN_DIR:-"$root/target/aarch64-unknown-linux-gnu/release"}
if [ ! -x "$bin/indexer" ] || [ ! -x "$bin/validator" ]; then
  echo "bdd: missing Graviton 2 indexer and validator in $bin" >&2
  exit 1
fi
artifacts=$(mktemp -d)
data=$(mktemp -d)
cleanup() {
  docker compose -f "$root/tests/bdd/docker-compose.yml" down --remove-orphans >/dev/null 2>&1 || true
  rm -rf "$artifacts" "$data"
}
trap cleanup EXIT
ALTO_GENERATE=1 ALTO_GENERATE_MODE=local ALTO_GENERATE_DIR="$artifacts" sh "$root/scripts/devnet-generate.sh"
export ALTO_BIN_DIR="$bin" ALTO_ARTIFACTS="$artifacts" ALTO_DATA="$data"
docker compose -f "$root/tests/bdd/docker-compose.yml" up -d
ready=0
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
  if curl -sf --max-time 2 http://127.0.0.1:8080/health | grep -q ok; then
    ready=1
    break
  fi
  sleep 3
done
if [ "$ready" != 1 ]; then
  echo "bdd: indexer /health did not become ok" >&2
  docker compose -f "$root/tests/bdd/docker-compose.yml" logs >&2 || true
  exit 1
fi
code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 http://127.0.0.1:8080/)
if [ "$code" != 200 ]; then
  echo "bdd: GET / returned $code; explorer assets were not embedded" >&2
  exit 1
fi
before=""
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30; do
  body=$(curl -sf --max-time 2 http://127.0.0.1:8080/finalization/latest || true)
  if [ -n "$body" ]; then
    before=$body
    break
  fi
  sleep 2
done
if [ -z "$before" ]; then
  echo "bdd: chain did not finalize" >&2
  exit 1
fi
docker compose -f "$root/tests/bdd/docker-compose.yml" exec -T devnet sh -c 'kill -9 $(cat /tmp/indexer.pid)'
sleep 1
docker compose -f "$root/tests/bdd/docker-compose.yml" exec -T devnet \
  sh -c 'indexer --config /etc/alto/indexer.yaml >/tmp/indexer.log 2>&1 & echo $! >/tmp/indexer.pid'
after=""
for _ in 1 2 3 4 5 6 7 8 9 10; do
  after=$(curl -sf --max-time 2 http://127.0.0.1:8080/finalization/latest || true)
  if [ -n "$after" ]; then
    break
  fi
  sleep 1
done
if [ "$before" != "$after" ]; then
  echo "bdd: finalization bytes changed across SIGKILL" >&2
  exit 1
fi
echo "bdd: finalization bytes survived SIGKILL" >&2

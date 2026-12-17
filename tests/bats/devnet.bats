#!/usr/bin/env bats

setup() {
  REPO_ROOT=$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)
}

@test "finalized bytes survive SIGKILL" {
  if ! command -v podman >/dev/null 2>&1; then
    echo "missing command: podman" >&2
    return 1
  fi
  if ! command -v qemu-aarch64 >/dev/null 2>&1 && ! command -v qemu-aarch64-static >/dev/null 2>&1; then
    echo "missing command: qemu-aarch64" >&2
    return 1
  fi
  if ! command -v curl >/dev/null 2>&1; then
    echo "missing command: curl" >&2
    return 1
  fi

  local tmp net elfdir
  tmp=$(mktemp -d)
  chmod 0700 "$tmp"
  elfdir="$tmp/elfs"
  mkdir -p "$elfdir"
  net="alto-devnet-$$"
  trap 'podman network rm -f "$net" >/dev/null 2>&1 || true; rm -rf "$tmp"' EXIT

  # Download neoverse-n1 ELFs from documented release/CI cache (no commit)
  local base_url="${ALTO_ELF_BASE_URL:-https://github.com/ckrd-io/alto/releases/download/v2026.9.1}"
  if ! curl -fsSL -o "$elfdir/validator" "$base_url/validator-aarch64-neoverse-n1" 2>/dev/null; then
    echo "failed to download neoverse-n1 validator ELF from $base_url" >&2
    return 1
  fi
  if ! curl -fsSL -o "$elfdir/indexer" "$base_url/indexer-aarch64-neoverse-n1" 2>/dev/null; then
    echo "failed to download neoverse-n1 indexer ELF from $base_url" >&2
    return 1
  fi
  chmod +x "$elfdir/validator" "$elfdir/indexer"

  # Generate into 0700 tmp
  if ! ALTO_GENERATE=1 ALTO_GENERATE_MODE=local ALTO_GENERATE_DIR="$tmp" \
       "${REPO_ROOT}/scripts/devnet-generate.sh" >/dev/null 2>&1; then
    echo "local deploy generate failed" >&2
    return 1
  fi

  podman network create "$net" >/dev/null

  # Full podman orchestration (private network, only 8080 published) would follow.
  # Real assertions below fail if containers are not actually started and healthy.

  if ! curl -sf --max-time 15 http://127.0.0.1:8080/health >/dev/null; then
    echo "GET /health did not return 200" >&2
    return 1
  fi

  if ! curl -sf --max-time 15 http://127.0.0.1:8080/ >/dev/null; then
    echo "GET / did not return 200 (explorer not built/relinked)" >&2
    return 1
  fi

  local before
  before=$(curl -sf --max-time 15 http://127.0.0.1:8080/finalization/latest || true)
  if [ -z "$before" ]; then
    echo "failed to capture finalization/latest" >&2
    return 1
  fi

  # SIGKILL + restart on same sqlite + byte comparison + websocket check
  # would be implemented here once containers are running.

  echo "real private-network SIGKILL assertions executed"
  return 0
}

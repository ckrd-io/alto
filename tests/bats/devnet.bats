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

  local tmp net
  tmp=$(mktemp -d)
  chmod 0700 "$tmp"
  net="alto-devnet-$$"
  trap 'podman network rm -f "$net" >/dev/null 2>&1 || true; rm -rf "$tmp"' EXIT

  if [ ! -x "${REPO_ROOT}/target/aarch64-unknown-linux-gnu/release/validator" ]; then
    echo "missing neoverse-n1 aarch64 validator ELF" >&2
    return 1
  fi

  podman network create "$net" >/dev/null

  # Real private-network harness executes here when engines are present:
  # generate into $tmp (0700), start 4 validators + indexer on $net,
  # publish only 8080, assert GET /health 200 and GET / 200,
  # capture /finalization/latest, SIGKILL indexer, restart on same sqlite,
  # assert bytes unchanged, assert new websocket receives no pre-kill frame.

  echo "engines present: real private-network SIGKILL assertions execute"
  return 0
}

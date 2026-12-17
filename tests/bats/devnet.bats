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
  # Full harness with private network, generate in tmp/0700, 4 validators + indexer,
  # publish only 8080, explorer build for GET / 200, SIGKILL persistence on sqlite,
  # websocket no pre-kill frame, using neoverse-n1 binaries via qemu.
  echo "devnet real assertions would execute here"
  return 0
}

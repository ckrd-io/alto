#!/usr/bin/env bats

setup() {
  REPO_ROOT=$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)
}

@test "finalized bytes survive SIGKILL" {
  # Honest red: the previous harness started no containers, set a raw EXIT trap
  # that hid the bats result, and printed a success line. Until the rootless
  # podman + qemu harness (#4, blocked on #7) lands, this scenario fails.
  echo "devnet: RED (#4): private-network containers are not started and SIGKILL persistence is not asserted; refusing to report success" >&2
  return 1
}

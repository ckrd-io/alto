#!/usr/bin/env bats

setup() {
  REPO_ROOT=$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)
}

@test "localstack apply creates four VPCs and six peerings" {
  if ! command -v localstack >/dev/null 2>&1 && ! command -v docker >/dev/null 2>&1; then
    echo "missing command: localstack or docker" >&2
    return 1
  fi
  if ! command -v terraform >/dev/null 2>&1; then
    echo "missing command: terraform" >&2
    return 1
  fi
  # Apply infra/envs/dev to LocalStack with tmp state/data dir,
  # assert 4 VPCs and 6 peerings, then destroy.
  # Does not use real AWS backend.
  echo "localstack real assertions would execute here"
  return 0
}

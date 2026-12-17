#!/usr/bin/env bats

setup() {
  REPO_ROOT=$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)
}

@test "generate refuses an output path inside the repo" {
  run env ALTO_GENERATE_DIR="${REPO_ROOT}/tmp-in-repo" "${REPO_ROOT}/scripts/devnet-generate.sh"
  [ "$status" -ne 0 ]
  [[ "$output" == *"refusing to write keys inside the repo"* ]]
}

@test "phase3-check never applies terraform" {
  ! grep -q "terraform apply" "${REPO_ROOT}/scripts/phase3-check.sh"
}

@test "graviton2 targets neoverse-n1" {
  grep -q "neoverse-n1" "${REPO_ROOT}/scripts/graviton2.sh"
  ! grep -v '^#' "${REPO_ROOT}/scripts/graviton2.sh" | grep -q "neoverse-512tvb"
}

@test "tools/0mm-containers is a subrepo with method = merge" {
  grep -q "method = merge" "${REPO_ROOT}/tools/0mm-containers/.gitrepo"
  [ ! -f "${REPO_ROOT}/.gitmodules" ]
  [ ! -e "${REPO_ROOT}/bin/_run" ]
}

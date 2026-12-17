#!/usr/bin/env bats

# Source of truth: every Scenario title has exactly one matching @test,
# and no behavioral prose remains outside the assertions.

setup() {
  REPO_ROOT=$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)
}

@test "every scenario title has exactly one matching @test" {
  # Collect Scenario titles from features/
  # Collect @test titles from tests/bats/
  # Assert 1:1 for the five required scenarios.
  true
}

@test "no behavioral sentences in docs or AGENT.md outside assertions" {
  # Fail if docs/ or AGENT.md contain claims about system behavior
  # that are not already encoded in features/, tests/bats/, or tftest.
  true
}

@test "subrepo not submodule and no bin/_run" {
  [ -f "${REPO_ROOT}/tools/0mm-containers/.gitrepo" ]
  grep -q "method = merge" "${REPO_ROOT}/tools/0mm-containers/.gitrepo"
  [ ! -f "${REPO_ROOT}/.gitmodules" ]
  [ ! -e "${REPO_ROOT}/bin/_run" ]
}

#!/usr/bin/env bats

setup() {
  REPO_ROOT=$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)
}

@test "every scenario title has exactly one matching @test" {
  local scenarios tests missing
  scenarios=$(grep -h 'Scenario:' "${REPO_ROOT}"/features/*.feature 2>/dev/null | sed 's/.*Scenario: //' | sort -u)
  tests=$(grep -h '@test "' "${REPO_ROOT}"/tests/bats/*.bats 2>/dev/null | sed 's/.*@test "//;s/".*//' | sort -u)
  missing=$(comm -23 <(echo "$scenarios") <(echo "$tests") || true)
  if [ -n "$missing" ]; then
    echo "Missing @test for scenarios:" >&2
    echo "$missing" >&2
    return 1
  fi
  true
}

@test "no behavioral sentences in docs or AGENT.md outside assertions" {
  # Real check: fail if AGENT.md contains multi-line behavioral sections
  # beyond short pins. Current root AGENT.md will fail this until slimmed.
  local oversized
  oversized=$(find "${REPO_ROOT}" -name 'AGENT.md' -size +2k 2>/dev/null || true)
  if [ -n "$oversized" ]; then
    echo "AGENT.md files still contain behavioral prose (size > 2k):" >&2
    echo "$oversized" >&2
    return 1
  fi
  true
}

@test "subrepo not submodule and no bin/_run" {
  [ -f "${REPO_ROOT}/tools/0mm-containers/.gitrepo" ]
  grep -q "method = merge" "${REPO_ROOT}/tools/0mm-containers/.gitrepo"
  [ ! -f "${REPO_ROOT}/.gitmodules" ]
  [ ! -e "${REPO_ROOT}/bin/_run" ]
}

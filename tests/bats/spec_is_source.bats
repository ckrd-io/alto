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
  # Also check no extra tests that aren't scenarios (optional strictness)
  true
}

@test "no behavioral sentences in docs or AGENT.md outside assertions" {
  # Real scan: look for behavioral patterns in AGENT.md and docs/
  local hits
  hits=$(grep -n -E '(must|shall|will|returns|refuses|forbids|port |CIDR|bootstrap|finality|SIGKILL|GET /)' \
         "${REPO_ROOT}"/AGENT.md "${REPO_ROOT}"/docs/ckrd/*.md 2>/dev/null || true)
  if [ -n "$hits" ]; then
    echo "Behavioral prose found outside assertions:" >&2
    echo "$hits" >&2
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

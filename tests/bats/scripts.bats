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

@test "generate refuses in-repo path" {
  run env ALTO_GENERATE_DIR="${REPO_ROOT}/tmp-in-repo" "${REPO_ROOT}/scripts/devnet-generate.sh"
  [ "$status" -ne 0 ]
  [[ "$output" == *"refusing to write keys inside the repo"* ]]
  [ ! -e "${REPO_ROOT}/tmp-in-repo" ]
}

@test "local generate uses start-port 3000" {
  out=$(mktemp -d)
  run env ALTO_GENERATE_MODE=local ALTO_GENERATE_DIR="$out/gen" "${REPO_ROOT}/scripts/devnet-generate.sh"
  rm -rf "$out"
  [ "$status" -eq 0 ]
  [[ "$output" == *" local "* ]]
  [[ "$output" == *"--start-port 3000"* ]]
  run env ALTO_GENERATE_DIR="$(mktemp -d)/gen" "${REPO_ROOT}/scripts/devnet-generate.sh"
  [ "$status" -eq 0 ]
  [[ "$output" != *"--start-port 3000"* ]]
}

@test "SQLite uses WAL and stores encoded bodies" {
  store="${REPO_ROOT}/indexer/src/store.rs"
  grep -q 'pragma_update(None, "journal_mode", "WAL")' "$store"
  grep -q 'pragma_update(None, "synchronous", "FULL")' "$store"
  for table in seeds notarizations finalizations blocks; do
    awk -v t="CREATE TABLE IF NOT EXISTS ${table} (" 'index($0, t) {inside=1} inside {print} inside && /^\);/ {exit}' "$store" \
      | grep -Eq '^[[:space:]]*body[[:space:]]+BLOB NOT NULL'
  done
}

@test "fast suite runs spec_is_source and pre-commit runs the fast suite" {
  grep -q 'tests/bats/spec_is_source.bats' "${REPO_ROOT}/scripts/test-fast.sh"
  grep -q 'scripts/test-fast.sh' "${REPO_ROOT}/githooks/pre-commit"
}

@test "phase3-check runs the fast suite and no deleted gates" {
  grep -q 'scripts/test-fast.sh' "${REPO_ROOT}/scripts/phase3-check.sh"
  ! grep -q 'tests/bdd/run.sh' "${REPO_ROOT}/scripts/phase3-check.sh"
  ! grep -q 'tests/terraform/localstack.sh' "${REPO_ROOT}/scripts/phase3-check.sh"
}

@test "fast suite falls back to tofu and restores the lock files" {
  # Text contract only: running test-fast.sh from inside scripts.bats would recurse.
  fast="${REPO_ROOT}/scripts/test-fast.sh"
  grep -q 'command -v tofu' "$fast"
  grep -q 'lock_backup' "$fast"
  grep -q 'cp "$lock_backup" "$lock"' "$fast"
}

@test "devnet.bats reports its result under bats" {
  # #12 replaced the honest-red placeholder with the real devnet harness, so the
  # fast gate no longer expects red. Run only the cheap named engine check so the
  # fast suite never starts containers, and assert bats prints the result line.
  run bats --filter 'devnet harness fails named when podman is absent' "${REPO_ROOT}/tests/bats/devnet.bats"
  echo "$output"
  [ "$status" -eq 0 ]
  [[ "$output" == *"ok 1 devnet harness fails named when podman is absent"* ]]
  [[ "$output" != *"Executed 0 instead of expected"* ]]
  [[ "$output" != *"real private-network SIGKILL assertions executed"* ]]
  grep -q '@test "finalized bytes survive SIGKILL"' "${REPO_ROOT}/tests/bats/devnet.bats"
}

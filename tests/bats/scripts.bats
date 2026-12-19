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

teardown() {
  if [ -n "${REPO_ROOT:-}" ]; then
    rm -rf "${REPO_ROOT}/tmp-ssm-seed"
  fi
}

@test "packer ami_regions covers all four US regions" {
  hcl="${REPO_ROOT}/packer/alto.pkr.hcl"
  regions=$(awk '
    /ami_regions[[:space:]]*=/ {capture=1}
    capture {print}
    capture && /\]/ {exit}
  ' "$hcl")
  [ -n "$regions" ]
  for region in us-east-1 us-east-2 us-west-1 us-west-2; do
    [[ "$regions" == *"\"${region}\""* ]]
  done
}

@test "ssm-seed refuses a seed directory inside the repo" {
  stub=$(mktemp -d)
  cat > "${stub}/aws" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$AWS_STUB_LOG"
exit 0
EOF
  chmod +x "${stub}/aws"
  log=$(mktemp)
  in_repo="${REPO_ROOT}/tmp-ssm-seed"
  rm -rf "$in_repo"
  mkdir -p "$in_repo"
  printf '%s\n' 'secret-in-repo' > "${in_repo}/hosts.yaml"

  run env PATH="${stub}:${PATH}" AWS_STUB_LOG="$log" "${REPO_ROOT}/scripts/ssm-seed.sh" "$in_repo"
  [ "$status" -ne 0 ]
  [[ "$output" == *"refusing to read seed files inside the repo"* ]]
  [[ "$output" != *"secret-in-repo"* ]]
  [ -f "${in_repo}/hosts.yaml" ]
  [ ! -s "$log" ]

  : > "$log"
  run env PATH="${stub}:${PATH}" AWS_STUB_LOG="$log" "${REPO_ROOT}/scripts/ssm-seed.sh" "$REPO_ROOT"
  [ "$status" -ne 0 ]
  [[ "$output" == *"refusing to read seed files inside the repo"* ]]
  [ ! -s "$log" ]

  ln -s "$REPO_ROOT" "${BATS_TEST_TMPDIR}/repo-link"
  : > "$log"
  run env PATH="${stub}:${PATH}" AWS_STUB_LOG="$log" "${REPO_ROOT}/scripts/ssm-seed.sh" --dry-run "${BATS_TEST_TMPDIR}/repo-link"
  [ "$status" -ne 0 ]
  [[ "$output" == *"refusing to read seed files inside the repo"* ]]
  [ ! -s "$log" ]

  mkdir -p "${BATS_TEST_TMPDIR}/linked"
  ln -s "${in_repo}/hosts.yaml" "${BATS_TEST_TMPDIR}/linked/hosts.yaml"
  : > "$log"
  run env PATH="${stub}:${PATH}" AWS_STUB_LOG="$log" "${REPO_ROOT}/scripts/ssm-seed.sh" "${BATS_TEST_TMPDIR}/linked"
  [ "$status" -ne 0 ]
  [[ "$output" == *"refusing to read seed files inside the repo"* ]]
  [[ "$output" != *"secret-in-repo"* ]]
  [ ! -s "$log" ]

  rm -rf "$stub" "$log"
}

@test "ssm-seed dry-run lists parameter names and not values" {
  outside="${BATS_TEST_TMPDIR}/seed"
  mkdir -p "${outside}/validators/us-east-1" "${outside}/indexer" "${outside}/monitoring"
  printf '%s\n' 'SEEDVALUE-validator' > "${outside}/validators/us-east-1/config.yaml"
  printf '%s\n' 'SEEDVALUE-indexer' > "${outside}/indexer/config.yaml"
  printf '%s\n' 'SEEDVALUE-monitoring' > "${outside}/monitoring/config.yaml"
  printf '%s\n' 'SEEDVALUE-hosts' > "${outside}/hosts.yaml"
  stub=$(mktemp -d)
  cat > "${stub}/aws" <<'EOF'
#!/bin/sh
echo "aws must not run during dry-run" >&2
exit 99
EOF
  chmod +x "${stub}/aws"
  run env PATH="${stub}:${PATH}" "${REPO_ROOT}/scripts/ssm-seed.sh" --dry-run "$outside"
  rm -rf "$stub"
  [ "$status" -eq 0 ]
  [[ "$output" == *"/alto/dev/validators/us-east-1/config.yaml"* ]]
  [[ "$output" == *"/alto/dev/indexer/config.yaml"* ]]
  [[ "$output" == *"/alto/dev/monitoring/config.yaml"* ]]
  [[ "$output" == *"/alto/dev/hosts.yaml"* ]]
  [[ "$output" != *"SEEDVALUE-"* ]]

  # A directory whose path has the repo root as a string prefix must still be accepted.
  base="${BATS_TEST_TMPDIR}/prefix"
  mkdir -p "${base}/repo/scripts" "${base}/repo-outside"
  cp "${REPO_ROOT}/scripts/ssm-seed.sh" "${base}/repo/scripts/ssm-seed.sh"
  chmod +x "${base}/repo/scripts/ssm-seed.sh"
  printf '%s\n' 'SEEDVALUE-prefix' > "${base}/repo-outside/hosts.yaml"
  run "${base}/repo/scripts/ssm-seed.sh" --dry-run "${base}/repo-outside"
  [ "$status" -eq 0 ]
  [[ "$output" == *"/alto/dev/hosts.yaml"* ]]
  [[ "$output" != *"SEEDVALUE-prefix"* ]]
}

@test "ssm-seed put-parameter reads the file and does not print the value" {
  outside="${BATS_TEST_TMPDIR}/seed"
  mkdir -p "${outside}/indexer"
  printf '%s' 'SEEDVALUE-indexer-argv' > "${outside}/indexer/config.yaml"
  printf '%s\n' 'SEEDVALUE-hosts-argv' > "${outside}/hosts.yaml"
  stub=$(mktemp -d)
  log=$(mktemp)
  cat > "${stub}/aws" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$AWS_STUB_LOG"
exit 0
EOF
  chmod +x "${stub}/aws"
  run env PATH="${stub}:${PATH}" AWS_STUB_LOG="$log" "${REPO_ROOT}/scripts/ssm-seed.sh" "$outside"
  [ "$status" -eq 0 ]
  [[ "$output" != *"SEEDVALUE-"* ]]
  grep -q -- '--overwrite' "$log"
  grep -q -- '--value file://' "$log"
  grep -q -- '/alto/dev/indexer/config.yaml' "$log"
  grep -q -- '/alto/dev/hosts.yaml' "$log"
  grep -q -- '--type SecureString' "$log"
  grep -q -- '--type String' "$log"
  ! grep -q -- 'SEEDVALUE-' "$log"
  rm -rf "$stub" "$log"
}

@test "phase4-check is executable and does not apply or build" {
  script="${REPO_ROOT}/scripts/phase4-check.sh"
  [ -f "$script" ]
  [ -x "$script" ]
  grep -q 'scripts/test-fast.sh' "$script"
  grep -q 'packer validate' "$script"
  grep -q 'indexer_binary=/dev/null' "$script"
  grep -q 'validator_binary=/dev/null' "$script"
  grep -q 'fmt -check' "$script"
  grep -q 'infra/bootstrap' "$script"
  grep -q 'infra/envs/dev' "$script"
  ! grep -q 'apply' "$script"
  ! grep -q 'packer build' "$script"
  # A prior tofu init leaves registry.opentofu.org packages while the lock
  # file names registry.terraform.io. The checker must drop those directories
  # before the nested fast suite and restore the lock around its own init.
  awk '
    /^cleanup$/ { if (!seen_fast) clean_before = 1 }
    /scripts\/test-fast\.sh/ { seen_fast = 1 }
    END { exit (clean_before && seen_fast) ? 0 : 1 }
  ' "$script"
  grep -q 'lock_backup' "$script"
  grep -q 'cp "$lock_backup" "$lock"' "$script"
  grep -q 'init -backend=false -input=false' "$script"
  # set -e does not fire inside a subshell on the left of ||, so each check
  # must exit on its own status or a failed fmt still reports success.
  grep -q 'fmt -check || exit' "$script"
  grep -q 'init -backend=false -input=false || exit' "$script"
  grep -q 'validate || exit' "$script"
}

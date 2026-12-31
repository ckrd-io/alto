#!/bin/sh
# Fast suite: script contracts + spec-is-source + terraform/tofu test.
# Does not run devnet or localstack.
set -eu
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
BTSTRP_ROOT=$(mktemp -d)
export BTSTRP_ROOT
trap 'rm -rf "$BTSTRP_ROOT"' EXIT
# bats from install-dev-tools in tmp BTSTRP_ROOT
if [ -x "${root}/tools/0mm-containers/bin/install-dev-tools" ]; then
  "${root}/tools/0mm-containers/bin/install-dev-tools" || true
fi
bats_bin="${BTSTRP_ROOT}/cache/bats-core/bin/bats"
if [ ! -x "$bats_bin" ]; then
  echo "missing bats from install-dev-tools" >&2
  exit 1
fi
"$bats_bin" "${root}/tests/bats/scripts.bats" "${root}/tests/bats/spec_is_source.bats" "${root}/tests/bats/phase4_docs.bats"
"${root}/scripts/repo-standard.sh"

# Prefer terraform; fall back to tofu where terraform is not installed.
if command -v terraform >/dev/null 2>&1; then
  tf=terraform
elif command -v tofu >/dev/null 2>&1; then
  tf=tofu
else
  echo "missing command: terraform or tofu" >&2
  exit 1
fi

# tofu init rewrites registry.terraform.io sources in .terraform.lock.hcl to
# registry.opentofu.org, so back the lock file up and restore it afterwards.
run_tf_test() {
  dir="$1"
  lock="${dir}/.terraform.lock.hcl"
  lock_backup=""
  rc=0
  if [ "$tf" = tofu ] && [ -f "$lock" ]; then
    lock_backup=$(mktemp)
    cp "$lock" "$lock_backup"
  fi
  (
    cd "$dir"
    "$tf" init -backend=false -input=false
    "$tf" test
  ) || rc=$?
  if [ -n "$lock_backup" ]; then
    cp "$lock_backup" "$lock"
    rm -f "$lock_backup"
  fi
  return "$rc"
}

run_tf_test "${root}/infra/bootstrap"
run_tf_test "${root}/infra/envs/dev"

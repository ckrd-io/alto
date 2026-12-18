#!/bin/sh
# Offline Phase 4 checks: fast suite, packer validate, fmt -check, and validate.
# Does not build an AMI and does not change remote infrastructure.
set -eu
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)

lock_backup=""
lock=""

restore_lock() {
  if [ -n "$lock_backup" ] && [ -f "$lock_backup" ]; then
    cp "$lock_backup" "$lock"
    rm -f "$lock_backup"
    lock_backup=""
  fi
}

cleanup() {
  restore_lock
  rm -rf "${root}/infra/bootstrap/.terraform" "${root}/infra/envs/dev/.terraform"
}
trap cleanup EXIT INT TERM

# Drop provider directories left by an earlier OpenTofu init. That init stores
# packages under registry.opentofu.org and the fast suite then puts the lock
# file back on registry.terraform.io, so a second init cannot see a package.
cleanup

sh "${root}/scripts/test-fast.sh"

if ! command -v packer >/dev/null 2>&1; then
  echo "phase4-check: missing command: packer" >&2
  exit 1
fi
(cd "${root}/packer" && packer validate -var indexer_binary=/dev/null -var validator_binary=/dev/null alto.pkr.hcl)

if command -v terraform >/dev/null 2>&1; then
  tf=terraform
elif command -v tofu >/dev/null 2>&1; then
  tf=tofu
else
  echo "phase4-check: missing command: tofu or terraform" >&2
  exit 1
fi

fmt_validate() {
  dir=$1
  lock="${dir}/.terraform.lock.hcl"
  # The fast suite leaves a provider cache that does not match the restored lock.
  rm -rf "${dir}/.terraform"
  lock_backup=""
  if [ "$tf" = tofu ] && [ -f "$lock" ]; then
    lock_backup=$(mktemp)
    cp "$lock" "$lock_backup"
  fi
  rc=0
  # This subshell is on the left of ||, which disables set -e for the whole
  # subshell. Each command exits with its own status so a failed check stops.
  (
    cd "$dir" || exit 1
    "$tf" fmt -check || exit $?
    "$tf" init -backend=false -input=false || exit $?
    "$tf" validate || exit $?
  ) || rc=$?
  restore_lock
  rm -rf "${dir}/.terraform"
  return "$rc"
}

fmt_validate "${root}/infra/bootstrap"
fmt_validate "${root}/infra/envs/dev"

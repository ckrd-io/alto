#!/bin/sh
# Offline Phase 4 checks: fast suite, packer validate, fmt -check, and validate.
# Does not build an AMI and does not change remote infrastructure.
set -eu
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)

cleanup() {
  rm -rf "${root}/infra/bootstrap/.terraform" "${root}/infra/envs/dev/.terraform"
}
trap cleanup EXIT INT TERM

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
  (
    cd "$dir"
    "$tf" fmt -check
    "$tf" validate
  )
}

fmt_validate "${root}/infra/bootstrap"
fmt_validate "${root}/infra/envs/dev"

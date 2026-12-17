#!/bin/sh
# Fast suite: script contracts + terraform test. Does not run devnet or localstack.
set -eu
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
BTSTRP_ROOT=$(mktemp -d)
export BTSTRP_ROOT
# bats from install-dev-tools in tmp BTSTRP_ROOT
if [ -x "${root}/tools/0mm-containers/bin/install-dev-tools" ]; then
  "${root}/tools/0mm-containers/bin/install-dev-tools" || true
fi
bats_bin="${BTSTRP_ROOT}/cache/bats-core/bin/bats"
if [ ! -x "$bats_bin" ]; then
  echo "missing bats from install-dev-tools" >&2
  exit 1
fi
"$bats_bin" "${root}/tests/bats/scripts.bats"
(
  cd "${root}/infra/bootstrap"
  terraform init -backend=false -input=false
  terraform test
)
(
  cd "${root}/infra/envs/dev"
  terraform init -backend=false -input=false
  terraform test
)

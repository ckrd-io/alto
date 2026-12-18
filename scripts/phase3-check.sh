#!/bin/sh
# Proves the Phase 3 plans through the fast suite plus a packer syntax check.
# Does not apply to AWS. Devnet (#4) and LocalStack (#5) are separate bats gates.
set -eu
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
sh "${root}/scripts/test-fast.sh"
if ! command -v packer >/dev/null 2>&1; then
  echo "phase3-check: missing command: packer" >&2
  exit 1
fi
(cd "$root/packer" && packer validate -syntax-only alto.pkr.hcl)

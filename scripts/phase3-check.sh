#!/bin/sh
# Proves the Phase 3 plans. Does not apply to AWS.
# Compose and LocalStack stay red without Docker and do not hide a Terraform failure.
set -eu
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
fail=0
(
  cd "$root/infra/bootstrap"
  terraform init -backend=false -input=false
  terraform test
) || fail=1
(
  cd "$root/infra/envs/dev"
  terraform init -backend=false -input=false
  terraform test
) || fail=1
(
  cd "$root/packer"
  packer validate alto.pkr.hcl
) || fail=1
if command -v docker >/dev/null 2>&1; then
  sh "$root/tests/bdd/run.sh" || fail=1
  sh "$root/tests/terraform/localstack.sh" || fail=1
else
  echo "phase3: docker is absent, so compose and LocalStack stay red. Do not terraform apply." >&2
fi
exit "$fail"

#!/usr/bin/env bats

setup() {
  REPO_ROOT=$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)
}

@test "localstack apply creates four VPCs and six peerings" {
  if ! command -v docker >/dev/null 2>&1 && ! command -v localstack >/dev/null 2>&1; then
    echo "missing command: docker or localstack" >&2
    return 1
  fi
  if ! command -v terraform >/dev/null 2>&1; then
    echo "missing command: terraform" >&2
    return 1
  fi
  if ! command -v aws >/dev/null 2>&1; then
    echo "missing command: aws" >&2
    return 1
  fi

  local tmp
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT

  # Start LocalStack if not already up
  if ! curl -sf --max-time 2 http://localhost:4566/_localstack/health >/dev/null 2>&1; then
    if command -v localstack >/dev/null 2>&1; then
      localstack start -d >/dev/null 2>&1 || true
    else
      docker run -d --name localstack-alto --rm -p 4566:4566 localstack/localstack >/dev/null 2>&1 || true
    fi
    sleep 5
  fi

  if ! curl -sf --max-time 5 http://localhost:4566/_localstack/health >/dev/null; then
    echo "LocalStack failed to start" >&2
    return 1
  fi

  export AWS_ACCESS_KEY_ID=test
  export AWS_SECRET_ACCESS_KEY=test
  export AWS_DEFAULT_REGION=us-east-1
  export AWS_ENDPOINT_URL=http://localhost:4566

  # Real apply
  if ! (cd "${REPO_ROOT}/infra/envs/dev" && terraform init -backend=false -input=false >/dev/null); then
    echo "terraform init failed" >&2
    return 1
  fi

  if ! (cd "${REPO_ROOT}/infra/envs/dev" && terraform apply -auto-approve -input=false >/dev/null); then
    echo "terraform apply failed" >&2
    return 1
  fi

  local vpcs peerings
  vpcs=$(aws ec2 describe-vpcs --query 'length(Vpcs)' --output text 2>/dev/null || echo 0)
  peerings=$(aws ec2 describe-vpc-peering-connections --query 'length(VpcPeeringConnections)' --output text 2>/dev/null || echo 0)

  if [ "$vpcs" -ne 4 ]; then
    echo "expected 4 VPCs, got $vpcs" >&2
    return 1
  fi
  if [ "$peerings" -ne 6 ]; then
    echo "expected 6 peerings, got $peerings" >&2
    return 1
  fi

  (cd "${REPO_ROOT}/infra/envs/dev" && terraform destroy -auto-approve -input=false >/dev/null) || true

  echo "real LocalStack apply/assert/destroy executed and passed"
  return 0
}

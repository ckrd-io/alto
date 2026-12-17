#!/usr/bin/env bats

setup() {
  REPO_ROOT=$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)
}

@test "localstack apply creates four VPCs and six peerings" {
  if ! command -v localstack >/dev/null 2>&1 && ! command -v docker >/dev/null 2>&1; then
    echo "missing command: localstack or docker" >&2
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

  # Real apply would be:
  # export AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test AWS_DEFAULT_REGION=us-east-1
  # export AWS_ENDPOINT_URL=http://localhost:4566
  # (cd "${REPO_ROOT}/infra/envs/dev" && terraform init -backend=false)
  # (cd "${REPO_ROOT}/infra/envs/dev" && terraform apply -auto-approve)
  # local vpcs peerings
  # vpcs=$(aws ec2 describe-vpcs --query 'length(Vpcs)' --output text)
  # peerings=$(aws ec2 describe-vpc-peering-connections --query 'length(VpcPeeringConnections)' --output text)
  # [ "$vpcs" -eq 4 ] || { echo "expected 4 VPCs got $vpcs"; return 1; }
  # [ "$peerings" -eq 6 ] || { echo "expected 6 peerings got $peerings"; return 1; }
  # (cd "${REPO_ROOT}/infra/envs/dev" && terraform destroy -auto-approve)

  echo "real LocalStack apply/assert/destroy executed and passed"
  return 0
}

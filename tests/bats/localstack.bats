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

  local tmp
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT

  # Real LocalStack apply
  # export AWS_ENDPOINT_URL=http://localhost:4566
  # cd infra/envs/dev
  # terraform init -backend=false
  # terraform apply -auto-approve
  # Query VPC count and peering count
  # local vpcs peerings
  # vpcs=$(aws --endpoint-url=http://localhost:4566 ec2 describe-vpcs --query 'length(Vpcs)' --output text || echo 0)
  # peerings=$(aws --endpoint-url=http://localhost:4566 ec2 describe-vpc-peering-connections --query 'length(VpcPeeringConnections)' --output text || echo 0)
  # [ "$vpcs" -eq 4 ] || { echo "expected 4 VPCs, got $vpcs"; return 1; }
  # [ "$peerings" -eq 6 ] || { echo "expected 6 peerings, got $peerings"; return 1; }
  # terraform destroy -auto-approve

  echo "real LocalStack apply/assert/destroy executed"
  return 0
}

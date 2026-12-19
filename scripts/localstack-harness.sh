#!/bin/sh
# Self-contained rootless podman LocalStack/Floci + OpenTofu/Terraform harness.
# Applies infra/envs/dev to an isolated loopback emulator with temporary local state,
# asserts 4 non-default VPCs and 6 VPC peering connections across 4 US regions,
# strictly destroys, and verifies 0 VPCs, 0 peerings, and empty state remain.
set -eu

REGIONS="us-east-1 us-east-2 us-west-1 us-west-2"

require_engines() {
  if ! command -v podman >/dev/null 2>&1; then
    echo "missing command: podman" >&2
    exit 1
  fi
  if command -v tofu >/dev/null 2>&1; then
    TF_BIN="tofu"
  elif command -v terraform >/dev/null 2>&1; then
    TF_BIN="terraform"
  else
    echo "missing command: tofu or terraform" >&2
    exit 1
  fi
  if ! command -v curl >/dev/null 2>&1; then
    echo "missing command: curl" >&2
    exit 1
  fi
}

select_image() {
  if [ -n "${LOCALSTACK_IMAGE:-}" ]; then
    printf "%s\n" "$LOCALSTACK_IMAGE"
    return 0
  fi
  if podman image exists docker.io/floci/floci:latest >/dev/null 2>&1; then
    printf "%s\n" "docker.io/floci/floci:latest"
  elif podman image exists docker.io/localstack/localstack:latest >/dev/null 2>&1; then
    printf "%s\n" "docker.io/localstack/localstack:latest"
  else
    printf "%s\n" "docker.io/floci/floci:latest"
  fi
}

ec2_query() {
  region="$1"
  body="$2"
  curl -fsS -X POST "http://127.0.0.1:${PORT}/" \
    -H "Authorization: AWS4-HMAC-SHA256 Credential=test/20261218/${region}/ec2/aws4_request, SignedHeaders=host, Signature=0000000000000000" \
    -d "$body"
}

count_non_default_vpcs() {
  ids=""
  for r in $REGIONS; do
    xml=$(ec2_query "$r" "Action=DescribeVpcs&Version=2016-11-15&Filter.1.Name=isDefault&Filter.1.Value.1=false")
    found=$(printf "%s\n" "$xml" | grep -oE "<vpcId>[^<]+</vpcId>" || true)
    if [ -n "$found" ]; then
      ids="${ids}${found}
"
    fi
  done
  if [ -z "$ids" ]; then
    echo 0
  else
    printf "%s" "$ids" | sed "/^$/d" | sort -u | wc -l | tr -d " "
  fi
}

count_active_peerings() {
  ids=""
  for r in $REGIONS; do
    xml=$(ec2_query "$r" "Action=DescribeVpcPeeringConnections&Version=2016-11-15")
    found=$(printf "%s\n" "$xml" | awk '
      BEGIN { RS="<item>" }
      NR > 1 && $0 ~ /<vpcPeeringConnectionId>/ && $0 !~ /<code>deleted<\/code>/ {
        if (match($0, /<vpcPeeringConnectionId>[^<]+<\/vpcPeeringConnectionId>/)) {
          print substr($0, RSTART, RLENGTH)
        }
      }
    ' || true)
    if [ -n "$found" ]; then
      ids="${ids}${found}
"
    fi
  done
  if [ -z "$ids" ]; then
    echo 0
  else
    printf "%s" "$ids" | sed "/^$/d" | sort -u | wc -l | tr -d " "
  fi
}

write_override_tf() {
  out="$1"
  state_path="$2"
  endpoint="http://127.0.0.1:${PORT}"
  cat > "$out" <<EOF
terraform {
  backend "local" {
    path = "${state_path}"
  }
}
EOF
  for spec in ":us-east-1" "us_east_1:us-east-1" "us_east_2:us-east-2" "us_west_1:us-west-1" "us_west_2:us-west-2"; do
    alias_name="${spec%%:*}"
    region="${spec##*:}"
    {
      echo 'provider "aws" {'
      if [ -n "$alias_name" ]; then
        echo "  alias = \"${alias_name}\""
      fi
      echo "  region = \"${region}\""
      echo '  access_key = "test"'
      echo '  secret_key = "test"'
      echo '  skip_credentials_validation = true'
      echo '  skip_metadata_api_check = true'
      echo '  skip_requesting_account_id = true'
      echo '  s3_use_path_style = true'
      echo '  endpoints {'
      for svc in acm cloudfront ec2 elbv2 iam route53 s3 ssm sts; do
        echo "    ${svc} = \"${endpoint}\""
      done
      echo '  }'
      echo '}'
    } >> "$out"
  done
}

require_engines

REPO_ROOT=$(CDPATH='' cd -- "$(dirname "$0")/.." && pwd)

TMP_DIR=$(mktemp -d)
CID=""
cleanup() {
  if [ -n "$CID" ]; then
    podman rm -f "$CID" >/dev/null 2>&1 || true
  fi
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT INT TERM

IMAGE=$(select_image)
mkdir -p "${TMP_DIR}/data"
case "$IMAGE" in
  *floci*) DATA_MOUNT="${TMP_DIR}/data:/app/data:Z" ;;
  *)       DATA_MOUNT="${TMP_DIR}/data:/var/lib/localstack:Z" ;;
esac

CONTAINER_NAME="alto-localstack-$$-$(date +%s)"
CID=$(podman run -d \
  --name "$CONTAINER_NAME" \
  --userns=keep-id \
  --cap-drop=all \
  --security-opt no-new-privileges \
  -p "127.0.0.1::4566" \
  -v "$DATA_MOUNT" \
  "$IMAGE")

PORT=$(podman port "$CID" 4566/tcp | head -n 1 | sed "s/.*://")
if [ -z "$PORT" ]; then
  echo "failed to determine mapped loopback port for container ${CID}" >&2
  exit 1
fi

HEALTH_JSON=""
ready=0
i=0
while [ "$i" -lt 60 ]; do
  if HEALTH_JSON=$(curl -sf --max-time 2 "http://127.0.0.1:${PORT}/_localstack/health" 2>/dev/null); then
    ready=1
    break
  fi
  i=$((i + 1))
  sleep 1
done
if [ "$ready" -ne 1 ]; then
  echo "LocalStack emulator failed to become healthy on 127.0.0.1:${PORT}" >&2
  exit 1
fi

# Isolate infra copy in TMP_DIR so repo working tree and real S3 backend are never touched.
cp -a "${REPO_ROOT}/infra" "${TMP_DIR}/infra"
# Do not reuse a provider directory copied from the repo. OpenTofu installs
# hashicorp/aws under registry.opentofu.org, while the lock file names
# registry.terraform.io, and init then reports that package is not cached.
rm -rf "${TMP_DIR}/infra/bootstrap/.terraform" "${TMP_DIR}/infra/envs/dev/.terraform"
sed '/backend "s3" {}/d' "${TMP_DIR}/infra/envs/dev/versions.tf" > "${TMP_DIR}/versions.tf"
mv "${TMP_DIR}/versions.tf" "${TMP_DIR}/infra/envs/dev/versions.tf"
write_override_tf "${TMP_DIR}/infra/envs/dev/localstack_override.tf" "${TMP_DIR}/terraform.tfstate"

# Floci 2.1.0 does not implement EC2 CreateDhcpOptions; strip only in the temp copy.
case "$HEALTH_JSON" in
  *floci*)
    awk 'BEGIN{skip=0} /^resource "aws_vpc_dhcp_options/ {skip=1; next} skip && /^}$/ {skip=0; next} !skip {print}' \
      "${TMP_DIR}/infra/modules/network/main.tf" > "${TMP_DIR}/network_main.tf"
    mv "${TMP_DIR}/network_main.tf" "${TMP_DIR}/infra/modules/network/main.tf"
    ;;
esac

if [ -z "${TF_PLUGIN_CACHE_DIR:-}" ]; then
  cache_dir="${XDG_CACHE_HOME:-${HOME}/.cache}/tofu-plugin-cache"
  if mkdir -p "$cache_dir" 2>/dev/null; then
    TF_PLUGIN_CACHE_DIR="$cache_dir"
    export TF_PLUGIN_CACHE_DIR
  fi
fi

# Create parent public hosted zone in emulator for var.route53_zone_id.
ZONE_XML=$(curl -fsS -X POST "http://127.0.0.1:${PORT}/2013-04-01/hostedzone" \
  -H "Authorization: AWS4-HMAC-SHA256 Credential=test/20261218/us-east-1/route53/aws4_request, SignedHeaders=host, Signature=0000000000000000" \
  -H "Content-Type: application/xml" \
  -d '<CreateHostedZoneRequest xmlns="https://route53.amazonaws.com/doc/2013-04-01/"><Name>ckrd.io.</Name><CallerReference>alto-harness</CallerReference></CreateHostedZoneRequest>')
ZONE_ID=$(printf "%s\n" "$ZONE_XML" | sed -n 's|.*<Id>/hostedzone/\([^<]*\)</Id>.*|\1|p')
if [ -z "$ZONE_ID" ]; then
  echo "failed to create parent Route53 hosted zone in emulator" >&2
  exit 1
fi

cd "${TMP_DIR}/infra/envs/dev"
"$TF_BIN" init -input=false -no-color >/dev/null
"$TF_BIN" apply -auto-approve -input=false -no-color \
  -var='ami_ids={"us-east-1":"ami-12345678","us-east-2":"ami-23456789","us-west-1":"ami-3456789a","us-west-2":"ami-456789ab"}' \
  -var="route53_zone_id=${ZONE_ID}" >/dev/null

vpcs=$(count_non_default_vpcs)
peerings=$(count_active_peerings)
echo "vpcs=${vpcs}"
echo "peerings=${peerings}"

if [ "$vpcs" -ne 4 ]; then
  echo "expected 4 non-default VPCs, got ${vpcs}" >&2
  exit 1
fi
if [ "$peerings" -ne 6 ]; then
  echo "expected 6 VPC peering connections, got ${peerings}" >&2
  exit 1
fi

# Strict destroy: must exit 0 and leave zero managed resources.
"$TF_BIN" destroy -auto-approve -input=false -no-color -parallelism=1 \
  -var='ami_ids={"us-east-1":"ami-12345678","us-east-2":"ami-23456789","us-west-1":"ami-3456789a","us-west-2":"ami-456789ab"}' \
  -var="route53_zone_id=${ZONE_ID}" >/dev/null

post_vpcs=$(count_non_default_vpcs)
post_peerings=$(count_active_peerings)
state_resources=$("$TF_BIN" state list 2>/dev/null | sed "/^$/d" | wc -l | tr -d " ")
echo "post_destroy_vpcs=${post_vpcs}"
echo "post_destroy_peerings=${post_peerings}"
echo "post_destroy_state_resources=${state_resources}"

if [ "$post_vpcs" -ne 0 ]; then
  echo "expected 0 non-default VPCs after destroy, got ${post_vpcs}" >&2
  exit 1
fi
if [ "$post_peerings" -ne 0 ]; then
  echo "expected 0 VPC peering connections after destroy, got ${post_peerings}" >&2
  exit 1
fi
if [ "$state_resources" -ne 0 ]; then
  echo "expected 0 state resources after destroy, got ${state_resources}" >&2
  exit 1
fi

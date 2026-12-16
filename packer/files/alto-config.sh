#!/bin/sh
set -eu
. /etc/alto/env
install -d -m 0750 /etc/alto
aws ssm get-parameter --region us-east-1 --name "$ALTO_CONFIG_PARAM" --with-decryption \
  --query Parameter.Value --output text > /etc/alto/config.yaml
aws ssm get-parameter --region us-east-1 --name "$ALTO_HOSTS_PARAM" \
  --query Parameter.Value --output text > /etc/alto/hosts.yaml
chmod 0640 /etc/alto/config.yaml /etc/alto/hosts.yaml
if grep -q pending-phase-4 /etc/alto/config.yaml; then
  echo "alto-config: SSM still holds the Phase 3 placeholder" >&2
  exit 1
fi

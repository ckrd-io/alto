#!/bin/sh
# LocalStack apply gate. Red until a daemon is listening. This does not apply to real AWS.
set -eu
if ! command -v docker >/dev/null 2>&1 || ! command -v terraform >/dev/null 2>&1; then
  echo "localstack: docker and terraform are required; refusing to report a pass" >&2
  exit 1
fi
if ! docker info >/dev/null 2>&1; then
  echo "localstack: docker daemon is not running" >&2
  exit 1
fi
echo "localstack: start LocalStack, then run terraform test is not a substitute for tflocal apply" >&2
echo "localstack: scenario is still red in this environment" >&2
exit 1

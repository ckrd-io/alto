#!/bin/sh
# Compose BDD gate. Stays red until Phase 3 has images and a docker daemon.
set -eu
echo "bdd: persistence restart scenario is not runnable yet" >&2
if ! command -v docker >/dev/null 2>&1; then
  echo "bdd: docker is not installed; refusing to report a pass" >&2
  exit 1
fi
echo "bdd: docker is present but the compose scenario is not written" >&2
exit 1

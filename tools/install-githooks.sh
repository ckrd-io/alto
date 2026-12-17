#!/bin/sh
# Install the pre-commit hook that runs test-fast.sh only.
set -eu
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
mkdir -p "${root}/.git/hooks"
cp "${root}/githooks/pre-commit" "${root}/.git/hooks/pre-commit"
chmod +x "${root}/.git/hooks/pre-commit"
echo "pre-commit hook installed"

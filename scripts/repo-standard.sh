#!/usr/bin/env bash
set -uo pipefail
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
cd "$root"
agents="$root/AGENTS.md"
if [ ! -f "$agents" ]; then
  echo "repo-standard: missing AGENTS.md" >&2
  exit 1
fi
fail=0
for key in comments gherkin-runner shell-runner; do
  if ! grep -qE "^${key}:" "$agents"; then
    echo "repo-standard: missing ${key}:" >&2
    fail=1
  fi
done
if [ "$fail" -ne 0 ]; then
  exit 1
fi
runner=$(sed -n 's/^gherkin-runner:[[:space:]]*//p' "$agents" | head -n 1)
echo "repo-standard: gherkin-run"
if ! bash -c "$runner"; then
  echo "repo-standard: gherkin-runner failed" >&2
  fail=1
fi
echo "repo-standard: lint-no-comments"
base=${PHASE4_BASE:-origin/dev}
if ! "$root/scripts/lint-no-comments" --base "$base"; then
  echo "repo-standard: lint-no-comments failed" >&2
  fail=1
fi
if [ "$fail" -ne 0 ]; then
  exit 1
fi
echo "repo-standard: ok"

#!/bin/sh
# Upload a directory of generated files to /alto/dev/... SSM parameters.
# The directory must be outside this repo. Values are read from files and are
# never placed on the command line as text and never written to stdout.
set -eu

root=$(CDPATH= cd -P -- "$(dirname "$0")/.." && pwd)

dry_run=0
if [ "${1:-}" = "--dry-run" ]; then
  dry_run=1
  shift
fi
if [ "$#" -ne 1 ]; then
  echo "usage: ssm-seed.sh [--dry-run] DIRECTORY" >&2
  exit 1
fi

inside_repo() {
  case "$1" in
    "$root"|"$root"/*) return 0 ;;
    *) return 1 ;;
  esac
}

refuse() {
  echo "ssm-seed: refusing to read seed files inside the repo" >&2
  exit 1
}

seed=$1
if [ ! -d "$seed" ]; then
  echo "ssm-seed: not a directory: $seed" >&2
  exit 1
fi
seed=$(CDPATH= cd -P -- "$seed" && pwd)
if inside_repo "$seed"; then
  refuse
fi

list=$(mktemp)
trap 'rm -f "$list"' EXIT INT TERM
find "$seed" \( -type f -o -type l \) -print | sort > "$list"

while IFS= read -r file; do
  [ -n "$file" ] || continue
  resolved=$(readlink -f -- "$file") || exit 1
  if inside_repo "$resolved"; then
    refuse
  fi
  if [ ! -f "$resolved" ]; then
    echo "ssm-seed: not a file: $file" >&2
    exit 1
  fi
  rel=${file#"$seed"/}
  case "$rel" in
    /*|../*|*/../*|*/..)
      echo "ssm-seed: refusing a seed path that escapes the directory" >&2
      exit 1
      ;;
  esac
  name="/alto/dev/${rel}"
  case "$rel" in
    hosts.yaml) ptype=String ;;
    *) ptype=SecureString ;;
  esac
  if [ "$dry_run" -eq 1 ]; then
    printf '%s\n' "$name"
    continue
  fi
  aws ssm put-parameter \
    --region us-east-1 \
    --name "$name" \
    --type "$ptype" \
    --overwrite \
    --value "file://${file}" >/dev/null || exit 1
done < "$list"

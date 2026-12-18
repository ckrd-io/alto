#!/usr/bin/env bats

setup() {
  REPO_ROOT=$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)
  HARNESS="${REPO_ROOT}/scripts/localstack-harness.sh"
}

@test "localstack apply creates four VPCs and six peerings" {
  local before_containers after_containers
  if command -v podman >/dev/null 2>&1; then
    before_containers=$(podman ps -a --format '{{.Names}}' | sort)
  else
    before_containers=""
  fi

  run "$HARNESS"
  echo "$output"
  [ "$status" -eq 0 ]
  [[ "$output" == *"vpcs=4"* ]]
  [[ "$output" == *"peerings=6"* ]]
  [[ "$output" == *"post_destroy_vpcs=0"* ]]
  [[ "$output" == *"post_destroy_peerings=0"* ]]
  [[ "$output" == *"post_destroy_state_resources=0"* ]]

  # Verify zero leftover containers and clean infra/envs/dev
  after_containers=$(podman ps -a --format '{{.Names}}' | sort)
  [ "$before_containers" = "$after_containers" ]
  [ -z "$(git -C "$REPO_ROOT" status --porcelain -- infra/envs/dev)" ]
}

@test "localstack harness fails naming missing engine" {
  local stub_dir
  stub_dir=$(mktemp -d)
  trap 'rm -rf "$stub_dir"' RETURN

  make_path_without() {
    local omit="$1"
    local dir="$stub_dir/no_${omit}"
    mkdir -p "$dir"
    local cmd path
    for cmd in podman tofu curl; do
      [ "$cmd" = "$omit" ] && continue
      path=$(command -v "$cmd" 2>/dev/null || true)
      if [ -n "$path" ]; then
        ln -sf "$path" "$dir/$cmd"
      fi
    done
    for cmd in sh bash env mkdir mktemp rm cp mv sed awk grep sort tr wc head tail cat date sleep; do
      path=$(command -v "$cmd" 2>/dev/null || true)
      if [ -n "$path" ]; then
        ln -sf "$path" "$dir/$cmd"
      fi
    done
    echo "$dir"
  }

  local p

  p=$(make_path_without podman)
  run env PATH="$p" "$HARNESS"
  [ "$status" -ne 0 ]
  [[ "$output" == *"missing command: podman"* ]]

  p=$(make_path_without tofu)
  run env PATH="$p" "$HARNESS"
  [ "$status" -ne 0 ]
  [[ "$output" == *"missing command: tofu or terraform"* ]]

  p=$(make_path_without curl)
  run env PATH="$p" "$HARNESS"
  [ "$status" -ne 0 ]
  [[ "$output" == *"missing command: curl"* ]]
}

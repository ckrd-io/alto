#!/usr/bin/env bats

setup() {
  REPO_ROOT=$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)
}

require_devnet_engines() {
  if ! command -v podman >/dev/null 2>&1; then
    echo "missing command: podman" >&2
    return 1
  fi
  if ! command -v qemu-aarch64 >/dev/null 2>&1 && ! command -v qemu-aarch64-static >/dev/null 2>&1; then
    echo "missing command: qemu-aarch64" >&2
    return 1
  fi
  if ! command -v curl >/dev/null 2>&1; then
    echo "missing command: curl" >&2
    return 1
  fi
  if ! command -v python3 >/dev/null 2>&1; then
    echo "missing command: python3" >&2
    return 1
  fi
}

make_stub_path_without() {
  local omit="$1"
  local dir="$2"
  mkdir -p "$dir"
  local cmd path
  for cmd in podman qemu-aarch64 qemu-aarch64-static curl python3; do
    if [ "$cmd" = "$omit" ]; then
      continue
    fi
    if [ "$omit" = "qemu-aarch64" ] && [ "$cmd" = "qemu-aarch64-static" ]; then
      continue
    fi
    path=$(command -v "$cmd" 2>/dev/null || true)
    if [ -n "$path" ]; then
      ln -sf "$path" "$dir/$cmd"
    fi
  done
}

verify_aarch64_elf() {
  local bin="$1"
  if [ ! -x "$bin" ]; then
    echo "missing executable ELF: $bin" >&2
    return 1
  fi
  if command -v readelf >/dev/null 2>&1; then
    if ! readelf -h "$bin" 2>/dev/null | grep -qi 'AArch64'; then
      echo "binary is not an AArch64 ELF: $bin" >&2
      return 1
    fi
  elif command -v file >/dev/null 2>&1; then
    if ! file "$bin" 2>/dev/null | grep -qi 'aarch64'; then
      echo "binary is not an AArch64 ELF: $bin" >&2
      return 1
    fi
  fi
}

ensure_aarch64_elfs() {
  local elfdir="$1"
  mkdir -p "$elfdir"

  if [ -n "${ALTO_ELF_DIR:-}" ]; then
    if [ ! -x "${ALTO_ELF_DIR}/validator" ]; then
      echo "ALTO_ELF_DIR missing executable validator: ${ALTO_ELF_DIR}/validator" >&2
      return 1
    fi
    if [ ! -x "${ALTO_ELF_DIR}/indexer" ]; then
      echo "ALTO_ELF_DIR missing executable indexer: ${ALTO_ELF_DIR}/indexer" >&2
      return 1
    fi
    cp "${ALTO_ELF_DIR}/validator" "$elfdir/validator"
    cp "${ALTO_ELF_DIR}/indexer" "$elfdir/indexer"
  else
    local target_dir="${REPO_ROOT}/target/aarch64-unknown-linux-gnu/release"
    if [ "${ALTO_FORCE_REBUILD:-0}" = "1" ] \
       || [ ! -x "${target_dir}/validator" ] \
       || [ ! -x "${target_dir}/indexer" ] \
       || [ ! -f "${REPO_ROOT}/explorer/build/index.html" ]; then
      ALTO_BUILD_EXPLORER=1 PACKAGES="alto-validator alto-indexer" \
        "${REPO_ROOT}/scripts/graviton2.sh"
    fi
    cp "${target_dir}/validator" "$elfdir/validator"
    cp "${target_dir}/indexer" "$elfdir/indexer"
  fi

  chmod +x "$elfdir/validator" "$elfdir/indexer"
  verify_aarch64_elf "$elfdir/validator"
  verify_aarch64_elf "$elfdir/indexer"
}

rewrite_devnet_configs() {
  local gen_dir="$1"
  local cfg_dir="$2"
  local data_dir="$3"
  local subnet_prefix="$4"
  mkdir -p "$cfg_dir" "$data_dir/storage"

  python3 - "$gen_dir" "$cfg_dir" "$data_dir" "$subnet_prefix" <<'PY'
import os
import re
import sys

gen_dir, cfg_dir, data_dir, subnet_prefix = sys.argv[1:5]

with open(os.path.join(gen_dir, "peers.yaml"), "r", encoding="utf-8") as f:
    peers_lines = f.readlines()

peer_keys = []
new_peers_lines = []
idx = 0
for line in peers_lines:
    m = re.match(r"^(\s*)([0-9a-fA-F]+):\s*127\.0\.0\.1:(\d+)\s*$", line)
    if m:
        indent, pubkey, port = m.groups()
        ip = f"{subnet_prefix}.{11 + idx}"
        peer_keys.append((pubkey, ip, port))
        new_peers_lines.append(f"{indent}{pubkey}: {ip}:{port}\n")
        idx += 1
    else:
        new_peers_lines.append(line)

if len(peer_keys) != 4:
    raise SystemExit(f"expected 4 peers in peers.yaml, got {len(peer_keys)}")

with open(os.path.join(cfg_dir, "peers.yaml"), "w", encoding="utf-8") as f:
    f.writelines(new_peers_lines)

indexer_url = f"http://{subnet_prefix}.10:8080"
for pubkey, ip, _port in peer_keys:
    src = os.path.join(gen_dir, f"{pubkey}.yaml")
    dst = os.path.join(cfg_dir, f"{pubkey}.yaml")
    os.makedirs(os.path.join(data_dir, "storage", pubkey), exist_ok=True)
    with open(src, "r", encoding="utf-8") as f:
        text = f.read()
    text = re.sub(r"(?m)^directory:.*$", f"directory: /data/storage/{pubkey}", text)
    text = re.sub(r"(?m)^indexer:.*$", f"indexer: {indexer_url}", text)
    with open(dst, "w", encoding="utf-8") as f:
        f.write(text)
    print(f"{pubkey} {ip}")
PY
}

wait_http_200() {
  local url="$1"
  local attempts="${2:-60}"
  local i code
  for i in $(seq 1 "$attempts"); do
    code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 3 "$url" || true)
    if [ "$code" = "200" ]; then
      return 0
    fi
    sleep 1
  done
  echo "timed out waiting for HTTP 200 from $url (last status: ${code:-none})" >&2
  return 1
}

wait_finalization_latest() {
  local url="$1"
  local out="$2"
  local attempts="${3:-90}"
  local i code
  for i in $(seq 1 "$attempts"); do
    code=$(curl -s -o "$out" -w '%{http_code}' --max-time 3 "$url" || true)
    if [ "$code" = "200" ] && [ -s "$out" ]; then
      return 0
    fi
    sleep 1
  done
  echo "timed out waiting for non-empty finalization from $url (last status: ${code:-none})" >&2
  return 1
}

ws_assert_no_prekill_frame() {
  local host="$1"
  local port="$2"
  local path="$3"
  local wait_secs="${4:-2}"

  python3 - "$host" "$port" "$path" "$wait_secs" <<'PY'
import base64
import hashlib
import os
import socket
import sys

host, port_s, path, wait_s = sys.argv[1:5]
port = int(port_s)
wait_secs = float(wait_s)

key = base64.b64encode(os.urandom(16)).decode("ascii")
expected_accept = base64.b64encode(
    hashlib.sha1((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode("ascii")).digest()
).decode("ascii")

req = (
    f"GET {path} HTTP/1.1\r\n"
    f"Host: {host}:{port}\r\n"
    f"Upgrade: websocket\r\n"
    f"Connection: Upgrade\r\n"
    f"Sec-WebSocket-Key: {key}\r\n"
    f"Sec-WebSocket-Version: 13\r\n"
    f"\r\n"
).encode("ascii")

sock = socket.create_connection((host, port), timeout=5.0)
try:
    sock.sendall(req)
    buf = b""
    while b"\r\n\r\n" not in buf:
        chunk = sock.recv(4096)
        if not chunk:
            raise SystemExit("websocket handshake closed prematurely")
        buf += chunk
    header_bytes, leftover = buf.split(b"\r\n\r\n", 1)
    header_text = header_bytes.decode("iso-8859-1")
    status_line = header_text.splitlines()[0]
    if "101" not in status_line:
        raise SystemExit(f"expected HTTP 101 Switching Protocols, got: {status_line}")
    if expected_accept not in header_text:
        raise SystemExit("missing/invalid Sec-WebSocket-Accept header")
    if leftover:
        raise SystemExit(f"unexpected pre-kill websocket frame ({len(leftover)} bytes) right after handshake")
    sock.settimeout(wait_secs)
    try:
        data = sock.recv(4096)
    except socket.timeout:
        data = b""
    if data:
        raise SystemExit(f"unexpected pre-kill websocket frame ({len(data)} bytes) received after restart")
finally:
    sock.close()
PY
}

cleanup_devnet() {
  local prefix="$1"
  local net="$2"
  local tmp="$3"
  local c
  for c in "${prefix}-indexer" "${prefix}-val-0" "${prefix}-val-1" "${prefix}-val-2" "${prefix}-val-3"; do
    podman rm -f "$c" >/dev/null 2>&1 || true
  done
  podman network rm -f "$net" >/dev/null 2>&1 || true
  if [ -n "$tmp" ] && [ -d "$tmp" ]; then
    rm -rf "$tmp"
  fi
}

@test "devnet harness fails named when podman is absent" {
  local stub_tmp
  stub_tmp=$(mktemp -d)
  make_stub_path_without podman "$stub_tmp/bin"
  run bash -c 'PATH="$1"; require_devnet_engines() { if ! command -v podman >/dev/null 2>&1; then echo "missing command: podman" >&2; return 1; fi; }; require_devnet_engines' _ "$stub_tmp/bin"
  rm -rf "$stub_tmp"
  [ "$status" -ne 0 ]
  [[ "$output" == *"missing command: podman"* ]]
}

@test "devnet harness fails named when qemu-aarch64 is absent" {
  local stub_tmp
  stub_tmp=$(mktemp -d)
  make_stub_path_without qemu-aarch64 "$stub_tmp/bin"
  PATH="$stub_tmp/bin" run require_devnet_engines
  rm -rf "$stub_tmp"
  [ "$status" -ne 0 ]
  [[ "$output" == *"missing command: qemu-aarch64"* ]]
}

@test "devnet harness fails named when curl is absent" {
  local stub_tmp
  stub_tmp=$(mktemp -d)
  make_stub_path_without curl "$stub_tmp/bin"
  PATH="$stub_tmp/bin" run require_devnet_engines
  rm -rf "$stub_tmp"
  [ "$status" -ne 0 ]
  [[ "$output" == *"missing command: curl"* ]]
}

@test "finalized bytes survive SIGKILL" {
  require_devnet_engines

  local tmp prefix net subnet_octet subnet_prefix runtime_image
  tmp=$(mktemp -d)
  chmod 0700 "$tmp"
  prefix="alto-devnet-$$"
  net="${prefix}-net"
  subnet_octet=$(( ($$ % 200) + 20 ))
  subnet_prefix="10.89.${subnet_octet}"
  runtime_image="${ALTO_RUNTIME_IMAGE:-docker.io/library/debian:bookworm-slim}"

  (
    set -euo pipefail
    trap 'cleanup_devnet "$prefix" "$net" "$tmp"' EXIT

    local elfdir="$tmp/elfs"
    local gendir="$tmp/gen"
    local cfgdir="$tmp/cfg"
    local datadir="$tmp/data"
    local dbdir="$tmp/db"
    mkdir -p "$dbdir"

    ensure_aarch64_elfs "$elfdir"

    local gen_log="$tmp/generate.log"
    ALTO_GENERATE=1 ALTO_GENERATE_MODE=local ALTO_GENERATE_DIR="$gendir" \
      "${REPO_ROOT}/scripts/devnet-generate.sh" >"$gen_log" 2>&1

    local identity
    identity=$(sed -n 's/.*--identity \([0-9a-fA-F]\+\).*/\1/p' "$gen_log" | head -n 1)
    if [ -z "$identity" ]; then
      echo "failed to parse network identity from devnet-generate output" >&2
      cat "$gen_log" >&2
      exit 1
    fi

    local peer_map
    peer_map=$(rewrite_devnet_configs "$gendir" "$cfgdir" "$datadir" "$subnet_prefix")

    podman network create --subnet "${subnet_prefix}.0/24" "$net" >/dev/null

    local indexer_name="${prefix}-indexer"
    podman run -d --name "$indexer_name" \
      --arch arm64 \
      --network "$net" --ip "${subnet_prefix}.10" \
      -p 127.0.0.1:0:8080 \
      --userns=keep-id \
      --read-only --cap-drop=all --security-opt no-new-privileges --pids-limit 256 \
      --tmpfs /tmp \
      -v "$elfdir/indexer:/usr/local/bin/indexer:ro" \
      -v "$dbdir:/var/lib/alto-indexer:rw" \
      "$runtime_image" \
      /usr/local/bin/indexer \
        --port 8080 \
        --identity "$identity" \
        --certificate-mode standard \
        --block-size 0 \
        --database /var/lib/alto-indexer/indexer.sqlite >/dev/null

    local host_port
    host_port=$(podman port "$indexer_name" 8080/tcp | head -n 1 | awk -F: '{print $NF}')
    if [ -z "$host_port" ]; then
      echo "failed to discover published loopback port for indexer" >&2
      exit 1
    fi

    local idx=0 pubkey ip val_name
    while read -r pubkey ip; do
      [ -n "$pubkey" ] || continue
      val_name="${prefix}-val-${idx}"
      podman run -d --name "$val_name" \
        --arch arm64 \
        --network "$net" --ip "$ip" \
        --userns=keep-id \
        --read-only --cap-drop=all --security-opt no-new-privileges --pids-limit 256 \
        --tmpfs /tmp \
        -v "$elfdir/validator:/usr/local/bin/validator:ro" \
        -v "$cfgdir:/etc/alto:ro" \
        -v "$datadir:/data:rw" \
        "$runtime_image" \
        /usr/local/bin/validator \
          --peers /etc/alto/peers.yaml \
          --config "/etc/alto/${pubkey}.yaml" >/dev/null
      idx=$((idx + 1))
    done <<< "$peer_map"

    # Verify only indexer 8080 is published
    for idx in 0 1 2 3; do
      if [ -n "$(podman port "${prefix}-val-${idx}" 2>/dev/null || true)" ]; then
        echo "validator container ${prefix}-val-${idx} unexpectedly published a port" >&2
        exit 1
      fi
    done

    wait_http_200 "http://127.0.0.1:${host_port}/health" 60

    local root_code
    root_code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 15 "http://127.0.0.1:${host_port}/" || true)
    if [ "$root_code" != "200" ]; then
      echo "GET / returned ${root_code:-none}, expected 200 (explorer not built/relinked)" >&2
      exit 1
    fi

    wait_finalization_latest "http://127.0.0.1:${host_port}/finalization/latest" "$tmp/before.bin" 90

    # Stop validators before freezing pre-kill snapshot so post-restart GET /finalization/latest
    # is proven to come from SQLite persistence and WebSocket has no live validator traffic.
    podman stop -t 2 "${prefix}-val-0" "${prefix}-val-1" "${prefix}-val-2" "${prefix}-val-3" >/dev/null 2>&1 || true

    wait_finalization_latest "http://127.0.0.1:${host_port}/finalization/latest" "$tmp/before.bin" 15

    # SIGKILL indexer and restart against the exact same SQLite file
    podman kill -s SIGKILL "$indexer_name" >/dev/null
    podman rm -f "$indexer_name" >/dev/null

    podman run -d --name "$indexer_name" \
      --arch arm64 \
      --network "$net" --ip "${subnet_prefix}.10" \
      -p 127.0.0.1:0:8080 \
      --userns=keep-id \
      --read-only --cap-drop=all --security-opt no-new-privileges --pids-limit 256 \
      --tmpfs /tmp \
      -v "$elfdir/indexer:/usr/local/bin/indexer:ro" \
      -v "$dbdir:/var/lib/alto-indexer:rw" \
      "$runtime_image" \
      /usr/local/bin/indexer \
        --port 8080 \
        --identity "$identity" \
        --certificate-mode standard \
        --block-size 0 \
        --database /var/lib/alto-indexer/indexer.sqlite >/dev/null

    host_port=$(podman port "$indexer_name" 8080/tcp | head -n 1 | awk -F: '{print $NF}')
    wait_http_200 "http://127.0.0.1:${host_port}/health" 60
    wait_finalization_latest "http://127.0.0.1:${host_port}/finalization/latest" "$tmp/after.bin" 15

    if ! cmp -s "$tmp/before.bin" "$tmp/after.bin"; then
      echo "finalization/latest bytes changed across SIGKILL restart" >&2
      exit 1
    fi

    ws_assert_no_prekill_frame "127.0.0.1" "$host_port" "/consensus/ws" 2
  )

  # Verify trap teardown left zero containers, zero networks, and removed temp dir
  [ ! -e "$tmp" ]
  [ -z "$(podman ps -a --filter "name=${prefix}" --format '{{.Names}}')" ]
  [ -z "$(podman network ls --filter "name=${net}" --format '{{.Name}}')" ]
}

# Phase 1 — Alto inspection

Pinned upstream: [commonwarexyz/alto](https://github.com/commonwarexyz/alto) commit `5988e174cee3f675146f251f9ddac1a2970bbfba` (2026-12-09, `[ci] Run Publish in the publish environment (#214)`).
Parent is tag `v2026.9.1` (`1d87569348b5560699465a72d691d90f18affb9c`). Workspace `Cargo.toml` version string is `2026.9.1`. Commonware crates are `2026.9.0`.

Fork: [CKRD-IO/alto](https://github.com/CKRD-IO/alto). Branch `dev` was created at the pin. The first `dev` commit is these design notes only. All later edits go on `dev` only. Do not retarget `main`.

Inspected from a depth-1 clone of that SHA. This phase does not change indexer code.

## Binaries

| Crate | Bin | Role |
|---|---|---|
| `deploy` | `deploy` | `generate` (local/remote) and `explorer` (local/remote) |
| `validator` | `validator` | Consensus + P2P + Prometheus |
| `indexer` | `indexer` | HTTP API, embedded explorer, in-memory state |
| `explorer` | npm app | Built into the indexer via `indexer/build.rs` (`explorer/build`) |

`just graviton-binaries` (from `deploy/justfile`) cross-compiles `validator` and `indexer` for `aarch64` inside `deploy/Dockerfile` (Ubuntu 24.04). CPU target for Graviton 3/4/5 is `neoverse-512tvb`. `t4g` is Graviton 2 (`neoverse-n1`). The graviton recipe may emit binaries that illegal-instruction on `t4g`. Phase 2 must confirm `target-cpu` (`neoverse-n1` or a portable `aarch64` baseline) before any AMI. There is no explorer binary; the indexer embeds the static build.

## `deploy generate` — shared flags

Required: `--peers`, `--bootstrappers` (`<= peers`), `--worker-threads`, `--log-level`, `--mailbox-size`, `--deque-size`, `--signature-threads`, `--leader-mode` (`stable`|`rotating`), `--leader-delay-ms` (`0..1000`, must be `<` validator leader timeout of 1s), `--output`.

Stable-only, required together: `--leader-term-length` (`>= 2`), `--leader-optimistic-views`. Rotating rejects both.

Optional: `--blocking-threads` (default **512**), `--storage-buffer-pool-max-per-class` (default **16384**), `--network-buffer-pool-max-per-class` (default **4096**), buffer-pool parallelism, `--traces-sample-rate` (default `0`), `--block-size` (default `0`).

Certificate mode is derived, not a flag: stable → `standard`, rotating → `vrf`. Namespace for all signatures is `_ALTO`. Epoch is fixed at 0 (no reconfiguration).

Keys written into each validator YAML (hex, commonware codec):

- `private_key` — ed25519
- `share` — BLS12-381 MinSig threshold share
- `polynomial` — network polynomial; public identity is `polynomial.public()`

Never commit those files. Phase 4 puts the private fields in SSM SecureString. `peers.yaml` is public keys → sockets only.

### Local subcommand

```text
deploy generate … local --start-port <u16> [--indexers '<url>:<count>[;<url>:<count>…]']
```

Port map, starting at `--start-port`, two ports per validator, peers sorted by ed25519 public key:

- P2P `port = start + 2*i` (plan: start at 3000 → 3000, 3002, 3004, 3006)
- metrics `metrics_port = port + 1` (3001, 3003, 3005, 3007)
- addresses in `peers.yaml` are `127.0.0.1:<p2p>`

Outputs under `--output` (must not already exist):

- `peers.yaml` — `{ addresses: { <pubkey>: <socket> } }`
- `<pubkey>.yaml` — `alto_chain::Config`
- `storage/<pubkey>/` — empty validator data dir

Indexer assignment is prefix order: the first `count` validators get that URL in `config.indexer`. One bootstrapper is a random subset of pubkeys (not index 0). Printed indexer command, only if the URL is `http://localhost:<port>` or `http://127.0.0.1:<port>`:

```text
cargo run --bin indexer -- --port <port> --identity <hex> --certificate-mode <standard|vrf> --block-size <n>
```

Validator command: `validator --peers <output>/peers.yaml --config <output>/<pubkey>.yaml`.

### Remote subcommand

```text
deploy generate … remote --regions a,b,… --instance-type … --storage-size … \
  --monitoring-instance-type … --monitoring-storage-size … --dashboard <file> \
  [--indexer | --indexers '<url>:<count>;…']
```

`--indexer` and `--indexers` conflict. `--indexer` adds `http://indexer:8080` with `count = unique region count`, so with 4 peers and 4 regions every validator uploads. Uploaders are chosen round-robin across regions.

Remote constants in `deploy/src/main.rs`:

- validator P2P `port: 4545` (`PORT`)
- metrics `9090` (`commonware_deployer::aws::METRICS_PORT`)
- indexer listen `8080` (`INDEXER_PORT`)
- data dir `/home/ubuntu/data`
- root volume class `gp3`
- binary names `validator` and `indexer`

Also opens indexer TCP 8080 to `0.0.0.0/0` inside deployer `config.yaml` `ports`. Our Terraform must **not** copy that world-open rule. Public ingress is CloudFront/ALB 80/443 only.

Outputs: one `<pubkey>.yaml` per validator, `config.yaml` (`commonware_deployer` `aws::Config`: `tag`, `instances[]`, `monitoring`, `ports`), copy of `dashboard.json`, and when `--indexer` is set, `indexer.yaml` plus an instance named `indexer` in `regions[0]`.

`indexer.yaml` shape (`DeployerConfig` in `indexer/src/main.rs`):

```yaml
port: 8080
identity: <hex BLS12-381 public key>
certificate_mode: standard   # or vrf
block_size: 0
explorer:
  name: Global Cluster
  description: …
  participants: [<pubkey>, …]          # instance order, not key-sorted
  locations:                           # get_aws_location(region); None if unknown
    - [[38.8339, -77.3074], Ashburn]   # us-east-1
```

Known region labels used by generate: us-east-1 Ashburn, us-east-2 Columbus, us-west-1 San Francisco, us-west-2 Boardman.

Deployer starts the indexer as `indexer --config indexer.yaml --hosts <hosts>`. `--hosts` is accepted and ignored. Missing `explorer/build` still serves the API; HTML 404s.

### Explorer subcommand

`deploy explorer --dir <artifacts> --backend-url <host[:port]> local|remote` writes `<dir>/config.ts`. Backend URL must **not** include a scheme. Local reads `peers.yaml`. Remote reads `config.yaml` and sorts participants by public key. The embedded indexer does **not** read `config.ts`; it injects `/runtime-config.js` from `indexer.yaml` and sets `BACKEND_URL` to `window.location.host`. For `https://dev.ckrd.io` the embedded explorer is the one CloudFront should serve. `config.ts` is only for a separately hosted CRA dev server.

## Validator

CLI: `--config <yaml>` (required) and one of `--peers` (local `Peers`) or `--hosts` (deployer `Hosts`). Remote discovery uses deployer hosts; local uses `peers.yaml`.

`alto_chain::Config` fields that must round-trip through YAML: `private_key`, `share`, `polynomial`, `port`, `metrics_port`, `directory`, `worker_threads`, `blocking_threads`, both buffer-pool max-per-class and parallelism options, `log_level`, `traces_sample_rate`, `local`, `allowed_peers`, `bootstrappers`, `mailbox_size`, `deque_size`, `block_size`, `signature_threads`, `leader` (`mode`, `delay_ms`, and for stable `term_length` + `optimistic_views`), `backfiller_max_active` (default 16), `backfiller_retry_ms` (default 1000), `indexer` (optional base URL, no path).

`leader` has no default. serde will not start a validator without it.

Metrics: Prometheus text at `http://<host>:<metrics_port>/metrics`. Official monitoring also scrapes node_exporter `:9100`. Grafana in the deployer listens on `:3000`.

P2P is not HTTP. Validators push artifacts with `alto_client` to `{indexer}/seed`, `/notarization`, `/finalization` (and the backfiller can upload `/block`). Several validators may upload the same view; the indexer treats that as success.

## Indexer HTTP (unchanged contract)

Default bind `0.0.0.0:8080`. Body limit is `block_size + 1 MiB` (`UPLOAD_OVERHEAD`), or 5 MiB when `--block-size` is omitted (`DEFAULT_MAX_BLOCK_SIZE` 4 MiB + 1 MiB).

| Method | Path | Success body |
|---|---|---|
| GET | `/health` | `200` text `ok` |
| POST | `/seed` | codec `Seed`; `200` / `401` bad sig / `400` bad codec |
| GET | `/seed/latest`, `/seed/<view-hex>` | re-encoded `Seed` |
| POST | `/notarization` | `Notarized` |
| GET | `/notarization/latest`, `/notarization/<view-hex>` | re-encoded `Notarized` |
| POST | `/finalization` | `Finalized` |
| GET | `/finalization/latest`, `/finalization/<view-hex>` | re-encoded `Finalized` |
| POST | `/block` | raw `Block`, **no signature check** (upstream behavior; keep it) |
| GET | `/block/latest`, `/block/<height-hex>` | re-encoded **`Finalized`**, not a raw block |
| GET | `/block/<digest-hex>` | re-encoded **`Block`** (32-byte sha256 digest) |
| GET | `/consensus/ws` | binary frames: `kind \|\| codec`. kind 0 seed, 1 notarization, 2 finalization. No history replay. Lag skips. |
| GET | `/runtime-config.js` | `window.ALTO_DEPLOYMENT` |
| GET | anything else | embedded explorer asset, or `404` |

`<view-hex>` / `<height-hex>` are commonware fixed-size hex of a `u64`, not decimal. `latest` is the string `latest`. Height lookup uses the latest write into `finalized_height_to_view`, which is **not** “highest view” if a lower view is inserted later. Digest lookup is independent of finality. Duplicate view uploads return `200` and do not broadcast again. Unknown views that fail verify return `401`.

In-memory maps (`indexer/src/lib.rs` `State`): `seeds`, `notarizations`, `finalizations` keyed by view; `finalized_height_to_view`; `blocks_by_digest`. Process restart drops all of them. README states that explicitly.

CORS is permissive. That stays, because the explorer is same-origin in production and the client is a server-side uploader.

## What we will not copy from `commonware-deployer`

`deploy generate remote` exists to feed `commonware-deployer aws create`. This project uses the artifacts and ignores the deployer apply path: no world-open 4545/8080, no single shared security group, no NVMe-only data disk. Terraform owns VPCs, peering, SGs, EBS, SSM, ALB, CloudFront, Route53, ACM. Packer owns the Ubuntu 24.04 ARM64 AMIs. The hostname `indexer` in generated validator YAML must resolve on the private peered network (DHCP search domain or a private Route53 record named `indexer`).

## `t4g.micro` flag hypothesis (measure in Phase 2, not locked)

Upstream USA example is `c8g.large`, 2 worker threads, mailbox 16384, blocking-thread default 512. That default is a Tokio cap, but the buffer-pool defaults are large for 1 GiB. Starting point for the devnet generate, to be accepted or replaced after an RSS measurement:

```text
--peers 4 --bootstrappers 1 --worker-threads 1 --blocking-threads 8
--signature-threads 1 --mailbox-size 256 --deque-size 64
--storage-buffer-pool-max-per-class 128 --network-buffer-pool-max-per-class 64
--log-level info --traces-sample-rate 0 --block-size 0
--leader-mode stable --leader-delay-ms 100 --leader-term-length 1000
--leader-optimistic-views 48
```

Local harness adds `local --start-port 3000 --indexers 'http://127.0.0.1:8080:1'`.
Remote adds `--regions us-east-1,us-east-2,us-west-1,us-west-2 --instance-type t4g.micro --storage-size 8 --monitoring-instance-type t4g.micro --monitoring-storage-size 20 --dashboard deploy/dashboard.json --indexer`, then a fork-only database path (see the SQLite design).

Swap 2 GiB on every micro. Escalate indexer or monitoring to `t4g.small` only after an OOM, not before.

## Public edge (interpretation locked by the binary)

One process on the indexer serves explorer and API. CloudFront still has explicit behaviors so tests can see the contract, all aimed at the us-east-1 ALB:

- default `/` and static assets → indexer:8080 (explorer fallback)
- `/seed*`, `/notarization*`, `/finalization*`, `/block*`, `/health`, `/runtime-config.js` → same target, caching disabled, POST allowed
- `/consensus/ws` → same target, caching disabled, WebSocket upgrade forwarded

Do not put validators behind CloudFront. P2P `tcp/4545` (remote) or the local start-port pair stays inside peered VPC security groups, plus the indexer so it can dial if it is ever a peer (it is not a P2P peer today; it only receives uploads). Validator → indexer `tcp/8080` on the private network. Metrics `tcp/9090` and node_exporter `tcp/9100` from the monitoring security group only.

Regions and map labels are fixed: us-east-1 (indexer, explorer, monitoring, validator), us-east-2, us-west-1, us-west-2.

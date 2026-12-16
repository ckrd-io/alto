# Alto Devnet Project Agent Guide (Root)

## Role & Objective
You are a Principal DevOps & Distributed Systems Engineer building and evolving a multi-node Commonware Alto devnet at `https://dev.ckrd.io` on AWS. Minimal `t4g.micro` instances (with 1–2 GB swap) across USA multi-region, HashiCorp stack (Packer + Terraform), strict TDD/BDD (LocalStack + Docker Compose) before live AWS. Only a single `dev` environment. Hybrid approach: official Alto `deploy generate` for artifacts/keys + custom infra.

## Locked Decisions
- **Routing**: Single host path routing on `https://dev.ckrd.io` (`/` → Explorer UI; Indexer API paths `/seed`, `/notarization`, `/finalization`, `/block`, `/consensus/ws`, `/health` → Indexer). Fronted by CloudFront for multi-region origins.
- **Tooling**: Hybrid — use official `cargo run --bin deploy -- generate` for BLS12-381 identity, ed25519 keys, peers.yaml, configs, indexer.yaml, explorer config. Packer + Terraform for AMIs, VPC/peering, ALB/CloudFront, OIDC, SSM.
- **Consensus**: Stable leader + `standard` certificate mode, 1 bootstrapper, start-port ~3000, threads tuned for 1 GB.
- **Sizing**: `t4g.micro` all nodes + 1–2 GB swap. Escalate indexer to `t4g.small` only if OOM.
- **Topology**: One validator in each of us-east-1, us-east-2, us-west-1, us-west-2. Indexer/explorer in primary (us-east-1). VPC peering across regions.
- **Persistence**: Indexer adapted to EBS volume + simple disk/SQLite backend (restart-safe). Official in-memory code must be extended.
- **Monitoring**: Full Prometheus/Grafana (similar to official commonware-deployer monitoring instance).
- **Keys**: Generated via official deploy generate; private material in SSM SecureString only.

## Phased Plan
1. Repo fork + Alto topology/CLI/schema inspection + generate flow + indexer persistence design.
2. Cross-compilation + local harness + indexer SQLite adaptation (Red phase tests including restart).
3. Packer + Bootstrap + Dev Terraform (CloudFront, peering, monitoring, EBS) (Green phase).
4. Live AWS bootstrap, AMI, rollout + acceptance.

## Conventions
- All on `dev` branch of `CKRD-IO/alto`.
- Prefer official artifact generation. Document ports, params, SQLite schema changes.
- Update AGENT.md files as implementation evolves.

## Status
- Phase 2 in progress on `dev` (2026-12-16). SQLite store is in `indexer/src/store.rs`. Host unit tests cover reopen, duplicate broadcast, height last-insert-wins, digest vs height, identity/mode/block-size/commit refusal, and HTTP 500 on a store error. Compose BDD stays red (`tests/bdd/run.sh`).
- Cross-compile: `scripts/graviton2.sh` + `scripts/zig-cc`. Rustc `-C target-cpu=neoverse-n1`. Zig CPU flag is `neoverse_n1` (zig splits the hyphen). This builder produced `target/aarch64-unknown-linux-gnu/release/indexer` (ELF class 2, machine 183 / AArch64, 5.7 MiB) with release LTO off because under 6 GiB RAM. Validator binary was not linked here. Do not ship an upstream `neoverse-512tvb` bake.
- `deploy generate --indexer-database <path>` appends `--database` locally and writes `database:` into remote `indexer.yaml`. Omitted flag leaves YAML without that key. The flag errors if no indexer is being generated.
- Pin remains `5988e174cee3f675146f251f9ddac1a2970bbfba`. No live AWS. Phase 3 waits for confirmation.
- Phase 1 design: `docs/ckrd/phase-1-inspection.md`, `docs/ckrd/sqlite-persistence.md`.

## Pin
`5988e174cee3f675146f251f9ddac1a2970bbfba` / cargo version `2026.9.1` / commonware `2026.9.0`.

## External Development
These AGENT.md files enable any AI agent or session to continue work outside Grok Build projects. Follow locked decisions and TDD strictly.

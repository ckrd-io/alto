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
- Phase 1 complete (2026-12-16). Awaiting confirmation before Phase 2.
- Fork: `CKRD-IO/alto`, branch `dev`. Phase 1 design docs are committed on `dev`. No indexer code yet. Pin `5988e174cee3f675146f251f9ddac1a2970bbfba` (parent tag `v2026.9.1`).
- Inspection: `docs/phase-1-inspection.md` (local project copy) and `docs/ckrd/phase-1-inspection.md` on the fork.
- SQLite design: `docs/sqlite-persistence.md`. In-memory store stays the default; `--database` / `indexer.yaml` `database:` selects SQLite. Wire format unchanged. Restart test is specified and not yet written.
- Phase 2 is next: cross-compile (confirm `t4g` / Graviton 2 CPU target; do not assume `just graviton` `neoverse-512tvb`), failing persistence tests, then the store.
- Do not `terraform apply` until Phase 3 tests are green. Do not start Phase 4.

## Pin
`5988e174cee3f675146f251f9ddac1a2970bbfba` / cargo version `2026.9.1` / commonware `2026.9.0`.

## External Development
These AGENT.md files enable any AI agent or session to continue work outside Grok Build projects. Follow locked decisions and TDD strictly.

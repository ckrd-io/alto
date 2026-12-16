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
- Phase 3 plans are on `dev` (2026-12-16). `terraform test` is green for `infra/bootstrap` and `infra/envs/dev` (`command = plan`, `init -backend=false`). `packer validate packer/alto.pkr.hcl` is green after `packer init`. No `terraform apply`. No AMI publish.
- Compose BDD (`tests/bdd/run.sh`) and LocalStack (`tests/terraform/localstack.sh`) stay red. This sandbox has no Docker. `scripts/phase3-check.sh` does not treat that absence as a Terraform pass, and it does not hide a Terraform or Packer failure. Do not start Phase 4 until those two gates are actually green.
- Cross-compile: both ELFs are `aarch64-unknown-linux-gnu`, machine 183. Indexer 5.7 MiB, validator 25 MiB, built with `scripts/graviton2.sh` (`PACKAGE=alto-validator` for the validator). Release LTO was off because the builder has under 6 GiB RAM. CPU is `neoverse-n1`, not upstream `neoverse-512tvb`. Explorer assets are not embedded; `GET /` will 404 until `explorer/build` exists and the indexer is rebuilt.
- Pin remains `5988e174cee3f675146f251f9ddac1a2970bbfba`. Phase 1 design: `docs/ckrd/phase-1-inspection.md`, `docs/ckrd/sqlite-persistence.md`.
- Container test program (S0, not started): `docs/ckrd/container-test-program.md`. Do not import paperclip-dev. Shared container code is an issue on `0MM-Network/0mm-containers`, implemented there, then `git subrepo pull tools/0mm-containers`. Alto tests are written here. No behave runner. No copy of `bin/_run`.

## Pin
`5988e174cee3f675146f251f9ddac1a2970bbfba` / cargo version `2026.9.1` / commonware `2026.9.0`.

## External Development
These AGENT.md files enable any AI agent or session to continue work outside Grok Build projects. Follow locked decisions and TDD strictly.

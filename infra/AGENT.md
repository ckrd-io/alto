# Infra Agent Guide (Terraform / Bootstrap / Networking / CloudFront)

## Responsibilities
- `infra/bootstrap/`: S3 state, DynamoDB lock, GitHub OIDC IdP + Role for `repo:CKRD-IO/alto:ref:refs/heads/dev`.
- `infra/envs/dev/`: Multi-region USA VPCs with peering (us-east-1, us-east-2, us-west-1, us-west-2). One `t4g.micro` validator per region. Indexer/explorer + monitoring in us-east-1. ALB in primary + CloudFront distribution for `dev.ckrd.io` (origins across regions or primary). ACM cert. Route53. Security Groups (P2P locked across peered regions; public via CloudFront/ALB). SSM for keys. EBS volumes for indexer persistence.
- Remote backend for LocalStack.

## Key Integrations
- Consume official `deploy generate` artifacts.
- Cloud-init for swap, systemd, SQLite-backed indexer startup.
- Monitoring: Prometheus + Grafana instance scraping metrics ports, similar to official.

## Testing
- `.tftest.hcl` for multi-region placement, peering, SG rules, CloudFront/ALB behaviors, Route53, ACM, OIDC, SSM, EBS attachment.

## Phase 1 notes (do not implement until Phase 3)
- Public HTTP is one origin: the us-east-1 indexer ALB, port 8080. The binary already serves explorer fallback and the API. CloudFront behaviors still split `/`, `/seed`, `/notarization`, `/finalization`, `/block`, `/consensus/ws`, `/health`, `/runtime-config.js` so the path contract is testable. Cache API and WS at TTL 0. Forward the WebSocket upgrade on `/consensus/ws`.
- Do not copy deployer `config.yaml` `ports` (`4545` and `8080` open to `0.0.0.0/0`).
- Remote P2P is `tcp/4545` (generate constant `PORT`), metrics `tcp/9090`, node_exporter `tcp/9100` from the monitoring SG only, indexer `tcp/8080` from the ALB SG and from validator SGs.
- Local harness ports start at 3000, stride 2 (P2P even, metrics odd).
- Private DNS must resolve the generate hostname `indexer` to the indexer private address across all four peered VPCs.
- Indexer EBS gp3 30 GiB at `/var/lib/alto-indexer`, separate from the validator data dir `/home/ubuntu/data`.
- Regions: validator in each of us-east-1, us-east-2, us-west-1, us-west-2. Indexer and monitoring in us-east-1. `regions[0]` must be `us-east-1` because `deploy generate --indexer` places the indexer there.

## Evolution
- Support binary updates via new AMI. Document peering costs and CloudFront origins.

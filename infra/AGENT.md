# Infra Agent Guide (Terraform / Bootstrap / Networking / CloudFront)

## Responsibilities
- `infra/bootstrap/`: S3 state `ckrd-alto-tfstate` (versioned, `aws:kms`, public access block), DynamoDB lock `ckrd-alto-tflock` hash key `LockID`, GitHub OIDC IdP `token.actions.githubusercontent.com`, role `alto-dev-github` trusted only for `repo:ckrd-io/alto:ref:refs/heads/dev`. The original locked string was uppercase `CKRD-IO`; the GitHub move made the live subject lowercase. Confirm the token `sub` if assume-role fails. Do not silently switch it back.
- `infra/envs/dev/`: four VPCs, six peering connections, one `t4g.micro` validator per region, indexer and monitoring in us-east-1. Fixed private IPs: validators `10.0.1.10`, `10.1.1.10`, `10.2.1.10`, `10.3.1.10`; indexer `10.0.1.20`; monitoring `10.0.1.30`. CIDRs `10.0.0.0/16`, `10.1.0.0/16`, `10.2.0.0/16`, `10.3.0.0/16`. us-east-1 has a second public subnet `10.0.2.0/24` in `us-east-1b` so the ALB has two AZs.
- Public edge: ACM `dev.ckrd.io` plus SAN `grafana.dev.ckrd.io` (DNS validation records are an output, not created, because `for_each` on computed validation options breaks plan). ALB `alto-dev` is the only world-open ingress (80/443). HTTPS default target is the indexer on 8080, health `/health`. Host rule priority 1 sends `grafana.dev.ckrd.io` to Grafana on 3000. CloudFront has one origin, the ALB, alias `dev.ckrd.io` only. Default behavior is CachingOptimized plus AllViewer. Ordered behaviors for the API paths use CachingDisabled plus AllViewer. Route53 aliases need an existing parent zone (`route53_zone_id`).
- Private zone `alto.internal`, associated to all four VPCs, A record `indexer` → `10.0.1.20`, DHCP search domain `alto.internal`.
- Instances sit in public subnets with public IPs and an IGW so SSM works without NAT or VPC endpoints. Inbound stays locked. IMDSv2 required. Root gp3 8 GiB encrypted. Indexer extra volume gp3 30 GiB encrypted, `us-east-1a`, `/dev/xvdf`.
- SSM parameters are placeholders `pending-phase-4` with `ignore_changes` on the value. `alto-config.sh` exits if that placeholder remains, so nodes do not start on the placeholder. Hosts names must be the ed25519 pubkey hex plus the literal `indexer`. Terraform does not know the pubkeys yet.
- IAM node role `alto-dev-node`: `AmazonSSMManagedInstanceCore` plus `ssm:GetParameter(s)` on `arn:aws:ssm:*:*:parameter/alto/dev/*`.
- P2P `tcp/4545` is security-group to security-group among validators and the indexer, not `0.0.0.0/0`. Metrics `9090` and node_exporter `9100` come from the monitoring SG only. Indexer `8080` comes from the ALB and the validator SGs. Grafana `3000` comes from the ALB only. Do not copy deployer world-open `4545`/`8080`.

## Testing
- `infra/bootstrap/tests/oidc.tftest.hcl` and `infra/envs/dev/tests/topology.tftest.hcl` use `mock_provider` and `command = plan`.
- `scripts/phase3-check.sh` runs both plus `packer validate`. It does not apply.

## Status
Plans only. Green under `terraform test` on 2026-12-16 (Terraform 1.11.4, AWS provider 6.75.0). Not applied. LocalStack apply is still red (`tests/terraform/localstack.sh` exits 1 on purpose).

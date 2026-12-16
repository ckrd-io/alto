# Packer Agent Guide

## Responsibilities
- Minimal Ubuntu 24.04 ARM64 AMIs for validators, indexer/explorer, and monitoring.
- Copy cross-compiled aarch64 binaries, systemd units, cloud-init for swap + EBS mount + SQLite init.
- Support multi-region AMI distribution.

## Notes
- Indexer AMI includes the SQLite-capable indexer. Database file is not baked in; cloud-init mounts the EBS volume and systemd passes `--config` whose `database` path is `/var/lib/alto-indexer/indexer.sqlite`.
- Monitoring AMI includes Prometheus + Grafana, scraping validator and indexer metrics on `9090` and node_exporter on `9100`. Loki/Tempo/Pyroscope only if they fit. Start from `t4g.micro`; move this AMI's instance type to `t4g.small` only after OOM.
- Swap: cloud-init creates a 2 GiB swapfile on every `t4g.micro` image before services start.
- Phase 2 must prove the binary runs on Graviton 2. Upstream `just graviton-binaries` sets `-C target-cpu=neoverse-512tvb` (Graviton 3+). `t4g` is Graviton 2 (`neoverse-n1`). Do not publish an AMI until that check passes.

## Status
Phase 1 produced no Packer templates. Templates start in Phase 3 after confirmation. Phase 2 builds the indexer with `scripts/graviton2.sh` (`neoverse-n1`), not `just graviton-binaries`. Do not publish an AMI from a `neoverse-512tvb` binary.

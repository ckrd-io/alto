# Packer Agent Guide

## Responsibilities
- One Ubuntu 24.04 ARM64 AMI, `alto-dev-node`, not three. User data selects validator, indexer, or monitoring. Official owner `099720109477`, source name `ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-arm64-server-*`, `t4g.micro`, ssh user `ubuntu`.
- Copies both Graviton 2 binaries, `deploy/dashboard.json`, boot scripts, and systemd units. Grafana datasource uid `PBFA97CFB590B2093` matches the dashboard.
- `packer init` installs `github.com/hashicorp/amazon` ~> 1.3. Paths in `alto.pkr.hcl` are relative to `packer/`.

## Notes
- Indexer database is not baked in. `alto-mount.sh` formats `/dev/nvme1n1` (or `xvdf` / `sdf`), label `alto-indexer`, and mounts `/var/lib/alto-indexer`. `alto-config.sh` reads SSM in `us-east-1` and exits if the value is still `pending-phase-4`.
- `alto-boot.sh` enables a 2 GiB swapfile, optionally mounts the volume, writes config, then starts validator, indexer, or monitoring (Prometheus + Grafana + node_exporter).
- Validator unit: `validator --hosts /etc/alto/hosts.yaml --config /etc/alto/config.yaml`. Indexer unit: `indexer --config /etc/alto/config.yaml --hosts /etc/alto/hosts.yaml`.
- Do not `packer build` until compose and LocalStack are green, and not from a `neoverse-512tvb` binary. The binaries this template expects were built with `neoverse-n1`.

## Status
`packer validate` passed on 2026-12-16 (Packer 1.11.2, amazon plugin 1.3.9). No AMI was published.

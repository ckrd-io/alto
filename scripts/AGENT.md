# Scripts Agent Guide

## Responsibilities
- Cross-compile wrappers (official `just`, with an explicit Graviton 2 / `neoverse-n1` CPU target — see packer AGENT.md).
- Wrapper for `deploy generate` producing the 4-peer devnet (1 bootstrapper, stable leader, `standard` cert, start-port 3000 locally, regions `us-east-1,us-east-2,us-west-1,us-west-2` remotely).
- Additive `--indexer-database` on generate (Phase 2) so `indexer.yaml` gains `database:`. Do not fork the key-generation path.
- Upstream pin/sync: `5988e174cee3f675146f251f9ddac1a2970bbfba`.

## Status
- `scripts/graviton2.sh` cross-compiles one cargo package (`PACKAGE`, default `alto-indexer`) for `aarch64-unknown-linux-gnu` with rustc `-C target-cpu=neoverse-n1`. `scripts/zig-cc` is the C compiler and linker (zig 0.15). It drops cc-rs `--target=<rust-triple>`, rewrites `-mcpu=neoverse-n1` to zig's `neoverse_n1`, and drops rustc's `--fix-cortex-a53-843419`.
- On a builder with under 6 GiB free, the script turns release LTO off. The ISA is still `neoverse-n1`. Both the indexer and `PACKAGE=alto-validator` finished that way on 2026-12-16.
- `scripts/devnet-generate.sh` prints the official generate command and refuses to write inside the repo. `ALTO_GENERATE=1` runs it. Remote is the default. `ALTO_GENERATE_MODE=local` uses start-port 3000 and `http://127.0.0.1:8080:4`.
- `scripts/phase3-check.sh` runs bootstrap and dev `terraform test` plus `packer validate`. Without Docker it prints that compose and LocalStack stay red and does not fail for that alone. With Docker it runs both gates and they must pass. It never applies.
- `deploy generate --indexer-database` stays in `deploy/src/main.rs`. 1 GiB thread settings are still a hypothesis. RSS was not measured on Graviton hardware.
- Next harness, when S1 is accepted: `docs/ckrd/container-test-program.md`. CLI containers go through `tools/0mm-containers/bin/0mm-run` after a subrepo pull. Do not add `bin/_run` or a host `bats` from apt. The devnet harness stays in this repo.

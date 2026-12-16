# Scripts Agent Guide

## Responsibilities
- Cross-compile wrappers (official `just`, with an explicit Graviton 2 / `neoverse-n1` CPU target — see packer AGENT.md).
- Wrapper for `deploy generate` producing the 4-peer devnet (1 bootstrapper, stable leader, `standard` cert, start-port 3000 locally, regions `us-east-1,us-east-2,us-west-1,us-west-2` remotely).
- Additive `--indexer-database` on generate (Phase 2) so `indexer.yaml` gains `database:`. Do not fork the key-generation path.
- Upstream pin/sync: `5988e174cee3f675146f251f9ddac1a2970bbfba`.

## Status
- `scripts/graviton2.sh` cross-compiles `alto-indexer` for `aarch64-unknown-linux-gnu` with rustc `-C target-cpu=neoverse-n1`. `scripts/zig-cc` is the C compiler and linker (zig 0.15). It drops cc-rs `--target=<rust-triple>`, rewrites `-mcpu=neoverse-n1` to zig's `neoverse_n1`, and drops rustc's `--fix-cortex-a53-843419` (zig ld rejects it).
- On a builder with under 6 GiB free, the script turns release LTO off. The ISA is still `neoverse-n1`. CI with more RAM can set `CARGO_PROFILE_RELEASE_LTO=true`.
- `deploy generate --indexer-database` is implemented in `deploy/src/main.rs` (not a separate wrapper). Omitted flag does not add `database:` to `indexer.yaml`.
- 1 GiB thread settings are still a hypothesis. RSS was not measured on Graviton hardware in this sandbox.

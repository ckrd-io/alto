# Scripts Agent Guide

## Responsibilities
- Cross-compile wrappers (official `just`, with an explicit Graviton 2 / `neoverse-n1` CPU target — see packer AGENT.md).
- Wrapper for `deploy generate` producing the 4-peer devnet (1 bootstrapper, stable leader, `standard` cert, start-port 3000 locally, regions `us-east-1,us-east-2,us-west-1,us-west-2` remotely).
- Additive `--indexer-database` on generate (Phase 2) so `indexer.yaml` gains `database:`. Do not fork the key-generation path.
- Upstream pin/sync: `5988e174cee3f675146f251f9ddac1a2970bbfba`.

## Status
No scripts yet. Phase 1 locked the generate shape in `docs/phase-1-inspection.md`. Flag values for 1 GiB are a hypothesis until Phase 2 measures RSS.

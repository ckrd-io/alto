# Tests Agent Guide (TDD / BDD)

## TDD
- `.tftest.hcl` covering multi-region USA placement, VPC peering, SG rules (P2P across regions), CloudFront behaviors + ALB path rules for Explorer vs Indexer endpoints, Route53, ACM, IAM OIDC, SSM, EBS for persistence.

## BDD (Gherkin)
- Docker Compose harness with 4 validators (simulated multi-region via network) + persistent indexer (SQLite on volume) + explorer + monitoring.
- Use exact official generate artifacts and cross-compiled binaries.
- Scenarios: consensus advances continuously, finality OK, HTTP 200 on UI and API paths, data survives indexer restart (persistence test).

## Gate
All green before live apply. Verify SQLite schema and restart resilience.

## Phase 1 — test contract (write the failing tests in Phase 2)
- Unit: existing `indexer` in-memory tests stay green without `--database`.
- New unit: sqlite store, temp file. Upload fixture finalization, drop the store, reopen, `GET` body identical. Duplicate view does not emit a second broadcast. Height index is last-insert-wins. Digest `GET /block/<32-byte hex>` returns the raw block; height and `latest` return the encoded finalization.
- Kill test: `SIGKILL` (not SIGTERM) between the two opens.
- Compose BDD (not written yet): 4 validators, start-port 3000, official `deploy generate` artifacts, indexer `--database` on a volume, cross-compiled binaries. Assert height advances, `/health` and `/` are 200, finalization bytes survive a kill, a new WebSocket does not replay pre-kill frames.
- `.tftest.hcl` is Phase 3. No LocalStack apply in Phase 1.

## Status
- Phase 2 unit tests live in `indexer/src/lib.rs` (`sqlite_persists_across_reopen`, `sqlite_open_refuses_a_different_database`, `sqlite_store_failure_is_http_500`). In-memory tests stay. Reopen drops the `rusqlite` connection (the in-process stand-in for SIGKILL; this sandbox has no Docker to kill a container).
- `tests/bdd/run.sh` is the compose gate. It exits 1 when docker is missing and also exits 1 when docker exists but the scenario is unwritten. Do not treat that script as a pass.
- `.tftest.hcl` is still Phase 3. No LocalStack apply.

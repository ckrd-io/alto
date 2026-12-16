# SQLite indexer persistence

Status: implemented on `dev` (Phase 2). In-memory maps remain the default. `--database` / YAML `database:` selects SQLite. Unit reopen test is green. Compose SIGKILL scenario is still red (no Docker in the build sandbox; `tests/bdd/run.sh` exits 1).

## Goal

Replace the process-lifetime `BTreeMap`s in `indexer/src/lib.rs` with a disk store so `GET /finalization/latest`, `GET /block/latest`, and the view/height/digest GETs return the same bytes after `SIGKILL` and restart. Wire format, status codes, idempotent duplicate uploads, and WebSocket behavior stay identical to upstream `5988e174`.

The explorer does not need a schema migration. It already speaks these routes.

## Where it plugs in

Keep `Indexer<C, S>` as the only writer the HTTP layer calls (`submit_*` / `get_*`). Replace `Arc<RwLock<State<C>>>` with a store trait:

```rust
trait IndexerStore {
    fn has_seed(&self, view: u64) -> bool;
    fn insert_seed(&self, view: u64, body: &[u8]) -> bool; // true if new
    fn get_seed(&self, view: Option<u64>) -> Option<Vec<u8>>; // None = latest
    // same shape for notarization and finalization
    fn upsert_block(&self, digest: &[u8; 32], body: &[u8]);
    fn get_block_by_digest(&self, digest: &[u8; 32]) -> Option<Vec<u8>>;
    fn map_height(&self, height: u64, view: u64);
    fn get_finalization_by_height(&self, height: u64) -> Option<Vec<u8>>;
    fn latest_finalization(&self) -> Option<Vec<u8>>;
}
```

`InMemoryStore` keeps today's maps so upstream unit tests stay unchanged. `SqliteStore` is selected when a path is configured. Verification stays in `submit_*` **before** the write, using the existing scheme. The store never checks signatures.

`GET` returns the stored bytes. Do not `decode` + `encode` on the read path. Writers store `value.encode()` after a successful verify (or, for `POST /block`, after a successful decode). That matches today's responses, which call `.encode()`, not the raw request body.

WebSocket: still an in-memory `broadcast` channel, capacity 1024, no replay. A subscriber connected after restart sees only new commits. Persistence tests must not expect a WS backlog.

## Schema `ckrd_indexer` v1

File: one SQLite database. WAL. `synchronous=FULL` so a kill after commit is durable. `busy_timeout=5000`. Single connection behind the same synchronous lock the memory maps use today (handlers already block on `std::sync::RwLock`). No second writer.

```sql
PRAGMA journal_mode=WAL;
PRAGMA synchronous=FULL;
PRAGMA busy_timeout=5000;
PRAGMA foreign_keys=ON;

CREATE TABLE meta (
  key   TEXT PRIMARY KEY,
  value TEXT NOT NULL
);

CREATE TABLE seeds (
  view INTEGER PRIMARY KEY, -- u64, values stay below 2^63
  body BLOB NOT NULL
);

CREATE TABLE notarizations (
  view   INTEGER PRIMARY KEY,
  digest BLOB NOT NULL,     -- 32 bytes, denormalized
  body   BLOB NOT NULL
);

CREATE TABLE finalizations (
  view   INTEGER PRIMARY KEY,
  height INTEGER NOT NULL,
  digest BLOB NOT NULL,
  body   BLOB NOT NULL
);

-- Last insert wins, matching BTreeMap::insert on finalized_height_to_view.
-- Not UNIQUE on finalizations.height: two views may share a height and both remain fetchable by view.
CREATE TABLE height_index (
  height INTEGER PRIMARY KEY,
  view   INTEGER NOT NULL
);

CREATE TABLE blocks (
  digest BLOB PRIMARY KEY,  -- 32 bytes
  body   BLOB NOT NULL
);
```

`meta` keys written at create and checked on open: `schema_version=1`, `identity` (hex), `certificate_mode`, `block_size`, `alto_commit=5988e174cee3f675146f251f9ddac1a2970bbfba`. A mismatch exits non-zero. Do not delete the file automatically. A new network gets a new EBS volume or an explicit wipe.

Writes, matching current early-returns:

- Seed / notarization / finalization: `BEGIN IMMEDIATE`, then `INSERT … ON CONFLICT(view) DO NOTHING`. If `changes()==0`, commit and do **not** broadcast. If the insert happened, upsert the block by digest in that same transaction; for a finalization also `INSERT INTO height_index … ON CONFLICT(height) DO UPDATE SET view=excluded.view`. Commit, then broadcast.
- `POST /block`: `INSERT INTO blocks … ON CONFLICT(digest) DO UPDATE SET body=excluded.body`. No broadcast. Upstream does not verify this route.
- Latest seed / notarization / finalization: `ORDER BY view DESC LIMIT 1`.
- Height: `SELECT body FROM finalizations WHERE view = (SELECT view FROM height_index WHERE height=?)`.
- Digest: `SELECT body FROM blocks WHERE digest=?`. 32-byte key vs 8-byte height is decided before the query, same as `get_block` today (`raw.len() == u64::SIZE` vs `Digest::SIZE`).

`view` / `height` use SQLite `INTEGER`. Document the `2^63` ceiling; this devnet will not reach it.

Crate: `rusqlite` with `bundled` so the Graviton cross image does not need a system libsqlite. Open flags include `SQLITE_OPEN_READ_WRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULL_MUTEX`. Parent directory must exist (cloud-init creates it). The process user is the systemd user (`ubuntu` on the AMI).

## Configuration (additive)

Upstream YAML and CLI keep working. New optional field, ignored by a strict reading only if someone enables `deny_unknown_fields` (they have not):

```yaml
database: /var/lib/alto-indexer/indexer.sqlite
```

CLI: `--database <path>`, conflicts with nothing except being overridden by `--config` when both are present. Config wins, same as identity. Absent database → `InMemoryStore`.

Phase 2 adds an optional `deploy generate` flag `--indexer-database <path>` that writes this key into `indexer.yaml` for both local and remote. Omitted flag → byte-identical YAML to upstream.

Proposed remote path: `/var/lib/alto-indexer/indexer.sqlite` on a dedicated gp3 volume (30 GiB) mounted at `/var/lib/alto-indexer`. Not the root disk and not `/home/ubuntu/data` (that path is the validator directory in generated YAML).

## Retention

Upstream keeps every artifact until the process dies, which OOMs a `t4g.micro`. Restart-safety does not require infinite history. v1 still **defaults to keep-all** (`retain_heights=0`, `retain_views=0`) so a short BDD run cannot be surprised by pruning.

Phase 2 measured empty-payload (`block_size=0`) encodings from the 4-of-4 MinSig fixture, which matches the devnet quorum:

| artifact | encoded bytes |
|---|---|
| seed | 50 |
| notarization | 234 |
| finalization | 234 |
| block | 103 |

One finalized view that also uploaded its seed and notarization is about 621 bytes including the denormalized block row. At 1 view/s that is ~358 MiB over 7 days. 70% of a 30 GiB volume holds about 36 million such views, or ~60 views/s sustained for a week. A 100 ms leader delay is nearer 10 views/s (~3.8 GiB/week), so prune stays off. Phase 3 enables it only if a `t4g.micro` soak exceeds ~60 finalizations/s. Non-empty `block_size` multiplies the block (and the copies inside the certificates).

If that happens, Phase 3 turns on:

- `retain_views` — delete seed and notarization rows with `view < latest_finalized_view - retain_views` (default candidate 20_000)
- `retain_heights` — delete finalization rows not in the newest N heights, then delete `blocks` whose digest is no longer referenced by a remaining notarization or finalization
- never delete the current latest finalization or the height index row that points at it
- prune on a timer, outside the request transaction

Those knobs are columns in `meta`, not a schema change.

## Failure behavior

| Case | Result |
|---|---|
| Duplicate view | `200`, no WS frame, no second row |
| Bad signature | `401`, no row |
| Bad codec | `400`, no row |
| Disk full / sqlite error on insert | `500`, no WS frame. Do not ack `200` if the commit failed |
| DB identity ≠ process identity | process exits before bind |
| Restart | maps are not rebuilt into RAM; queries hit SQLite. RSS stays flat aside from the page cache |

## Restart test (Phase 2 must fail before the store exists)

The BDD scenario, against the cross-compiled indexer plus official `deploy generate` artifacts:

1. Start indexer with `--database` on a Docker volume.
2. Drive consensus until a finalization exists (`GET /finalization/latest` is `200`). Record the body and `GET /block/latest`.
3. `SIGKILL` the process (not a graceful stop).
4. Start the same binary, same identity, same database path.
5. Both GETs return the identical bytes. `GET /health` is `200`.
6. A new WebSocket does not receive the pre-restart artifact.
7. After the next finalization, `/finalization/latest` changes and survives a second kill.

Unit tests can do steps 2–5 with the in-crate fixtures already in `indexer/src/lib.rs` (no Docker). The compose scenario is still required before any `terraform apply`.

## Out of scope

- Changing certificate verification or adding a check to `POST /block`.
- Serving historical WS catch-up.
- A second indexer (HA). One writer, one EBS volume, us-east-1.
- Storing validator freezer/journal data in this database. Validators already persist under `directory`.

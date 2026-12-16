//! SQLite persistence for the indexer. The in-memory maps stay the default.
//!
//! Rows store the codec bytes that `GET` returns. A duplicate view is not a
//! second row and must not be broadcast. The height index is last-insert-wins.

use rusqlite::{params, Connection, OptionalExtension};
use std::{path::Path, sync::Mutex, time::Duration};

pub const ALTO_COMMIT: &str = "5988e174cee3f675146f251f9ddac1a2970bbfba";

const SCHEMA: &str = r#"
CREATE TABLE IF NOT EXISTS meta (
  key   TEXT PRIMARY KEY,
  value TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS seeds (
  view INTEGER PRIMARY KEY,
  body BLOB NOT NULL
);
CREATE TABLE IF NOT EXISTS notarizations (
  view   INTEGER PRIMARY KEY,
  digest BLOB NOT NULL,
  body   BLOB NOT NULL
);
CREATE TABLE IF NOT EXISTS finalizations (
  view   INTEGER PRIMARY KEY,
  height INTEGER NOT NULL,
  digest BLOB NOT NULL,
  body   BLOB NOT NULL
);
CREATE TABLE IF NOT EXISTS height_index (
  height INTEGER PRIMARY KEY,
  view   INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS blocks (
  digest BLOB PRIMARY KEY,
  body   BLOB NOT NULL
);
"#;

#[derive(Debug)]
pub enum SubmitError {
    Unauthorized,
    Store(String),
}

impl std::fmt::Display for SubmitError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::Unauthorized => f.write_str("unauthorized"),
            Self::Store(message) => f.write_str(message),
        }
    }
}

impl std::error::Error for SubmitError {}

pub struct SqliteStore {
    conn: Mutex<Connection>,
}

impl SqliteStore {
    pub fn open(
        path: &Path,
        identity: &str,
        certificate_mode: &str,
        block_size: Option<u32>,
    ) -> Result<Self, SubmitError> {
        if let Some(parent) = path.parent() {
            if !parent.as_os_str().is_empty() && !parent.exists() {
                return Err(SubmitError::Store(format!(
                    "database directory does not exist: {}",
                    parent.display()
                )));
            }
        }
        let conn = Connection::open(path).map_err(store)?;
        conn.pragma_update(None, "journal_mode", "WAL")
            .map_err(store)?;
        conn.pragma_update(None, "synchronous", "FULL")
            .map_err(store)?;
        conn.pragma_update(None, "foreign_keys", "ON")
            .map_err(store)?;
        conn.busy_timeout(Duration::from_millis(5000))
            .map_err(store)?;
        conn.execute_batch(SCHEMA).map_err(store)?;
        ensure_meta(&conn, identity, certificate_mode, block_size)?;
        Ok(Self {
            conn: Mutex::new(conn),
        })
    }

    pub fn seed_exists(&self, view: u64) -> Result<bool, SubmitError> {
        let view = view_key(view)?;
        let conn = self.lock()?;
        let hit: Option<i64> = conn
            .query_row("SELECT 1 FROM seeds WHERE view=?1", [view], |row| {
                row.get(0)
            })
            .optional()
            .map_err(store)?;
        Ok(hit.is_some())
    }

    pub fn insert_seed(&self, view: u64, body: &[u8]) -> Result<bool, SubmitError> {
        let view = view_key(view)?;
        let conn = self.lock()?;
        tx(&conn, |conn| {
            let n = conn.execute(
                "INSERT INTO seeds(view, body) VALUES(?1, ?2) ON CONFLICT(view) DO NOTHING",
                params![view, body],
            )?;
            Ok(n == 1)
        })
    }

    pub fn get_seed(&self, view: Option<u64>) -> Result<Option<Vec<u8>>, SubmitError> {
        let conn = self.lock()?;
        let body = match view {
            None => conn
                .query_row(
                    "SELECT body FROM seeds ORDER BY view DESC LIMIT 1",
                    [],
                    |row| row.get(0),
                )
                .optional()
                .map_err(store)?,
            Some(view) => {
                let view = view_key(view)?;
                conn.query_row("SELECT body FROM seeds WHERE view=?1", [view], |row| {
                    row.get(0)
                })
                .optional()
                .map_err(store)?
            }
        };
        Ok(body)
    }

    pub fn notarization_exists(&self, view: u64) -> Result<bool, SubmitError> {
        let view = view_key(view)?;
        let conn = self.lock()?;
        let hit: Option<i64> = conn
            .query_row("SELECT 1 FROM notarizations WHERE view=?1", [view], |row| {
                row.get(0)
            })
            .optional()
            .map_err(store)?;
        Ok(hit.is_some())
    }

    pub fn insert_notarization(
        &self,
        view: u64,
        digest: &[u8],
        body: &[u8],
        block: &[u8],
    ) -> Result<bool, SubmitError> {
        let view = view_key(view)?;
        let conn = self.lock()?;
        tx(&conn, |conn| {
            let n = conn.execute(
                "INSERT INTO notarizations(view, digest, body) VALUES(?1, ?2, ?3)
                 ON CONFLICT(view) DO NOTHING",
                params![view, digest, body],
            )?;
            if n == 1 {
                upsert_block(conn, digest, block)?;
            }
            Ok(n == 1)
        })
    }

    pub fn get_notarization(&self, view: Option<u64>) -> Result<Option<Vec<u8>>, SubmitError> {
        let conn = self.lock()?;
        let body = match view {
            None => conn
                .query_row(
                    "SELECT body FROM notarizations ORDER BY view DESC LIMIT 1",
                    [],
                    |row| row.get(0),
                )
                .optional()
                .map_err(store)?,
            Some(view) => {
                let view = view_key(view)?;
                conn.query_row(
                    "SELECT body FROM notarizations WHERE view=?1",
                    [view],
                    |row| row.get(0),
                )
                .optional()
                .map_err(store)?
            }
        };
        Ok(body)
    }

    pub fn finalization_exists(&self, view: u64) -> Result<bool, SubmitError> {
        let view = view_key(view)?;
        let conn = self.lock()?;
        let hit: Option<i64> = conn
            .query_row("SELECT 1 FROM finalizations WHERE view=?1", [view], |row| {
                row.get(0)
            })
            .optional()
            .map_err(store)?;
        Ok(hit.is_some())
    }

    pub fn insert_finalization(
        &self,
        view: u64,
        height: u64,
        digest: &[u8],
        body: &[u8],
        block: &[u8],
    ) -> Result<bool, SubmitError> {
        let view = view_key(view)?;
        let height = view_key(height)?;
        let conn = self.lock()?;
        tx(&conn, |conn| {
            let n = conn.execute(
                "INSERT INTO finalizations(view, height, digest, body) VALUES(?1, ?2, ?3, ?4)
                 ON CONFLICT(view) DO NOTHING",
                params![view, height, digest, body],
            )?;
            if n == 1 {
                conn.execute(
                    "INSERT INTO height_index(height, view) VALUES(?1, ?2)
                     ON CONFLICT(height) DO UPDATE SET view=excluded.view",
                    params![height, view],
                )?;
                upsert_block(conn, digest, block)?;
            }
            Ok(n == 1)
        })
    }

    pub fn get_finalization(&self, view: Option<u64>) -> Result<Option<Vec<u8>>, SubmitError> {
        let conn = self.lock()?;
        let body = match view {
            None => conn
                .query_row(
                    "SELECT body FROM finalizations ORDER BY view DESC LIMIT 1",
                    [],
                    |row| row.get(0),
                )
                .optional()
                .map_err(store)?,
            Some(view) => {
                let view = view_key(view)?;
                conn.query_row(
                    "SELECT body FROM finalizations WHERE view=?1",
                    [view],
                    |row| row.get(0),
                )
                .optional()
                .map_err(store)?
            }
        };
        Ok(body)
    }

    pub fn get_finalization_by_height(&self, height: u64) -> Result<Option<Vec<u8>>, SubmitError> {
        let height = view_key(height)?;
        let conn = self.lock()?;
        let body = conn
            .query_row(
                "SELECT f.body FROM height_index AS h
                 JOIN finalizations AS f ON f.view = h.view
                 WHERE h.height=?1",
                [height],
                |row| row.get(0),
            )
            .optional()
            .map_err(store)?;
        Ok(body)
    }

    pub fn upsert_block(&self, digest: &[u8], body: &[u8]) -> Result<(), SubmitError> {
        let conn = self.lock()?;
        tx(&conn, |conn| {
            upsert_block(conn, digest, body)?;
            Ok(())
        })
    }

    pub fn get_block(&self, digest: &[u8]) -> Result<Option<Vec<u8>>, SubmitError> {
        let conn = self.lock()?;
        let body = conn
            .query_row("SELECT body FROM blocks WHERE digest=?1", [digest], |row| {
                row.get(0)
            })
            .optional()
            .map_err(store)?;
        Ok(body)
    }

    fn lock(&self) -> Result<std::sync::MutexGuard<'_, Connection>, SubmitError> {
        self.conn
            .lock()
            .map_err(|_| SubmitError::Store("sqlite lock poisoned".to_string()))
    }
}

fn upsert_block(conn: &Connection, digest: &[u8], body: &[u8]) -> Result<(), rusqlite::Error> {
    conn.execute(
        "INSERT INTO blocks(digest, body) VALUES(?1, ?2)
         ON CONFLICT(digest) DO UPDATE SET body=excluded.body",
        params![digest, body],
    )?;
    Ok(())
}

fn tx<T>(
    conn: &Connection,
    body: impl FnOnce(&Connection) -> Result<T, rusqlite::Error>,
) -> Result<T, SubmitError> {
    conn.execute_batch("BEGIN IMMEDIATE").map_err(store)?;
    match body(conn) {
        Ok(value) => {
            conn.execute_batch("COMMIT").map_err(store)?;
            Ok(value)
        }
        Err(err) => {
            let _ = conn.execute_batch("ROLLBACK");
            Err(store(err))
        }
    }
}

fn ensure_meta(
    conn: &Connection,
    identity: &str,
    certificate_mode: &str,
    block_size: Option<u32>,
) -> Result<(), SubmitError> {
    let block_size = match block_size {
        Some(size) => size.to_string(),
        None => "unset".to_string(),
    };
    let existing: Option<String> = conn
        .query_row("SELECT value FROM meta WHERE key='identity'", [], |row| {
            row.get(0)
        })
        .optional()
        .map_err(store)?;
    if existing.is_none() {
        let pairs = [
            ("schema_version", "1"),
            ("identity", identity),
            ("certificate_mode", certificate_mode),
            ("block_size", block_size.as_str()),
            ("alto_commit", ALTO_COMMIT),
        ];
        for (key, value) in pairs {
            conn.execute(
                "INSERT INTO meta(key, value) VALUES(?1, ?2)",
                params![key, value],
            )
            .map_err(store)?;
        }
        return Ok(());
    }
    let mut mismatch = Vec::new();
    for (key, want) in [
        ("schema_version", "1"),
        ("identity", identity),
        ("certificate_mode", certificate_mode),
        ("block_size", block_size.as_str()),
        ("alto_commit", ALTO_COMMIT),
    ] {
        let got: String = conn
            .query_row("SELECT value FROM meta WHERE key=?1", [key], |row| {
                row.get(0)
            })
            .map_err(store)?;
        if got != want {
            mismatch.push(format!("{key}: database has {got}, process has {want}"));
        }
    }
    if mismatch.is_empty() {
        return Ok(());
    }
    Err(SubmitError::Store(format!(
        "refusing to open indexer database: {}",
        mismatch.join("; ")
    )))
}

fn view_key(view: u64) -> Result<i64, SubmitError> {
    i64::try_from(view)
        .map_err(|_| SubmitError::Store(format!("view {view} does not fit in a sqlite integer")))
}

fn store(err: rusqlite::Error) -> SubmitError {
    SubmitError::Store(err.to_string())
}

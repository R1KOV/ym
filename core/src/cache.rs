use crate::error::CoreError;
use crate::models::{Playlist, Track};
use rusqlite::{params, Connection, OptionalExtension};
use std::sync::{Arc, Mutex};
use std::time::{SystemTime, UNIX_EPOCH};

/// SQLite-backed metadata cache. Only metadata is stored here; audio blobs are
/// owned by the app container.
#[derive(Clone, uniffi::Object)]
pub struct Cache {
    conn: Arc<Mutex<Connection>>,
    path: String,
    budget_bytes: u64,
}

fn now() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0)
}

impl Cache {
    pub fn open(path: &str, budget_bytes: u64) -> Result<Self, CoreError> {
        if let Some(parent) = std::path::Path::new(path).parent() {
            std::fs::create_dir_all(parent).map_err(CoreError::storage)?;
        }
        let conn = Connection::open(path)?;
        conn.execute_batch("PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL;")?;
        conn.execute_batch(
            r#"
            CREATE TABLE IF NOT EXISTS tracks (
                key TEXT PRIMARY KEY,
                source TEXT NOT NULL,
                payload TEXT NOT NULL,
                updated INTEGER NOT NULL
            );
            CREATE INDEX IF NOT EXISTS tracks_updated ON tracks(updated);
            CREATE TABLE IF NOT EXISTS playlists (
                key TEXT PRIMARY KEY,
                payload TEXT NOT NULL,
                updated INTEGER NOT NULL
            );
            CREATE TABLE IF NOT EXISTS searches (
                query TEXT PRIMARY KEY,
                payload TEXT NOT NULL,
                updated INTEGER NOT NULL
            );
            "#,
        )?;
        Ok(Self {
            conn: Arc::new(Mutex::new(conn)),
            path: path.to_string(),
            budget_bytes,
        })
    }

    fn lock(&self) -> Result<std::sync::MutexGuard<'_, Connection>, CoreError> {
        self.conn
            .lock()
            .map_err(|_| CoreError::storage("cache mutex poisoned"))
    }

    pub fn put_tracks(&self, tracks: &[Track]) -> Result<(), CoreError> {
        let mut conn = self.lock()?;
        let tx = conn.transaction()?;
        let ts = now();
        for track in tracks {
            tx.execute(
                "INSERT OR REPLACE INTO tracks (key, source, payload, updated) VALUES (?1, ?2, ?3, ?4)",
                params![
                    track.cache_key(),
                    track.source.as_str(),
                    serde_json::to_string(track)?,
                    ts
                ],
            )?;
        }
        tx.commit()?;
        drop(conn);
        self.evict_if_needed();
        Ok(())
    }

    pub fn get_track(&self, source: &str, id: &str) -> Result<Option<Track>, CoreError> {
        let conn = self.lock()?;
        let payload: Option<String> = conn
            .query_row(
                "SELECT payload FROM tracks WHERE key = ?1",
                params![format!("{source}:{id}")],
                |row| row.get(0),
            )
            .optional()?;
        match payload {
            Some(json) => Ok(serde_json::from_str(&json).ok()),
            None => Ok(None),
        }
    }

    pub fn put_playlists(&self, playlists: &[Playlist]) -> Result<(), CoreError> {
        let mut conn = self.lock()?;
        let tx = conn.transaction()?;
        let ts = now();
        for playlist in playlists {
            tx.execute(
                "INSERT OR REPLACE INTO playlists (key, payload, updated) VALUES (?1, ?2, ?3)",
                params![
                    format!("{}:{}", playlist.source.as_str(), playlist.id),
                    serde_json::to_string(playlist)?,
                    ts
                ],
            )?;
        }
        tx.commit()?;
        Ok(())
    }

    /// Case-insensitive local lookup over previously seen metadata.
    pub fn search_tracks(&self, query: &str, limit: u32) -> Result<Vec<Track>, CoreError> {
        let needle = format!("%{}%", query.to_lowercase());
        let conn = self.lock()?;
        let mut stmt = conn.prepare(
            "SELECT payload FROM tracks WHERE lower(payload) LIKE ?1 ORDER BY updated DESC LIMIT ?2",
        )?;
        let rows = stmt.query_map(params![needle, limit], |row| row.get::<_, String>(0))?;
        let mut out = Vec::new();
        for row in rows {
            if let Ok(track) = serde_json::from_str::<Track>(&row?) {
                out.push(track);
            }
        }
        Ok(out)
    }

    pub fn put_search(&self, query: &str, page: &serde_json::Value) -> Result<(), CoreError> {
        let conn = self.lock()?;
        conn.execute(
            "INSERT OR REPLACE INTO searches (query, payload, updated) VALUES (?1, ?2, ?3)",
            params![query.to_lowercase(), page.to_string(), now()],
        )?;
        Ok(())
    }

    pub fn get_search(
        &self,
        query: &str,
        ttl_secs: u64,
    ) -> Result<Option<serde_json::Value>, CoreError> {
        let conn = self.lock()?;
        let row: Option<(String, i64)> = conn
            .query_row(
                "SELECT payload, updated FROM searches WHERE query = ?1",
                params![query.to_lowercase()],
                |row| Ok((row.get(0)?, row.get(1)?)),
            )
            .optional()?;
        match row {
            Some((payload, updated)) if now() - updated <= ttl_secs as i64 => {
                Ok(serde_json::from_str(&payload).ok())
            }
            _ => Ok(None),
        }
    }

    pub fn track_count(&self) -> u64 {
        self.lock()
            .ok()
            .and_then(|conn| {
                conn.query_row("SELECT COUNT(*) FROM tracks", [], |row| row.get::<_, i64>(0))
                    .ok()
            })
            .unwrap_or(0) as u64
    }

    pub fn byte_size(&self) -> u64 {
        std::fs::metadata(&self.path).map(|m| m.len()).unwrap_or(0)
    }

    fn evict_if_needed(&self) {
        if self.byte_size() <= self.budget_bytes {
            return;
        }
        if let Ok(conn) = self.lock() {
            let _ = conn.execute(
                "DELETE FROM tracks WHERE key IN (SELECT key FROM tracks ORDER BY updated ASC LIMIT 200)",
                [],
            );
            let _ = conn.execute_batch("PRAGMA wal_checkpoint(TRUNCATE);");
        }
    }

    pub fn clear(&self) -> Result<(), CoreError> {
        let conn = self.lock()?;
        conn.execute_batch(
            "DELETE FROM tracks; DELETE FROM playlists; DELETE FROM searches; VACUUM;",
        )?;
        Ok(())
    }
}

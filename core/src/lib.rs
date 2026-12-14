#![allow(clippy::too_many_arguments)]

uniffi::setup_scaffolding!();

mod cache;
mod error;
mod http;
mod models;
mod search;
mod settings;
mod yandex;

use cache::Cache;
use error::CoreError;
use models::{
    Account, DownloadResult, Playlist, SearchPage, SourceKind, Track, CoreStatus,
};
use search::GitHub;
use settings::{Settings, ProxyKind};
use std::collections::HashSet;
use std::sync::{Arc, RwLock};
use yandex::Yandex;

/// Main FFI object. One instance lives for the whole app session.
#[derive(uniffi::Object)]
pub struct LiquidCore {
    settings: RwLock<Settings>,
    http: RwLock<reqwest::Client>,
    cache: Arc<Cache>,
}

#[uniffi::export(async_runtime = "tokio")]
impl LiquidCore {
    #[uniffi::constructor]
    pub fn new(settings: Settings, cache_dir: String) -> Result<Arc<Self>, CoreError> {
        settings.validate()?;
        let client = http::client(&settings)?;
        let cache = Cache::open(
            &format!("{cache_dir}/metadata-v1.sqlite"),
            settings.cache_budget_bytes,
        )?;
        Ok(Arc::new(Self {
            settings: RwLock::new(settings),
            http: RwLock::new(client),
            cache: Arc::new(cache),
        }))
    }

    pub fn version(&self) -> String {
        env!("CARGO_PKG_VERSION").to_string()
    }

    pub fn update_settings(&self, settings: Settings) -> Result<(), CoreError> {
        settings.validate()?;
        let client = http::client(&settings)?;
        *self
            .http
            .write()
            .map_err(|_| CoreError::settings("http lock poisoned"))? = client;
        *self
            .settings
            .write()
            .map_err(|_| CoreError::settings("settings lock poisoned"))? = settings;
        Ok(())
    }

    pub fn status(&self) -> CoreStatus {
        let settings = self.settings.read().map(|s| s.clone()).unwrap_or_default();
        CoreStatus {
            yandex_bound: settings
                .yandex_token
                .as_deref()
                .map(|t| !t.trim().is_empty())
                .unwrap_or(false),
            github_token_present: settings
                .github_token
                .as_deref()
                .map(|t| !t.trim().is_empty())
                .unwrap_or(false),
            proxy_kind: match settings.proxy.as_ref().map(|p| p.kind) {
                Some(ProxyKind::Http) => "http".into(),
                Some(ProxyKind::Socks5) => "socks5".into(),
                _ => "off".into(),
            },
            cached_tracks: self.cache.track_count(),
            cache_bytes: self.cache.byte_size(),
        }
    }

    /// Validates and persists a Yandex Music OAuth token.
    pub async fn yandex_login(&self, token: String) -> Result<Account, CoreError> {
        let http_client = self.client()?;
        let account = Yandex::new(http_client, token.clone()).account().await?;
        {
            let mut settings = self
                .settings
                .write()
                .map_err(|_| CoreError::settings("settings lock poisoned"))?;
            settings.yandex_token = Some(token);
            settings.yandex_uid = Some(account.uid);
        }
        Ok(account)
    }

    pub fn yandex_logout(&self) -> Result<(), CoreError> {
        let mut settings = self
            .settings
            .write()
            .map_err(|_| CoreError::settings("settings lock poisoned"))?;
        settings.yandex_token = None;
        settings.yandex_uid = None;
        Ok(())
    }

    pub async fn yandex_account(&self) -> Result<Account, CoreError> {
        let settings = self.clone_settings()?;
        let yandex = Yandex::new(self.client()?, settings.token()?.to_string());
        yandex.account().await
    }

    pub async fn playlist_tracks(&self, id: String) -> Result<Vec<Track>, CoreError> {
        let settings = self.clone_settings()?;
        let yandex = Yandex::new(self.client()?, settings.token()?.to_string());
        let tracks = yandex.playlist(&id).await?;
        self.cache.put_tracks(&tracks)?;
        Ok(tracks)
    }

    /// Federated search: local cache, then vendor API (if bound) and open
    /// GitHub catalogs. A failing source never fails the whole request.
    pub async fn search(
        &self,
        query: String,
        limit: u32,
        source: String,
    ) -> Result<SearchPage, CoreError> {
        let trimmed = query.trim().to_string();
        if trimmed.is_empty() {
            return Ok(SearchPage {
                query: trimmed,
                tracks: Vec::new(),
                playlists: Vec::new(),
                open_sources: Vec::new(),
                from_cache: false,
                partial_failure: None,
            });
        }

        let settings = self.clone_settings()?;
        let limit = limit.clamp(1, 100);
        let mut seen: HashSet<String> = HashSet::new();
        let mut tracks: Vec<Track> = Vec::new();
        let mut playlists: Vec<Playlist> = Vec::new();
        let mut open_sources: Vec<String> = Vec::new();
        let mut failure: Option<String> = None;

        for track in self.cache.search_tracks(&trimmed, limit)? {
            if seen.insert(track.cache_key()) {
                tracks.push(track);
            }
        }
        let from_cache = !tracks.is_empty();

        if settings.yandex_token.is_some() && source != "open" {
            let yandex = Yandex::new(self.client()?, settings.token()?.to_string());
            match yandex.search_tracks(&trimmed, limit).await {
                Ok(found) => {
                    for track in found {
                        if tracks.len() < limit as usize && seen.insert(track.cache_key()) {
                            tracks.push(track);
                        }
                    }
                }
                Err(error) => {
                    failure = Some(format!("yandex: {error}"));
                }
            }
            if let Ok(found) = yandex.search_playlists(&trimmed, 10).await {
                playlists.extend(found);
            }
        }

        let mut open_tracks = Vec::new();
        let mut sources = Vec::new();
        let mut open_error = None;
        if source != "yandex" {
            let github = GitHub::new(self.client()?, settings.github_token.clone());
            (open_tracks, sources, open_error) = github.search(&trimmed, limit).await;
        }
        open_sources = sources;
        if let Some(error) = open_error {
            failure = Some(match failure {
                Some(prev) => format!("{prev}; open: {error}"),
                None => format!("open: {error}"),
            });
        }
        for track in open_tracks {
            if tracks.len() < limit as usize && seen.insert(track.cache_key()) {
                tracks.push(track);
            }
        }

        self.cache.put_tracks(&tracks)?;
        self.cache.put_playlists(&playlists)?;

        Ok(SearchPage {
            query: trimmed,
            tracks,
            playlists,
            open_sources,
            from_cache,
            partial_failure: failure,
        })
    }

    pub fn cached_search(&self, query: String, limit: u32) -> Result<Vec<Track>, CoreError> {
        self.cache.search_tracks(query.trim(), limit)
    }

    /// Resolves the final playable url for a track.
    pub async fn resolve_stream(&self, track: Track) -> Result<String, CoreError> {
        if let Some(url) = track.stream_url.clone().filter(|u| u.starts_with("http")) {
            return Ok(url);
        }
        if track.source == SourceKind::Yandex {
            let settings = self.clone_settings()?;
            let yandex = Yandex::new(self.client()?, settings.token()?.to_string());
            return yandex.stream_url(&track.id).await;
        }
        Err(CoreError::NotFound {
            message: format!("no stream for {}", track.id),
        })
    }

    pub async fn lyrics(&self, track_id: String) -> Result<Option<String>, CoreError> {
        let settings = self.clone_settings()?;
        let yandex = Yandex::new(self.client()?, settings.token()?.to_string());
        yandex.lyrics(&track_id).await
    }

    /// Tracks of "Моя волна".
    pub async fn wave_tracks(&self) -> Result<Vec<Track>, CoreError> {
        let yandex = self.yandex_client()?;
        let tracks = yandex.rotor_tracks("user:onyourwave").await?;
        self.cache.put_tracks(&tracks)?;
        Ok(tracks)
    }

    /// Rotor feedback, e.g. `track_finished`, `track_skipped`, `track_disliked`.
    pub async fn wave_feedback(
        &self,
        station: String,
        track_id: String,
        kind: String,
    ) -> Result<(), CoreError> {
        self.yandex_client()?
            .rotor_feedback(&station, &track_id, &kind)
            .await
    }

    pub async fn liked_tracks(&self) -> Result<Vec<Track>, CoreError> {
        let uid = self.ensure_uid().await?;
        let tracks = self.yandex_client()?.liked_tracks(uid).await?;
        self.cache.put_tracks(&tracks)?;
        Ok(tracks)
    }

    pub async fn like_track(&self, track_id: String, liked: bool) -> Result<(), CoreError> {
        let uid = self.ensure_uid().await?;
        self.yandex_client()?.like(uid, &track_id, liked).await
    }

    /// Dislike goes through rotor feedback so the wave learns from it.
    pub async fn dislike_track(&self, track_id: String) -> Result<(), CoreError> {
        self.wave_feedback(
            "user:onyourwave".to_string(),
            track_id,
            "track_disliked".to_string(),
        )
        .await
    }

    pub async fn user_playlists(&self) -> Result<Vec<Playlist>, CoreError> {
        let uid = self.ensure_uid().await?;
        let playlists = self.yandex_client()?.user_playlists(uid).await?;
        self.cache.put_playlists(&playlists)?;
        Ok(playlists)
    }

    pub async fn daily_picks(&self) -> Result<Vec<Playlist>, CoreError> {
        let uid = self.ensure_uid().await?;
        self.yandex_client()?.daily_picks(uid).await
    }

    /// Resolves and streams a track into `directory`, returning the local file.
    pub async fn download_track(
        &self,
        track: Track,
        directory: String,
    ) -> Result<DownloadResult, CoreError> {
        let url = self.resolve_stream(track.clone()).await?;
        let name = format!(
            "{} - {}.mp3",
            track.artists.first().cloned().unwrap_or_else(|| "Unknown".into()),
            track.title
        );
        let file = format!("{directory}/{}", sanitize(&name));
        http::download(&self.client()?, &url, &file).await
    }

    pub async fn download_url(
        &self,
        url: String,
        destination: String,
    ) -> Result<DownloadResult, CoreError> {
        http::download(&self.client()?, &url, &destination).await
    }

    pub fn clear_cache(&self) -> Result<(), CoreError> {
        self.cache.clear()
    }

    pub fn cache_size(&self) -> u64 {
        self.cache.byte_size()
    }
}

#[uniffi::export]
impl LiquidCore {
    pub fn ping(&self) -> String {
        "pong".into()
    }
}

impl LiquidCore {
    fn client(&self) -> Result<reqwest::Client, CoreError> {
        self.http
            .read()
            .map(|c| c.clone())
            .map_err(|_| CoreError::settings("http lock poisoned"))
    }

    fn clone_settings(&self) -> Result<Settings, CoreError> {
        self.settings
            .read()
            .map(|s| s.clone())
            .map_err(|_| CoreError::settings("settings lock poisoned"))
    }

    fn yandex_client(&self) -> Result<Yandex, CoreError> {
        let settings = self.clone_settings()?;
        Ok(Yandex::new(self.client()?, settings.token()?.to_string()))
    }

    async fn ensure_uid(&self) -> Result<u64, CoreError> {
        if let Some(uid) = self.clone_settings()?.yandex_uid {
            return Ok(uid);
        }
        let account = self.yandex_account().await?;
        if let Ok(mut settings) = self.settings.write() {
            settings.yandex_uid = Some(account.uid);
        }
        Ok(account.uid)
    }
}

fn sanitize(name: &str) -> String {
    let cleaned: String = name
        .chars()
        .map(|c| match c {
            '/' | '\\' | ':' | '*' | '?' | '"' | '<' | '>' | '|' => '_',
            c => c,
        })
        .collect();
    let trimmed = cleaned.trim().trim_matches('.').to_string();
    let capped: String = trimmed.chars().take(120).collect();
    if capped.is_empty() {
        "track.mp3".into()
    } else {
        capped
    }
}

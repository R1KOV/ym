use serde::{Deserialize, Serialize};

/// Where a track came from. Open catalogs are never proxied through a vendor.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, uniffi::Enum)]
pub enum SourceKind {
    Yandex,
    OpenCatalog,
    Local,
}

impl SourceKind {
    pub fn as_str(&self) -> &'static str {
        match self {
            Self::Yandex => "yandex",
            Self::OpenCatalog => "open",
            Self::Local => "local",
        }
    }

    pub fn from_str(value: &str) -> Self {
        match value {
            "yandex" => Self::Yandex,
            "local" => Self::Local,
            _ => Self::OpenCatalog,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, uniffi::Record)]
pub struct Track {
    pub id: String,
    pub title: String,
    pub artists: Vec<String>,
    pub album: Option<String>,
    pub duration_ms: u64,
    pub artwork_url: Option<String>,
    pub source: SourceKind,
    /// Direct, short-lived stream url when the source already resolved one.
    pub stream_url: Option<String>,
    pub available: bool,
}

impl Track {
    pub fn cache_key(&self) -> String {
        format!("{}:{}", self.source.as_str(), self.id)
    }

    pub fn search_blob(&self) -> String {
        format!(
            "{} {} {}",
            self.title,
            self.artists.join(" "),
            self.album.clone().unwrap_or_default()
        )
        .to_lowercase()
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, uniffi::Record)]
pub struct Playlist {
    pub id: String,
    pub title: String,
    pub description: Option<String>,
    pub artwork_url: Option<String>,
    pub track_count: u32,
    pub source: SourceKind,
    pub owner: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, uniffi::Record)]
pub struct Album {
    pub id: String,
    pub title: String,
    pub artists: Vec<String>,
    pub year: Option<u32>,
    pub artwork_url: Option<String>,
    pub track_count: u32,
    pub source: SourceKind,
}

#[derive(Debug, Clone, Serialize, Deserialize, uniffi::Record)]
pub struct Account {
    pub uid: u64,
    pub login: String,
    pub display_name: Option<String>,
    pub has_plus: bool,
}

#[derive(Debug, Clone, uniffi::Record)]
pub struct SearchPage {
    pub query: String,
    pub tracks: Vec<Track>,
    pub playlists: Vec<Playlist>,
    pub open_sources: Vec<String>,
    pub from_cache: bool,
    pub partial_failure: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CatalogManifest {
    pub name: String,
    pub updated_at: Option<String>,
    #[serde(default)]
    pub tracks: Vec<ManifestTrack>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ManifestTrack {
    pub title: String,
    #[serde(default)]
    pub artists: Vec<String>,
    pub album: Option<String>,
    #[serde(default)]
    pub duration_ms: u64,
    pub artwork_url: Option<String>,
    pub stream_url: Option<String>,
    pub id: Option<String>,
}

#[derive(Debug, Clone, uniffi::Record)]
pub struct CoreStatus {
    pub yandex_bound: bool,
    pub github_token_present: bool,
    pub proxy_kind: String,
    pub cached_tracks: u64,
    pub cache_bytes: u64,
}

#[derive(Debug, Clone, uniffi::Record)]
pub struct DownloadResult {
    pub path: String,
    pub bytes: u64,
    pub content_type: Option<String>,
}

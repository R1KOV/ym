use crate::error::CoreError;
use crate::http;
use crate::models::{CatalogManifest, ManifestTrack, SourceKind, Track};
use serde_json::Value;
use std::collections::HashSet;

const GITHUB_API: &str = "https://api.github.com";
const RAW: &str = "https://raw.githubusercontent.com";
const MAX_REPOS: usize = 6;
const MAX_TRACKS: usize = 80;
const MANIFEST_CANDIDATES: [&str; 5] = [
    "catalog.json",
    "catalog/tracks.json",
    "data/catalog.json",
    "tracks.json",
    "index.json",
];

/// Discovery over public GitHub-hosted catalogs.
///
/// Two modes:
/// * with a token: GitHub code search for `catalog.json` manifests;
/// * without: repository search, then probing conventional manifest paths.
///
/// Only public raw files are read, so results are not tied to any vendor
/// account and survive regional restrictions (optionally through the proxy).
pub struct GitHub {
    http: reqwest::Client,
    token: Option<String>,
}

struct Candidate {
    repo: String,
    path: String,
}

impl GitHub {
    pub fn new(http: reqwest::Client, token: Option<String>) -> Self {
        Self {
            http,
            token: token.filter(|t| !t.trim().is_empty()),
        }
    }

    async fn api(&self, path: &str) -> Result<Value, CoreError> {
        let url = format!("{GITHUB_API}{path}");
        let mut request = self
            .http
            .get(&url)
            .header(reqwest::header::ACCEPT, "application/vnd.github+json")
            .header("X-GitHub-Api-Version", "2022-11-28");
        if let Some(token) = &self.token {
            request = request.bearer_auth(token);
        }
        let response = request.send().await?;
        let status = response.status();
        let body = response.text().await?;
        if status.is_success() {
            Ok(serde_json::from_str(&body)?)
        } else if status.as_u16() == 403 || status.as_u16() == 429 {
            Err(CoreError::Network {
                message: "GitHub rate limit reached".into(),
            })
        } else {
            Err(CoreError::Network {
                message: format!("GitHub HTTP {status}"),
            })
        }
    }

    async fn candidates(&self, query: &str) -> Result<Vec<Candidate>, CoreError> {
        let words = query
            .split_whitespace()
            .take(3)
            .collect::<Vec<_>>()
            .join("+");

        if self.token.is_some() {
            let value = self
                .api(&format!(
                    "/search/code?q=filename%3Acatalog.json+{words}&per_page={MAX_REPOS}"
                ))
                .await?;
            let items = value
                .get("items")
                .and_then(Value::as_array)
                .cloned()
                .unwrap_or_default();
            let found: Vec<Candidate> = items
                .iter()
                .filter_map(|item| {
                    Some(Candidate {
                        repo: item.pointer("/repository/full_name")?.as_str()?.to_string(),
                        path: item.get("path")?.as_str()?.to_string(),
                    })
                })
                .collect();
            if !found.is_empty() {
                return Ok(found);
            }
        }

        let value = self
            .api(&format!(
                "/search/repositories?q={words}+music+catalog&sort=stars&order=desc&per_page={MAX_REPOS}"
            ))
            .await?;
        let repos = value
            .get("items")
            .and_then(Value::as_array)
            .cloned()
            .unwrap_or_default();
        let mut out = Vec::new();
        for repo in repos {
            if let Some(full_name) = repo.get("full_name").and_then(Value::as_str) {
                for path in MANIFEST_CANDIDATES {
                    out.push(Candidate {
                        repo: full_name.to_string(),
                        path: path.to_string(),
                    });
                }
            }
        }
        Ok(out)
    }

    async fn fetch_manifest(&self, candidate: &Candidate) -> Option<CatalogManifest> {
        let url = format!("{RAW}/{}/HEAD/{}", candidate.repo, candidate.path);
        let text = http::get_text(&self.http, &url, None).await.ok()?;
        if text.len() > 8 * 1024 * 1024 {
            return None;
        }
        if let Ok(manifest) = serde_json::from_str::<CatalogManifest>(&text) {
            if !manifest.tracks.is_empty() {
                return Some(manifest);
            }
        }
        if let Ok(tracks) = serde_json::from_str::<Vec<ManifestTrack>>(&text) {
            return Some(CatalogManifest {
                name: candidate.repo.clone(),
                updated_at: None,
                tracks,
            });
        }
        None
    }

    /// Returns matching tracks plus the names of the catalogs that answered.
    pub async fn search(
        &self,
        query: &str,
        limit: u32,
    ) -> (Vec<Track>, Vec<String>, Option<String>) {
        let tokens: Vec<String> = query
            .to_lowercase()
            .split_whitespace()
            .filter(|t| t.len() > 1)
            .map(str::to_string)
            .collect();
        if tokens.is_empty() {
            return (Vec::new(), Vec::new(), None);
        }

        let candidates = match self.candidates(query).await {
            Ok(c) => c,
            Err(error) => return (Vec::new(), Vec::new(), Some(error.to_string())),
        };

        let mut seen: HashSet<String> = HashSet::new();
        let mut attempts = 0usize;
        let mut tracks = Vec::new();
        let mut sources = Vec::new();
        let cap = limit.min(MAX_TRACKS as u32) as usize;

        for candidate in candidates {
            if tracks.len() >= cap || attempts >= 18 {
                break;
            }
            attempts += 1;
            if !seen.insert(format!("{}/{}", candidate.repo, candidate.path)) {
                continue;
            }
            let Some(manifest) = self.fetch_manifest(&candidate).await else {
                continue;
            };
            let mut hits = 0;
            for item in manifest.tracks {
                if tracks.len() >= cap {
                    break;
                }
                let blob = format!(
                    "{} {} {}",
                    item.title,
                    item.artists.join(" "),
                    item.album.clone().unwrap_or_default()
                )
                .to_lowercase();
                if !tokens.iter().all(|token| blob.contains(token)) {
                    continue;
                }
                hits += 1;
                tracks.push(Track {
                    id: item
                        .id
                        .unwrap_or_else(|| stable_id(&candidate.repo, &item.title)),
                    title: item.title,
                    artists: item.artists,
                    album: item.album,
                    duration_ms: item.duration_ms,
                    artwork_url: item.artwork_url,
                    source: SourceKind::OpenCatalog,
                    stream_url: item.stream_url,
                    available: true,
                });
            }
            if hits > 0 {
                sources.push(format!("{}/{}", candidate.repo, manifest.name));
            }
        }

        (tracks, sources, None)
    }
}

fn stable_id(repo: &str, title: &str) -> String {
    use sha2::{Digest, Sha256};
    hex::encode(&Sha256::digest(format!("{repo}:{title}"))[..8])
}

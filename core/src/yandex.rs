use crate::error::CoreError;
use crate::http;
use crate::models::{Account, Album, Playlist, SourceKind, Track};
use percent_encoding::{utf8_percent_encode, NON_ALPHANUMERIC};
use serde_json::Value;
use sha2::{Digest, Sha256};

const API: &str = "https://api.music.yandex.net";
/// Public salt used by the official web client to sign file urls.
const SIGN_SALT: &str = "XGRlBW9FXlekgbPrRHuSiA";

pub struct Yandex {
    http: reqwest::Client,
    token: String,
}

fn encode(value: &str) -> String {
    utf8_percent_encode(value, NON_ALPHANUMERIC).to_string()
}

fn cover(uri: Option<&str>, size: &str) -> Option<String> {
    let uri = uri.filter(|u| !u.is_empty())?;
    if uri.starts_with("http") {
        return Some(uri.to_string());
    }
    let uri = uri.replace("%%", size);
    Some(format!("https://{uri}"))
}

fn artists(value: &Value) -> Vec<String> {
    value
        .get("artists")
        .and_then(Value::as_array)
        .map(|items| {
            items
                .iter()
                .filter_map(|a| a.get("name").and_then(Value::as_str))
                .map(str::to_string)
                .collect()
        })
        .unwrap_or_default()
}

fn map_track(value: &Value) -> Option<Track> {
    let id = value.get("id")?.as_str()?.to_string();
    let title = value
        .get("title")
        .and_then(Value::as_str)
        .unwrap_or("Unknown")
        .to_string();
    let album_obj = value.get("albums").and_then(|a| a.get(0));
    Some(Track {
        id,
        title,
        artists: artists(value),
        album: album_obj
            .and_then(|a| a.get("title"))
            .and_then(Value::as_str)
            .map(str::to_string),
        duration_ms: value
            .get("durationMs")
            .and_then(Value::as_u64)
            .unwrap_or(0),
        artwork_url: cover(
            album_obj
                .and_then(|a| a.get("coverUri"))
                .and_then(Value::as_str),
            "600x600",
        ),
        source: SourceKind::Yandex,
        stream_url: None,
        available: value
            .get("available")
            .and_then(Value::as_bool)
            .unwrap_or(true),
    })
}

fn map_playlist(value: &Value) -> Option<Playlist> {
    let kind = value.get("kind")?.as_u64()?;
    let owner = value.get("owner")?;
    let uid = owner.get("uid")?.as_u64()?;
    Some(Playlist {
        id: format!("{uid}:{kind}"),
        title: value
            .get("title")
            .and_then(Value::as_str)
            .unwrap_or("Playlist")
            .to_string(),
        description: value
            .get("description")
            .and_then(Value::as_str)
            .map(str::to_string),
        artwork_url: cover(
            value.get("coverUri").and_then(Value::as_str),
            "600x600",
        ),
        track_count: value.get("trackCount").and_then(Value::as_u64).unwrap_or(0) as u32,
        source: SourceKind::Yandex,
        owner: owner
            .get("name")
            .and_then(Value::as_str)
            .map(str::to_string),
    })
}

fn map_landing_playlist(value: &Value, uid: u64) -> Option<Playlist> {
    let data = value.get("data").unwrap_or(value);
    let kind = data.get("kind")?.as_u64()?;
    Some(Playlist {
        id: format!("{uid}:{kind}"),
        title: data
            .get("title")
            .and_then(Value::as_str)
            .unwrap_or("Подборка")
            .to_string(),
        description: data
            .get("description")
            .and_then(Value::as_str)
            .map(str::to_string),
        artwork_url: cover(data.get("coverUri").and_then(Value::as_str), "600x600"),
        track_count: data.get("trackCount").and_then(Value::as_u64).unwrap_or(0) as u32,
        source: SourceKind::Yandex,
        owner: None,
    })
}

impl Yandex {
    pub fn new(http: reqwest::Client, token: String) -> Self {
        Self { http, token }
    }

    fn auth(&self) -> String {
        format!("OAuth {}", self.token)
    }

    async fn get(&self, path: &str) -> Result<Value, CoreError> {
        let url = format!("{API}{path}");
        let auth = self.auth();
        http::get_json(&self.http, &url, Some(auth.as_str())).await
    }

    pub async fn account(&self) -> Result<Account, CoreError> {
        let value = self.get("/account/about").await?;
        let result = value
            .get("result")
            .ok_or_else(|| CoreError::Decode { message: "missing result".into() })?;
        Ok(Account {
            uid: result.get("uid").and_then(Value::as_u64).unwrap_or(0),
            login: result
                .get("login")
                .and_then(Value::as_str)
                .unwrap_or_default()
                .to_string(),
            display_name: result
                .get("displayName")
                .and_then(Value::as_str)
                .map(str::to_string),
            has_plus: result
                .pointer("/plus/hasPlus")
                .and_then(Value::as_bool)
                .unwrap_or(false),
        })
    }

    pub async fn search_tracks(&self, query: &str, limit: u32) -> Result<Vec<Track>, CoreError> {
        let value = self
            .get(&format!(
                "/search?text={}&type=track&page=0&nocorrect=false",
                encode(query)
            ))
            .await?;
        let items = value
            .pointer("/result/tracks/results")
            .and_then(Value::as_array)
            .cloned()
            .unwrap_or_default();
        Ok(items
            .iter()
            .filter_map(map_track)
            .take(limit as usize)
            .collect())
    }

    pub async fn search_playlists(&self, query: &str, limit: u32) -> Result<Vec<Playlist>, CoreError> {
        let value = self
            .get(&format!(
                "/search?text={}&type=playlist&page=0&nocorrect=false",
                encode(query)
            ))
            .await?;
        let items = value
            .pointer("/result/playlists/results")
            .and_then(Value::as_array)
            .cloned()
            .unwrap_or_default();
        Ok(items
            .iter()
            .filter_map(map_playlist)
            .take(limit as usize)
            .collect())
    }

    pub async fn track(&self, id: &str) -> Result<Track, CoreError> {
        let value = self.get(&format!("/tracks/{}", encode(id))).await?;
        value
            .get("result")
            .and_then(Value::as_array)
            .and_then(|items| items.first())
            .and_then(map_track)
            .ok_or_else(|| CoreError::NotFound { message: id.into() })
    }

    pub async fn album(&self, id: &str) -> Result<(Album, Vec<Track>), CoreError> {
        let value = self.get(&format!("/albums/{}/with-tracks", encode(id))).await?;
        let album = value
            .get("result")
            .ok_or_else(|| CoreError::NotFound { message: id.into() })?;
        let meta = Album {
            id: id.to_string(),
            title: album
                .get("title")
                .and_then(Value::as_str)
                .unwrap_or("Album")
                .to_string(),
            artists: artists(album),
            year: album.get("year").and_then(Value::as_u64).map(|y| y as u32),
            artwork_url: cover(album.get("coverUri").and_then(Value::as_str), "600x600"),
            track_count: album
                .get("trackCount")
                .and_then(Value::as_u64)
                .unwrap_or(0) as u32,
            source: SourceKind::Yandex,
        };
        let volumes = album
            .get("volumes")
            .and_then(Value::as_array)
            .cloned()
            .unwrap_or_default();
        let tracks = volumes
            .iter()
            .flat_map(|v| v.as_array().cloned().unwrap_or_default())
            .filter_map(|t| map_track(&t))
            .collect();
        Ok((meta, tracks))
    }

    pub async fn playlist(&self, id: &str) -> Result<Vec<Track>, CoreError> {
        let (uid, kind) = id
            .split_once(':')
            .ok_or_else(|| CoreError::Settings { message: "playlist id must be uid:kind".into() })?;
        let value = self
            .get(&format!("/users/{uid}/playlists/{kind}"))
            .await?;
        let items = value
            .pointer("/result/tracks")
            .and_then(Value::as_array)
            .cloned()
            .unwrap_or_default();
        Ok(items.iter().filter_map(|i| map_track(i.get("track")?)).collect())
    }

    pub async fn user_playlists(&self, uid: u64) -> Result<Vec<Playlist>, CoreError> {
        let value = self.get(&format!("/users/{uid}/playlists/list")).await?;
        Ok(value
            .get("result")
            .and_then(Value::as_array)
            .map(|items| items.iter().filter_map(map_playlist).collect())
            .unwrap_or_default())
    }

    pub async fn liked_tracks(&self, uid: u64) -> Result<Vec<Track>, CoreError> {
        let value = self.get(&format!("/users/{uid}/likes/tracks")).await?;
        Ok(value
            .pointer("/result/library/tracks")
            .and_then(Value::as_array)
            .map(|items| items.iter().filter_map(|i| map_track(i.get("track")?)).collect())
            .unwrap_or_default())
    }

    pub async fn rotor_tracks(&self, station: &str) -> Result<Vec<Track>, CoreError> {
        let value = self
            .get(&format!("/rotor/station/{}/tracks", encode(station)))
            .await?;
        Ok(value
            .get("result")
            .and_then(Value::as_array)
            .map(|items| {
                items
                    .iter()
                    .filter_map(|i| map_track(i.get("track")?))
                    .collect()
            })
            .unwrap_or_default())
    }

    /// Fetches plain lyrics text when the provider exposes it.
    pub async fn lyrics(&self, track_id: &str) -> Result<Option<String>, CoreError> {
        let value = self.get(&format!("/tracks/{}/lyrics", encode(track_id))).await?;
        if let Some(text) = value
            .pointer("/result/lyrics/text")
            .and_then(Value::as_str)
            .filter(|t| !t.trim().is_empty())
        {
            return Ok(Some(text.to_string()));
        }
        if let Some(url) = value
            .pointer("/result/lyrics/downloadUrl")
            .and_then(Value::as_str)
        {
            if let Ok(text) = http::get_text(&self.http, url, None).await {
                if !text.trim().is_empty() {
                    return Ok(Some(text));
                }
            }
        }
        Ok(None)
    }

    /// Adds or removes a track from "Мне нравится".
    pub async fn like(&self, uid: u64, track_id: &str, liked: bool) -> Result<(), CoreError> {
        let action = if liked {
            "add-multiple"
        } else {
            "remove"
        };
        let url = format!("{API}/users/{uid}/likes/tracks/{action}");
        let auth = self.auth();
        http::post_form(
            &self.http,
            &url,
            Some(auth.as_str()),
            &[("track-ids".to_string(), track_id.to_string())],
        )
        .await?;
        Ok(())
    }

    /// Sends a rotor event ("track_finished", "track_skipped", "track_disliked").
    pub async fn rotor_feedback(
        &self,
        station: &str,
        track_id: &str,
        kind: &str,
    ) -> Result<(), CoreError> {
        let url = format!("{API}/rotor/station/{}/feedback", encode(station));
        let auth = self.auth();
        http::post_form(
            &self.http,
            &url,
            Some(auth.as_str()),
            &[
                ("type".to_string(), kind.to_string()),
                ("track-id".to_string(), track_id.to_string()),
            ],
        )
        .await?;
        Ok(())
    }

    /// Personal picks of the day from the landing page.
    pub async fn daily_picks(&self, uid: u64) -> Result<Vec<Playlist>, CoreError> {
        let value = self.get("/landing3?blocks=personalplaylists").await?;
        let blocks = value
            .pointer("/result/blocks")
            .and_then(Value::as_array)
            .cloned()
            .unwrap_or_default();
        let mut out = Vec::new();
        for block in blocks {
            let entities = block
                .get("entities")
                .and_then(Value::as_array)
                .cloned()
                .unwrap_or_default();
            for entity in entities {
                let is_playlist = entity
                    .get("type")
                    .and_then(Value::as_str)
                    .map(|t| t.contains("playlist"))
                    .unwrap_or(false);
                if is_playlist {
                    if let Some(playlist) = map_landing_playlist(&entity, uid) {
                        out.push(playlist);
                    }
                }
            }
        }
        Ok(out)
    }

    /// Resolves a playable mp3 url by signing the download-info payload.
    pub async fn stream_url(&self, track_id: &str) -> Result<String, CoreError> {
        let value = self
            .get(&format!("/tracks/{}/download-info", encode(track_id)))
            .await?;
        let infos = value
            .get("result")
            .and_then(Value::as_array)
            .ok_or_else(|| CoreError::NotFound { message: track_id.into() })?;

        let best = infos
            .iter()
            .find(|i| i.get("codec").and_then(Value::as_str) == Some("mp3"))
            .or_else(|| infos.first())
            .ok_or_else(|| CoreError::NotFound { message: "no codecs".into() })?;

        let info_url = best
            .get("downloadInfoUrl")
            .and_then(Value::as_str)
            .ok_or_else(|| CoreError::Decode { message: "downloadInfoUrl missing".into() })?;

        let xml = http::get_text(&self.http, info_url, None).await?;
        let field = |name: &str| -> Result<String, CoreError> {
            let open = format!("<{name}>");
            let close = format!("</{name}>");
            let start = xml
                .find(&open)
                .ok_or_else(|| CoreError::Decode { message: format!("{name} missing") })?
                + open.len();
            let end = xml[start..]
                .find(&close)
                .ok_or_else(|| CoreError::Decode { message: format!("{name} malformed") })?
                + start;
            Ok(xml[start..end].trim().to_string())
        };

        let host = field("host")?;
        let path = field("path")?;
        let ts = field("ts")?;
        let s = field("s")?;

        let digest = Sha256::digest(format!("{SIGN_SALT}{}{s}", &path[1..]));
        let sign = hex::encode(digest);
        Ok(format!("https://{host}/get-mp3/{sign}/{ts}{path}"))
    }
}

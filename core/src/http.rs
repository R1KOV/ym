use crate::error::CoreError;
use crate::models::DownloadResult;
use crate::settings::Settings;
use futures_util::StreamExt;
use std::time::Duration;
use tokio::io::AsyncWriteExt;

const DEFAULT_UA: &str =
    "LiquidGlass/1.0 (iOS; +https://github.com/liquidglass/player) reqwest";

pub fn client(settings: &Settings) -> Result<reqwest::Client, CoreError> {
    let mut builder = reqwest::Client::builder()
        .timeout(Duration::from_secs(settings.request_timeout_secs.max(5)))
        .connect_timeout(Duration::from_secs(12))
        .pool_max_idle_per_host(6)
        .gzip(true)
        .brotli(true)
        .user_agent(
            settings
                .user_agent
                .clone()
                .filter(|ua| !ua.trim().is_empty())
                .unwrap_or_else(|| DEFAULT_UA.to_string()),
        );

    if let Some(proxy) = &settings.proxy {
        let mut proxy = reqwest::Proxy::all(proxy.url()?).map_err(CoreError::network)?;
        if let (Some(user), Some(password)) = (&proxy_username(settings), &proxy_password(settings))
        {
            proxy = proxy.basic_auth(user, password);
        }
        builder = builder.proxy(proxy);
    }

    builder.build().map_err(Into::into)
}

fn proxy_username(settings: &Settings) -> Option<String> {
    settings
        .proxy
        .as_ref()
        .and_then(|p| p.username.clone())
        .filter(|v| !v.is_empty())
}

fn proxy_password(settings: &Settings) -> Option<String> {
    settings
        .proxy
        .as_ref()
        .and_then(|p| p.password.clone())
        .filter(|v| !v.is_empty())
}

/// Performs a GET and decodes JSON, mapping status codes to typed errors.
pub async fn get_json(
    http: &reqwest::Client,
    url: &str,
    bearer: Option<&str>,
) -> Result<serde_json::Value, CoreError> {
    let mut request = http.get(url);
    if let Some(token) = bearer {
        request = request.header(reqwest::header::AUTHORIZATION, token);
    }
    let response = request.send().await?;
    let status = response.status();
    let body = response.text().await?;

    match status.as_u16() {
        200..=299 => serde_json::from_str(&body).map_err(Into::into),
        401 | 403 => Err(CoreError::Unauthorized {
            message: format!("HTTP {status}"),
        }),
        404 => Err(CoreError::NotFound {
            message: url.to_string(),
        }),
        _ => Err(CoreError::Network {
            message: format!("HTTP {status}: {}", truncate(&body, 240)),
        }),
    }
}

pub async fn get_text(
    http: &reqwest::Client,
    url: &str,
    bearer: Option<&str>,
) -> Result<String, CoreError> {
    let mut request = http.get(url);
    if let Some(token) = bearer {
        request = request.header(reqwest::header::AUTHORIZATION, token);
    }
    let response = request.send().await?;
    let status = response.status();
    let body = response.text().await?;
    if status.is_success() {
        Ok(body)
    } else if status.as_u16() == 404 {
        Err(CoreError::NotFound {
            message: url.to_string(),
        })
    } else {
        Err(CoreError::Network {
            message: format!("HTTP {status}: {}", truncate(&body, 240)),
        })
    }
}

/// Performs a form POST and decodes JSON, mapping status codes to typed errors.
pub async fn post_form(
    http: &reqwest::Client,
    url: &str,
    bearer: Option<&str>,
    form: &[(String, String)],
) -> Result<serde_json::Value, CoreError> {
    let mut request = http.post(url).form(form);
    if let Some(token) = bearer {
        request = request.header(reqwest::header::AUTHORIZATION, token);
    }
    let response = request.send().await?;
    let status = response.status();
    let body = response.text().await?;
    if status.is_success() {
        if body.trim().is_empty() {
            return Ok(serde_json::Value::Null);
        }
        Ok(serde_json::from_str(&body)?)
    } else if status.as_u16() == 401 || status.as_u16() == 403 {
        Err(CoreError::Unauthorized {
            message: format!("HTTP {status}"),
        })
    } else {
        Err(CoreError::Network {
            message: format!("HTTP {status}: {}", truncate(&body, 240)),
        })
    }
}

/// Streams a remote file to disk without buffering it fully in memory.
pub async fn download(
    http: &reqwest::Client,
    url: &str,
    destination: &str,
) -> Result<DownloadResult, CoreError> {
    let response = http.get(url).send().await?;
    if !response.status().is_success() {
        return Err(CoreError::Network {
            message: format!("HTTP {}", response.status()),
        });
    }
    let content_type = response
        .headers()
        .get(reqwest::header::CONTENT_TYPE)
        .and_then(|v| v.to_str().ok())
        .map(str::to_string);

    if let Some(parent) = std::path::Path::new(destination).parent() {
        tokio::fs::create_dir_all(parent)
            .await
            .map_err(CoreError::storage)?;
    }

    let mut file = tokio::fs::File::create(destination)
        .await
        .map_err(CoreError::storage)?;
    let mut stream = response.bytes_stream();
    let mut written: u64 = 0;
    while let Some(chunk) = stream.next().await {
        let chunk = chunk?;
        file.write_all(&chunk).await.map_err(CoreError::storage)?;
        written += chunk.len() as u64;
    }
    file.flush().await.map_err(CoreError::storage)?;

    Ok(DownloadResult {
        path: destination.to_string(),
        bytes: written,
        content_type,
    })
}

pub fn truncate(value: &str, limit: usize) -> String {
    value.chars().take(limit).collect()
}

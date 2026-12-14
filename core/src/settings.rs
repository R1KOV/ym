use crate::error::CoreError;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, uniffi::Enum)]
pub enum ProxyKind {
    Disabled,
    Http,
    Socks5,
}

#[derive(Debug, Clone, Serialize, Deserialize, uniffi::Record)]
pub struct ProxyConfig {
    pub kind: ProxyKind,
    pub host: String,
    pub port: u16,
    pub username: Option<String>,
    pub password: Option<String>,
}

impl ProxyConfig {
    pub fn url(&self) -> Result<String, CoreError> {
        if self.host.trim().is_empty() || self.port == 0 {
            return Err(CoreError::settings("proxy host/port is empty"));
        }
        let scheme = match self.kind {
            ProxyKind::Socks5 => "socks5h",
            ProxyKind::Http => "http",
            ProxyKind::Disabled => return Err(CoreError::settings("proxy disabled")),
        };
        Ok(format!("{scheme}://{}:{}", self.host.trim(), self.port))
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, uniffi::Record)]
pub struct Settings {
    pub proxy: Option<ProxyConfig>,
    pub yandex_token: Option<String>,
    /// Cached account id, resolved lazily from the token.
    pub yandex_uid: Option<u64>,
    pub github_token: Option<String>,
    pub cache_ttl_secs: u64,
    pub request_timeout_secs: u64,
    pub user_agent: Option<String>,
    /// Upper bound for the metadata cache, older rows are evicted first.
    pub cache_budget_bytes: u64,
}

impl Default for Settings {
    fn default() -> Self {
        Self {
            proxy: None,
            yandex_token: None,
            yandex_uid: None,
            github_token: None,
            cache_ttl_secs: 60 * 60 * 12,
            request_timeout_secs: 25,
            user_agent: None,
            cache_budget_bytes: 64 * 1024 * 1024,
        }
    }
}

impl Settings {
    pub fn validate(&self) -> Result<(), CoreError> {
        if let Some(proxy) = &self.proxy {
            proxy.url()?;
        }
        if self.request_timeout_secs == 0 {
            return Err(CoreError::settings("timeout must be > 0"));
        }
        Ok(())
    }

    pub fn token(&self) -> Result<&str, CoreError> {
        self.yandex_token
            .as_deref()
            .filter(|t| !t.trim().is_empty())
            .ok_or_else(|| CoreError::Unauthorized {
                message: "Yandex token is not set".into(),
            })
    }
}

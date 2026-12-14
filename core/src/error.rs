use thiserror::Error;

/// Single flat error type surfaced across the FFI boundary.
/// Every variant is converted into a stable string code on the Swift side.
#[derive(Debug, Error, uniffi::Error)]
pub enum CoreError {
    #[error("network: {message}")]
    Network { message: String },
    #[error("unauthorized: {message}")]
    Unauthorized { message: String },
    #[error("not found: {message}")]
    NotFound { message: String },
    #[error("storage: {message}")]
    Storage { message: String },
    #[error("settings: {message}")]
    Settings { message: String },
    #[error("decode: {message}")]
    Decode { message: String },
    #[error("cancelled")]
    Cancelled,
}

impl CoreError {
    pub fn network(e: impl std::fmt::Display) -> Self {
        Self::Network {
            message: e.to_string(),
        }
    }

    pub fn storage(e: impl std::fmt::Display) -> Self {
        Self::Storage {
            message: e.to_string(),
        }
    }

    pub fn settings(e: impl std::fmt::Display) -> Self {
        Self::Settings {
            message: e.to_string(),
        }
    }
}

impl From<reqwest::Error> for CoreError {
    fn from(e: reqwest::Error) -> Self {
        if e.is_timeout() {
            Self::Network {
                message: "timeout".into(),
            }
        } else if e.is_connect() {
            Self::Network {
                message: format!("connect: {e}"),
            }
        } else {
            Self::Network {
                message: e.to_string(),
            }
        }
    }
}

impl From<rusqlite::Error> for CoreError {
    fn from(e: rusqlite::Error) -> Self {
        Self::Storage {
            message: e.to_string(),
        }
    }
}

impl From<serde_json::Error> for CoreError {
    fn from(e: serde_json::Error) -> Self {
        Self::Decode {
            message: e.to_string(),
        }
    }
}

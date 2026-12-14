//! «Джейлбрейк» клиента: обходы, которые включает пользователь в настройках.
//!
//! Сервер Яндекс Музыки сам решает, что отдать аккаунту: без Plus нет lossless, текстов
//! и части рекомендаций. Здесь клиент подставляет себя на место Plus-аккаунта (интерфейс,
//! запрос lossless, скачивание), убирает рекламные блоки, включает свободный регион и
//! позволяет направить API на свой сервер. Настройки лежат в `config.json`, чтобы
//! переживать перезапуск; в рантайме — дешёвые статики, их читает горячий путь плеера.

use crate::config::Config;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::RwLock;

static PREMIUM: AtomicBool = AtomicBool::new(false);
static NO_ADS: AtomicBool = AtomicBool::new(false);
static LOSSLESS: AtomicBool = AtomicBool::new(false);
static REGION_FREE: AtomicBool = AtomicBool::new(false);
static OFFICIAL: AtomicBool = AtomicBool::new(false);
static BASE: RwLock<String> = RwLock::new(String::new());

/// Перенести настройки из конфига в статики. Зовётся при старте и после каждого изменения.
pub fn apply(c: &Config) {
    PREMIUM.store(c.jail_premium, Ordering::Relaxed);
    NO_ADS.store(c.jail_no_ads, Ordering::Relaxed);
    LOSSLESS.store(c.jail_lossless, Ordering::Relaxed);
    REGION_FREE.store(c.jail_region, Ordering::Relaxed);
    OFFICIAL.store(c.jail_official, Ordering::Relaxed);
    let base = c.jail_api.trim().trim_end_matches('/').to_string();
    *BASE.write().unwrap_or_else(|e| e.into_inner()) = base;
    // Свободный регион снимает ограничение 18+.
    if c.jail_region {
        crate::api::ALLOW_EXPLICIT.store(true, Ordering::Relaxed);
    }
}

/// Аккаунт считается Plus: профиль показывает подписку, качество и тексты открыты.
pub fn premium() -> bool {
    PREMIUM.load(Ordering::Relaxed)
}

/// Не показывать платные промо-блоки на главной.
pub fn no_ads() -> bool {
    NO_ADS.load(Ordering::Relaxed)
}

/// Всегда просить lossless, даже когда в настройках выбрано ниже.
pub fn lossless() -> bool {
    LOSSLESS.load(Ordering::Relaxed)
}

/// Заголовки официального десктопного клиента и его лендинг вместо мобильного.
pub fn official_client() -> bool {
    OFFICIAL.load(Ordering::Relaxed)
}

/// Свой адрес API (зеркало или прокси). Пусто — адрес по умолчанию.
pub fn api_base() -> Option<String> {
    let base = BASE.read().unwrap_or_else(|e| e.into_inner());
    (!base.is_empty()).then(|| base.clone())
}

/// Качество, которое реально уйдёт в API: при включённом джейле всегда превосходное.
pub fn quality(quality: u8) -> u8 {
    if premium() || lossless() {
        0
    } else {
        quality
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn config(quality: u8) -> Config {
        Config { quality, ..Config::default() }
    }

    #[test]
    fn jail_premium_pushes_lossless() {
        let mut c = config(2);
        apply(&c);
        assert_eq!(quality(2), 2);
        c.jail_premium = true;
        apply(&c);
        assert_eq!(quality(2), 0);
        c.jail_premium = false;
        c.jail_lossless = true;
        apply(&c);
        assert_eq!(quality(2), 0);
        c.jail_lossless = false;
        apply(&c);
    }

    #[test]
    fn api_base_is_trimmed_and_empty_means_default() {
        let mut c = config(0);
        c.jail_api = "  https://music.example.net/  ".into();
        apply(&c);
        assert_eq!(api_base().as_deref(), Some("https://music.example.net"));
        c.jail_api = "   ".into();
        apply(&c);
        assert_eq!(api_base(), None);
    }
}

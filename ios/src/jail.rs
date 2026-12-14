//! Настройки джейла: кнопки на экране «Джейлбрейк» и их применение к ядру.
//!
//! Всё лежит в `config.json` и переживает перезапуск. Вход по токену и файл `token.txt`
//! в «Документах» нужны, чтобы можно было подставить токен настоящего Plus-аккаунта без
//! прохождения кода на ya.ru/device.

use crate::{logged_in, sys, App, Api as _Api, Player, Prof};
use slint::ComponentHandle;
use std::sync::atomic::Ordering;
use yamusic_core::api;
use yamusic_core::config::{log, Config};
use yamusic_core::jail;

/// Применить сохранённые настройки джейла к статикам ядра при старте.
pub fn apply_startup() {
    let c = Config::load();
    jail::apply(&c);
}

/// Токен, подложенный в «Документы» файлом token.txt: его читает первый запуск.
pub fn startup_token() -> Option<String> {
    let path = sys::config_base().join("token.txt");
    let token = std::fs::read_to_string(path).ok()?.trim().to_string();
    if token.is_empty() {
        return None;
    }
    let _ = std::fs::remove_file(sys::config_base().join("token.txt"));
    log("токен из token.txt принят");
    Some(token)
}

/// Заполнить экран и подписать кнопки.
pub fn bind(ui: &App, player: &Player) {
    let c = Config::load();
    let p = ui.global::<Prof>();
    p.set_jail_premium(c.jail_premium);
    p.set_jail_no_ads(c.jail_no_ads);
    p.set_jail_lossless(c.jail_lossless);
    p.set_jail_region(c.jail_region);
    p.set_jail_official(c.jail_official);
    p.set_jail_api(c.jail_api.as_str().into());
    p.set_jail_version(format!("{} · {}", env!("CARGO_PKG_VERSION"), std::env::consts::ARCH).into());
    sync_premium(ui);

    let weak = ui.as_weak();
    p.on_jail_changed(move || {
        let Some(ui) = weak.upgrade() else { return };
        let p = ui.global::<Prof>();
        let mut c = Config::load();
        c.jail_premium = p.get_jail_premium();
        c.jail_no_ads = p.get_jail_no_ads();
        c.jail_lossless = p.get_jail_lossless();
        c.jail_region = p.get_jail_region();
        c.jail_official = p.get_jail_official();
        c.jail_api = p.get_jail_api().trim().to_string();
        c.save();
        jail::apply(&c);
        // Превосходное качество уходит в API сразу, ползунок в шторке — тоже.
        if c.jail_premium || c.jail_lossless {
            api::QUALITY.store(0, Ordering::Relaxed);
            ui.global::<crate::Now>().set_quality(1);
        }
        sync_premium(&ui);
        p.set_jail_status("Сохранено".into());
    });

    let weak = ui.as_weak();
    let player = player.clone();
    p.on_jail_token_import(move |token| {
        let token = token.trim().to_string();
        let Some(ui) = weak.upgrade() else { return };
        let p = ui.global::<Prof>();
        if token.is_empty() {
            p.set_jail_status("Вставьте токен".into());
            return;
        }
        let mut c = Config::load();
        c.token = Some(token.clone());
        c.save();
        p.set_jail_status("Токен принят".into());
        player.send(yamusic_core::player::Cmd::Login(token.clone()));
        logged_in(&ui, &token, &player);
    });

    let weak = ui.as_weak();
    p.on_jail_show_log(move || {
        let Some(ui) = weak.upgrade() else { return };
        let text = std::fs::read_to_string(yamusic_core::config::dir().join("log.txt")).unwrap_or_else(|e| format!("лог не прочитался: {e}"));
        let tail: String = text.chars().rev().take(4000).collect::<String>().chars().rev().collect();
        ui.global::<crate::Logs>().set_text(tail.into());
        ui.global::<crate::Logs>().set_shown(true);
    });

    let weak = ui.as_weak();
    p.on_jail_clear_cache(move || {
        let Some(ui) = weak.upgrade() else { return };
        let dir = yamusic_core::config::cache_dir();
        let mut removed = 0;
        if let Ok(entries) = std::fs::read_dir(&dir) {
            for e in entries.flatten() {
                let path = e.path();
                let ok = if path.is_dir() { std::fs::remove_dir_all(&path).is_ok() } else { std::fs::remove_file(&path).is_ok() };
                removed += usize::from(ok);
            }
        }
        ui.global::<Prof>().set_jail_status(format!("Очищено: {removed}").into());
    });

    let weak = ui.as_weak();
    p.on_jail_export_token(move || {
        let Some(ui) = weak.upgrade() else { return };
        let token = Config::load().token.unwrap_or_default();
        sys::copy(&token);
        ui.global::<Prof>().set_jail_status(if token.is_empty() { "Токена нет".into() } else { "Токен скопирован".into() });
    });
}

/// Показать Plus в профиле, когда джейл подписки включён.
fn sync_premium(ui: &App) {
    let p = ui.global::<Prof>();
    p.set_premium(p.get_jail_premium());
}

//! Системные вызовы iOS: папки песочницы, браузер, «Поделиться», шторка и звуковая сессия.
//!
//! Вызовы UIKit идут напрямую через objc2: Slint-окно живёт на главном потоке, откуда и
//! приходят все колбэки. Шторку и звуковую сессию можно трогать с любого потока — так и
//! делает поток плеера.

use objc2::runtime::{AnyClass, AnyObject};
use objc2::{class, msg_send};
use objc2_core_foundation::CGRect;
use objc2_foundation::NSString;
use objc2_ui_kit::UIEdgeInsets;
use std::path::PathBuf;

fn class(name: &str) -> &'static AnyClass {
    AnyClass::get(name).unwrap_or_else(|| panic!("нет класса {name}"))
}

/// Папка песочницы приложения: `HOME` на iOS указывает в её корень.
fn home() -> PathBuf {
    std::env::var_os("HOME").map(PathBuf::from).unwrap_or_else(|| PathBuf::from("/var/mobile"))
}

/// Звуковая сессия: фоновое воспроизведение и громкость системы. Зовётся один раз при старте.
pub fn init() {
    // SAFETY: AVAudioSession существует в AVFoundation, класс загружен к моменту main.
    unsafe {
        let session: *mut AnyObject = msg_send![class("AVAudioSession"), sharedInstance];
        if session.is_null() {
            return;
        }
        let category = NSString::from_str("AVAudioSessionCategoryPlayback");
        let mode = NSString::from_str("AVAudioSessionModeDefault");
        let mut error: *mut AnyObject = std::ptr::null_mut();
        let _: bool = msg_send![session, setCategory: &*category mode: &*mode options: 0usize error: &mut error];
        let _: bool = msg_send![session, setActive: true error: &mut error];
    }
}

/// Частота микшера выхода. На телефоне это обычно 48 кГц.
pub fn output_sample_rate() -> Option<u32> {
    // SAFETY: сессия уже создана в init, чтение sampleRate безопасно.
    let rate: f64 = unsafe {
        let session: *mut AnyObject = msg_send![class("AVAudioSession"), sharedInstance];
        if session.is_null() {
            return None;
        }
        msg_send![session, sampleRate]
    };
    let rate = rate.round() as u32;
    (8_000..=384_000).contains(&rate).then_some(rate)
}

/// Имя телефона: Яндекс показывает его в списке устройств аккаунта.
pub fn hostname() -> Option<String> {
    // SAFETY: UIDevice — синглтон UIKit.
    unsafe {
        let device: *mut AnyObject = msg_send![class("UIDevice"), currentDevice];
        if device.is_null() {
            return None;
        }
        let name: *mut NSString = msg_send![device, name];
        name.as_ref().map(|n| n.to_string())
    }
}

/// Открыть адрес в Safari.
pub fn open_url(url: &str) {
    let Some(url) = yamusic_core::api::client::browser_url(url) else { return };
    // SAFETY: UIApplication открывает адрес; options — пустой словарь, обработчик не нужен.
    unsafe {
        let app: *mut AnyObject = msg_send![class("UIApplication"), sharedApplication];
        let ns = NSString::from_str(&url);
        let parsed: *mut AnyObject = msg_send![class("NSURL"), URLWithString: &*ns];
        if parsed.is_null() {
            return;
        }
        let options: *mut AnyObject = msg_send![class("NSDictionary"), dictionary];
        let _: () = msg_send![app, openURL: parsed options: options completionHandler: std::ptr::null_mut::<AnyObject>()];
    }
}

/// Верхний показанный контроллер: с него открываются шторки.
unsafe fn top_controller() -> Option<*mut AnyObject> {
    let app: *mut AnyObject = msg_send![class("UIApplication"), sharedApplication];
    let window: *mut AnyObject = msg_send![app, keyWindow];
    if window.is_null() {
        return None;
    }
    let root: *mut AnyObject = msg_send![window, rootViewController];
    if root.is_null() {
        return None;
    }
    let mut top = root;
    loop {
        let presented: *mut AnyObject = msg_send![top, presentedViewController];
        if presented.is_null() {
            return Some(top);
        }
        top = presented;
    }
}

/// Системная шторка «Поделиться».
pub fn share(text: &str) {
    let Some(text) = yamusic_core::api::client::browser_url(text) else { return };
    // SAFETY: контроллер показывается с главного потока (колбэк Slint).
    unsafe {
        let ns = NSString::from_str(&text);
        let items: *mut AnyObject = msg_send![class("NSArray"), arrayWithObject: &*ns];
        let alloc: *mut AnyObject = msg_send![class("UIActivityViewController"), alloc];
        let sheet: *mut AnyObject =
            msg_send![alloc, initWithActivityItems: items applicationActivities: std::ptr::null_mut::<AnyObject>()];
        let Some(top) = top_controller() else { return };
        // На iPad шторка-поповер требует якорь, иначе падение.
        let popover: *mut AnyObject = msg_send![sheet, popoverPresentationController];
        if !popover.is_null() {
            let view: *mut AnyObject = msg_send![top, view];
            let _: () = msg_send![popover, setSourceView: view];
            let bounds: CGRect = msg_send![view, bounds];
            let _: () = msg_send![popover, setSourceRect: bounds];
        }
        let _: () = msg_send![top, presentViewController: sheet animated: true completion: std::ptr::null_mut::<AnyObject>()];
    }
}

/// Положить текст в буфер обмена (экспорт токена).
pub fn copy(text: &str) {
    // SAFETY: UIPasteboard — синглтон UIKit.
    unsafe {
        let board: *mut AnyObject = msg_send![class("UIPasteboard"), generalPasteboard];
        let ns = NSString::from_str(text);
        let _: () = msg_send![board, setString: &*ns];
    }
}

/// Высота статус-бара: окно лежит под ним.
pub fn status_bar_height() -> Option<f32> {
    // SAFETY: чтение рамки статус-бара своего окна.
    unsafe {
        let app: *mut AnyObject = msg_send![class("UIApplication"), sharedApplication];
        let window: *mut AnyObject = msg_send![app, keyWindow];
        if window.is_null() {
            return Some(if is_notched() { 47.0 } else { 20.0 });
        }
        let scene: *mut AnyObject = msg_send![window, windowScene];
        if scene.is_null() {
            return None;
        }
        let manager: *mut AnyObject = msg_send![scene, statusBarManager];
        if manager.is_null() {
            return None;
        }
        let frame: CGRect = msg_send![manager, statusBarFrame];
        Some(frame.size.height.max(20.0) as f32)
    }
}

/// Есть ли вырез: у таких телефонов статус-бар выше.
fn is_notched() -> bool {
    // SAFETY: чтение safe-area своего окна.
    unsafe {
        let app: *mut AnyObject = msg_send![class("UIApplication"), sharedApplication];
        let window: *mut AnyObject = msg_send![app, keyWindow];
        if window.is_null() {
            return true;
        }
        let insets: UIEdgeInsets = msg_send![window, safeAreaInsets];
        insets.top > 20.0
    }
}

/// Тёмная тема системы.
pub fn night_mode() -> bool {
    // SAFETY: чтение системного стиля экрана.
    unsafe {
        let screen: *mut AnyObject = msg_send![class("UIScreen"), mainScreen];
        if screen.is_null() {
            return true;
        }
        let traits: *mut AnyObject = msg_send![screen, traitCollection];
        if traits.is_null() {
            return true;
        }
        // UIUserInterfaceStyleDark = 2.
        let style: isize = msg_send![traits, userInterfaceStyle];
        style == 2
    }
}

/// Тёмные значки статус-бара над светлым экраном.
pub fn set_light_bars(light: bool) {
    // SAFETY: смена стиля статус-бара, iOS 13+.
    unsafe {
        let app: *mut AnyObject = msg_send![class("UIApplication"), sharedApplication];
        // UIStatusBarStyle: 1 — светлые значки, 3 — тёмные (darkContent).
        let style: isize = if light { 3 } else { 1 };
        let _: () = msg_send![app, setStatusBarStyle: style animated: true];
    }
}

/// Папка настроек: «Документы» приложения, её видно в «Файлах».
pub fn config_base() -> PathBuf {
    home().join("Documents")
}

/// Кэш: система чистит его сама при нехватке места.
pub fn cache_base() -> PathBuf {
    home().join("Library").join("Caches")
}

/// Папка для скачанных треков.
pub fn music_dir() -> Option<PathBuf> {
    let dir = config_base().join("Music").join("Яндекс Музыка");
    std::fs::create_dir_all(&dir).ok()?;
    Some(dir)
}

/// Разрешение на запись в «Документы» есть всегда.
pub fn storage_permission() -> bool {
    true
}

/// Медиатека iOS индексирует «Документы» сама.
pub fn scan_file(_path: &std::path::Path) {}

/// Установленного APK рядом нет: шрифты и иконки берутся из веб-версии.
pub fn package_path(_package: &str) -> Option<PathBuf> {
    None
}

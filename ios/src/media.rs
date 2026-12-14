//! Плеер в «Центре управления» и на экране блокировки: MPNowPlayingInfoCenter и
//! MPRemoteCommandCenter. Обновления разрешены с любого потока, поэтому порт Android-шторки
//! почти дословный.

use objc2::runtime::AnyObject;
use objc2::msg_send;
use objc2_foundation::NSString;
use std::sync::mpsc::{channel, Sender};
use std::sync::OnceLock;
use std::time::{Duration, Instant};
use yamusic_core::config::log;
use yamusic_core::player::{Cmd, Player};

static PLAYER: OnceLock<Player> = OnceLock::new();
static WAKE: OnceLock<Sender<()>> = OnceLock::new();
static REGISTERED: OnceLock<bool> = OnceLock::new();

/// Что сейчас показано снаружи.
struct Shown {
    id: String,
    playing: bool,
    liked: bool,
    duration: f32,
    position: f32,
    at: Instant,
}

impl Shown {
    fn position_now(&self) -> f32 {
        if self.playing {
            self.position + self.at.elapsed().as_secs_f32()
        } else {
            self.position
        }
    }
}

/// Плеер что-то поменял.
pub fn changed() {
    if let Some(tx) = WAKE.get() {
        let _ = tx.send(());
    }
}

pub fn start(player: Player) {
    if !*REGISTERED.get_or_init(register) {
        log("шторка: команды пульта не подписались");
        return;
    }
    let _ = PLAYER.set(player.clone());
    let (tx, rx) = channel();
    let _ = WAKE.set(tx);
    std::thread::spawn(move || {
        let mut shown: Option<Shown> = None;
        while rx.recv().is_ok() {
            // Плеер зовёт пачками, хватит одного обновления на пачку.
            std::thread::sleep(Duration::from_millis(150));
            while rx.try_recv().is_ok() {}
            let s = player.state();
            let Some(t) = s.track else {
                if shown.take().is_some() {
                    hide();
                }
                continue;
            };
            // Шторку оригинал показывает, только когда музыку включили.
            if shown.is_none() && !s.playing {
                continue;
            }
            let liked = player.is_liked(&t.id);
            let same = shown.as_ref().is_some_and(|w| {
                w.id == t.id
                    && w.playing == s.playing
                    && w.liked == liked
                    && w.duration == s.duration
                    && (w.position_now() - s.position).abs() < 2.0
            });
            if same {
                continue;
            }
            update(&t.title, &t.artists, s.duration, s.position, s.playing);
            shown = Some(Shown {
                id: t.id,
                playing: s.playing,
                liked,
                duration: s.duration,
                position: s.position,
                at: Instant::now(),
            });
        }
    });
}

fn register() -> bool {
    // SAFETY: блоки обработчиков копируются центром и живут до конца процесса.
    unsafe {
        let center: *mut AnyObject = msg_send![objc2::class!(MPRemoteCommandCenter), sharedCommandCenter];
        if center.is_null() {
            return false;
        }
        subscribe(center, Command::Play);
        subscribe(center, Command::Pause);
        subscribe(center, Command::Toggle);
        subscribe(center, Command::Next);
        subscribe(center, Command::Prev);
        subscribe(center, Command::Like);
        subscribe(center, Command::Dislike);
        // Перемотка приходит событием с positionTime.
        let command: *mut AnyObject = msg_send![center, changePlaybackPositionCommand];
        let block = block2::RcBlock::new(move |event: *mut AnyObject| -> isize {
            if event.is_null() {
                return 1;
            }
            let position: f64 = msg_send![event, positionTime];
            if let Some(p) = PLAYER.get() {
                p.send(Cmd::Seek(position as f32));
                return 0;
            }
            1
        });
        let _: *mut AnyObject = msg_send![command, addTargetWithHandler: &*block];
        std::mem::forget(block);
        true
    }
}

#[derive(Clone, Copy)]
enum Command {
    Play,
    Pause,
    Toggle,
    Next,
    Prev,
    Like,
    Dislike,
}

/// Подписать команду пульта на действие плеера.
unsafe fn subscribe(center: *mut AnyObject, command: Command) {
    let selector = match command {
        Command::Play => "playCommand",
        Command::Pause => "pauseCommand",
        Command::Toggle => "togglePlayPauseCommand",
        Command::Next => "nextTrackCommand",
        Command::Prev => "previousTrackCommand",
        Command::Like => "likeCommand",
        Command::Dislike => "dislikeCommand",
    };
    let sel = objc2::sel!(playCommand);
    let _ = sel;
    let handle: *mut AnyObject = match command {
        Command::Play => msg_send![center, playCommand],
        Command::Pause => msg_send![center, pauseCommand],
        Command::Toggle => msg_send![center, togglePlayPauseCommand],
        Command::Next => msg_send![center, nextTrackCommand],
        Command::Prev => msg_send![center, previousTrackCommand],
        Command::Like => msg_send![center, likeCommand],
        Command::Dislike => msg_send![center, dislikeCommand],
    };
    if handle.is_null() {
        log(format!("шторка: команды {selector} нет"));
        return;
    }
    let block = block2::RcBlock::new(move |_: *mut AnyObject| -> isize {
        let Some(p) = PLAYER.get() else { return 1 };
        let playing = p.state().playing;
        match command {
            Command::Play if !playing => p.send(Cmd::PlayPause),
            Command::Pause if playing => p.send(Cmd::PlayPause),
            Command::Toggle => p.send(Cmd::PlayPause),
            Command::Next => p.send(Cmd::Next),
            Command::Prev => p.send(Cmd::Prev),
            Command::Like => like(p),
            Command::Dislike => p.send(Cmd::Dislike(None)),
            _ => {}
        }
        0
    });
    let _: *mut AnyObject = msg_send![handle, addTargetWithHandler: &*block];
    std::mem::forget(block);
}

fn like(p: &Player) {
    if let Some(t) = p.state().track {
        p.send(Cmd::LikeTrack(t, None));
    }
}

fn update(title: &str, artists: &str, duration: f32, position: f32, playing: bool) {
    // SAFETY: словарь собирается на месте, центр его копирует.
    unsafe {
        let center: *mut AnyObject = msg_send![objc2::class!(MPNowPlayingInfoCenter), defaultCenter];
        if center.is_null() {
            return;
        }
        let dict: *mut AnyObject = msg_send![objc2::class!(NSMutableDictionary), dictionary];
        let t = NSString::from_str(title);
        let a = NSString::from_str(artists);
        set(dict, "MPMediaItemPropertyTitle", &*t);
        set(dict, "MPMediaItemPropertyArtist", &*a);
        set_number(dict, "MPMediaItemPropertyPlaybackDuration", duration as f64);
        set_number(dict, "MPNowPlayingInfoPropertyElapsedPlaybackTime", position as f64);
        set_number(dict, "MPNowPlayingInfoPropertyPlaybackRate", if playing { 1.0 } else { 0.0 });
        let _: () = msg_send![center, setNowPlayingInfo: dict];
    }
}

unsafe fn set(dict: *mut AnyObject, key: &str, value: &NSString) {
    let k = NSString::from_str(key);
    let _: () = msg_send![dict, setObject: value forKey: &*k];
}

unsafe fn set_number(dict: *mut AnyObject, key: &str, value: f64) {
    let number: *mut AnyObject = msg_send![objc2::class!(NSNumber), numberWithDouble: value];
    let k = NSString::from_str(key);
    let _: () = msg_send![dict, setObject: number forKey: &*k];
}

fn hide() {
    // SAFETY: снять информацию о треке.
    unsafe {
        let center: *mut AnyObject = msg_send![objc2::class!(MPNowPlayingInfoCenter), defaultCenter];
        if !center.is_null() {
            let _: () = msg_send![center, setNowPlayingInfo: std::ptr::null_mut::<AnyObject>()];
        }
    }
}

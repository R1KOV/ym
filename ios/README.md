# Яндекс Музыка RS для iOS

Нативный порт [yamusic-rs](https://github.com/SpolzerMod/yamusic-rs) на iOS. UI, плеер, API и
кэш — общий код RS (`crates/core`, мобильные экраны `android/`), своего у iOS только вход в
приложение, системные вызовы и шторка.

## Что работает

- Вход через `ya.ru/device`, токен в песочнице приложения, импорт токена.
- Моя волна, коллекция, поиск, исполнители, альбомы и плейлисты, тексты, эквалайзер, скачивание.
- Фоновая музыка (`UIBackgroundModes: audio` + `AVAudioSessionCategoryPlayback`).
- Пульт в «Центре управления» и на экране блокировки, обложка и прогресс.
- Скачанное видно в «Файлах» (Documents), шторка «Поделиться».
- Раздел **Джейлбрейк**: подписка Plus, принудительный lossless, без рекламы, свободный
  регион, официальный клиент, свой API-сервер, вход по токену, экспорт токена, лог, сброс кэша.
- Liquid Glass: полупрозрачные панели с размытием, скругления, жёлтый акцент.

## Сборка

Нужны macOS, Xcode 16+, Rust и XcodeGen:

```bash
rustup target add aarch64-apple-ios
brew install xcodegen
cd ios
xcodegen generate
xcodebuild -project yamusic-rs.xcodeproj -scheme yamusic-rs \
  -configuration Release -sdk iphoneos \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
```

Неподписанный `.ipa` собирает GitHub Actions
(`.github/workflows/build-ios.yml`) и публикует в Releases как
`yamusic-rs-unsigned.ipa`. Устанавливать через TrollStore, AltStore/SideStore или Sideloadly.

## Токен без входа по коду

Положите файл `token.txt` с OAuth-токеном в «Файлы → Яндекс Музыка RS» — при следующем
запуске приложение войдёт по нему и удалит файл. Токен Plus-аккаунта даёт настоящий lossless.

## Структура

- `ios/src/main.rs` — вход, экраны, привязка плеера (порт `android/src/lib.rs`).
- `ios/src/sys.rs` — папки, браузер, «Поделиться», статус-бар, звуковая сессия.
- `ios/src/media.rs` — шторка и пульт (`MPNowPlayingInfoCenter`, `MPRemoteCommandCenter`).
- `ios/src/jail.rs` — настройки джейла и их применение к ядру.
- `ios/project.yml` — проект XcodeGen, `Info.plist` со фоновым звуком.

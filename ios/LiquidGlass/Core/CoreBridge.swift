import Foundation

// Bindings are generated into the app target, so a compilation flag is used
// instead of `canImport`. Build them with scripts/build-core.sh first.

/// Thin adapter over the Rust core. When the static library is not linked
/// (SwiftUI previews, plain Xcode run without running the build script) the
/// bridge falls back to a small in-memory catalog so the UI stays usable.
final class CoreBridge: @unchecked Sendable {
    static let shared = CoreBridge()

    private let lock = NSLock()
    #if HAS_LIQUIDCORE
    private var core: LiquidCore?
    #endif
    private var lastConfiguration: String = ""

    var isCoreAvailable: Bool {
        #if HAS_LIQUIDCORE
        lock.lock(); defer { lock.unlock() }
        return core != nil
        #else
        return false
        #endif
    }

    // MARK: Lifecycle

    @MainActor
    func configure(with settings: AppSettings) {
        #if HAS_LIQUIDCORE
        let snapshot = Self.settingsRecord(from: settings)
        lock.lock()
        let existing = core
        lock.unlock()

        do {
            if let existing {
                try existing.updateSettings(settings: snapshot)
            } else {
                let directory = Self.cacheDirectory()
                let created = try LiquidCore(settings: snapshot, cacheDir: directory.path)
                lock.lock()
                core = created
                lock.unlock()
            }
            lastConfiguration = settings.accentHex
        } catch {
            NSLog("LiquidCore configuration failed: \(error)")
        }
        #endif
    }

    func status() -> (cachedTracks: UInt64, cacheBytes: UInt64, yandexBound: Bool)? {
        #if HAS_LIQUIDCORE
        lock.lock(); let core = self.core; lock.unlock()
        guard let core else { return nil }
        let status = core.status()
        return (status.cachedTracks, status.cacheBytes, status.yandexBound)
        #else
        return nil
        #endif
    }

    func clearCache() {
        #if HAS_LIQUIDCORE
        lock.lock(); let core = self.core; lock.unlock()
        try? core?.clearCache()
        #endif
    }

    // MARK: Search

    func search(_ query: String, limit: UInt32 = 40, source: String = "all") async throws -> SearchResult {
        #if HAS_LIQUIDCORE
        lock.lock(); let core = self.core; lock.unlock()
        if let core {
            let page = try await core.search(query: query, limit: limit, source: source)
            return SearchResult(
                songs: page.tracks.map(Self.song(from:)),
                playlists: page.playlists.map { playlist in
                    PlaylistCard(
                        id: playlist.id,
                        title: playlist.title,
                        subtitle: playlist.description,
                        artwork: playlist.artworkUrl,
                        trackCount: Int(playlist.trackCount),
                        source: .yandex
                    )
                },
                sources: page.openSources,                failure: page.partialFailure,
                fromCache: page.fromCache
            )
        }
        #endif
        return await Self.fallbackSearch(query)
    }

    func cachedSearch(_ query: String, limit: UInt32 = 40) -> [Song] {
        #if HAS_LIQUIDCORE
        lock.lock(); let core = self.core; lock.unlock()
        if let core, let tracks = try? core.cachedSearch(query: query, limit: limit) {
            return tracks.map(Self.song(from:))
        }
        #endif
        return []
    }

    // MARK: Playback & downloads

    func lyrics(for song: Song) async -> String? {
        #if HAS_LIQUIDCORE
        lock.lock(); let core = self.core; lock.unlock()
        guard let core else { return nil }
        return (try? await core.lyrics(trackId: song.id)) ?? nil
        #else
        return nil
        #endif
    }

    func streamURL(for song: Song) async throws -> URL? {
        if song.source == .local, let path = song.streamURL {
            return URL(fileURLWithPath: path)
        }
        if let raw = song.streamURL, let url = URL(string: raw) {
            return url
        }
        #if HAS_LIQUIDCORE
        lock.lock(); let core = self.core; lock.unlock()
        guard let core else { return nil }
        let url = try await core.resolveStream(track: Self.track(from: song))
        return URL(string: url)
        #else
        return nil
        #endif
    }

    func download(_ song: Song, to directory: URL) async throws -> URL {
        #if HAS_LIQUIDCORE
        lock.lock(); let core = self.core; lock.unlock()
        guard let core else { throw CoreBridgeError.unavailable }
        let result = try await core.downloadTrack(track: Self.track(from: song), directory: directory.path)
        return URL(fileURLWithPath: result.path)
        #else
        throw CoreBridgeError.unavailable
        #endif
    }

    func downloadDirect(url: String, to destination: URL) async throws {
        #if HAS_LIQUIDCORE
        lock.lock(); let core = self.core; lock.unlock()
        guard let core else { throw CoreBridgeError.unavailable }
        _ = try await core.downloadUrl(url: url, destination: destination.path)
        #else
        throw CoreBridgeError.unavailable
        #endif
    }

    func bindYandex(token: String) async throws -> String {
        #if HAS_LIQUIDCORE
        lock.lock(); let core = self.core; lock.unlock()
        guard let core else { throw CoreBridgeError.unavailable }
        let account = try await core.yandexLogin(token: token)
        return account.displayName ?? account.login
        #else
        throw CoreBridgeError.unavailable
        #endif
    }

    // MARK: Yandex catalog

    func waveTracks() async throws -> [Song] {
        #if HAS_LIQUIDCORE
        lock.lock(); let core = self.core; lock.unlock()
        guard let core else { throw CoreBridgeError.unavailable }
        return try await core.waveTracks().map(Self.song(from:))
        #else
        return CoreBridge.curated
        #endif
    }

    func waveFeedback(station: String, trackId: String, kind: String) async {
        #if HAS_LIQUIDCORE
        lock.lock(); let core = self.core; lock.unlock()
        guard let core else { return }
        _ = try? await core.waveFeedback(station: station, trackId: trackId, kind: kind)
        #endif
    }

    func likedTracks() async throws -> [Song] {
        #if HAS_LIQUIDCORE
        lock.lock(); let core = self.core; lock.unlock()
        guard let core else { throw CoreBridgeError.unavailable }
        return try await core.likedTracks().map(Self.song(from:))
        #else
        return []
        #endif
    }

    func setLiked(_ song: Song, liked: Bool) async throws {
        #if HAS_LIQUIDCORE
        lock.lock(); let core = self.core; lock.unlock()
        guard let core else { throw CoreBridgeError.unavailable }
        try await core.likeTrack(trackId: song.id, liked: liked)
        #else
        throw CoreBridgeError.unavailable
        #endif
    }

    func dislike(_ song: Song) async {
        #if HAS_LIQUIDCORE
        lock.lock(); let core = self.core; lock.unlock()
        guard let core else { return }
        _ = try? await core.dislikeTrack(trackId: song.id)
        #else
        #endif
    }

    func userPlaylists() async throws -> [PlaylistCard] {
        #if HAS_LIQUIDCORE
        lock.lock(); let core = self.core; lock.unlock()
        guard let core else { throw CoreBridgeError.unavailable }
        return try await core.userPlaylists().map(Self.playlist(from:))
        #else
        return []
        #endif
    }

    func dailyPicks() async throws -> [PlaylistCard] {
        #if HAS_LIQUIDCORE
        lock.lock(); let core = self.core; lock.unlock()
        guard let core else { throw CoreBridgeError.unavailable }
        return try await core.dailyPicks().map(Self.playlist(from:))
        #else
        return []
        #endif
    }

    func playlistTracks(id: String) async throws -> [Song] {
        #if HAS_LIQUIDCORE
        lock.lock(); let core = self.core; lock.unlock()
        guard let core else { throw CoreBridgeError.unavailable }
        return try await core.playlistTracks(id: id).map(Self.song(from:))
        #else
        return []
        #endif
    }

    // MARK: Mapping

    #if HAS_LIQUIDCORE
    @MainActor
    private static func settingsRecord(from settings: AppSettings) -> Settings {
        let proxy: ProxyConfig? = {
            guard settings.proxyEnabled else { return nil }
            let port = UInt16(settings.proxyPort) ?? 1080
            return ProxyConfig(
                kind: settings.proxySocks ? .socks5 : .http,
                host: settings.proxyHost,
                port: port,
                username: settings.proxyUser.isEmpty ? nil : settings.proxyUser,
                password: settings.proxyPassword.isEmpty ? nil : settings.proxyPassword
            )
        }()
        return Settings(
            proxy: proxy,
            yandexToken: settings.yandexToken.isEmpty ? nil : settings.yandexToken,
            yandexUid: nil,
            githubToken: settings.githubToken.isEmpty ? nil : settings.githubToken,
            cacheTtlSecs: UInt64(settings.cacheTTLSeconds),
            requestTimeoutSecs: 25,
            userAgent: nil,
            cacheBudgetBytes: 96 * 1024 * 1024
        )
    }

    private static func track(from song: Song) -> Track {
        Track(
            id: song.id,
            title: song.title,
            artists: song.artists,
            album: song.album,
            durationMs: UInt64(song.duration * 1000),
            artworkUrl: song.artwork,
            source: song.source == .yandex ? .yandex : (song.source == .local ? .local : .openCatalog),
            streamUrl: song.streamURL,
            available: song.available
        )
    }

    private static func playlist(from playlist: Playlist) -> PlaylistCard {
        PlaylistCard(
            id: playlist.id,
            title: playlist.title,
            subtitle: playlist.description,
            artwork: playlist.artworkUrl,
            trackCount: Int(playlist.trackCount),
            source: .yandex
        )
    }

    private static func song(from track: Track) -> Song {
        Song(
            id: track.id,
            title: track.title,
            artists: track.artists,
            album: track.album,
            duration: TimeInterval(track.durationMs) / 1000,
            artwork: track.artworkUrl,
            source: track.source == .yandex ? .yandex : (track.source == .local ? .local : .open),
            streamURL: track.streamUrl,
            available: track.available
        )
    }
    #endif

    private static func cacheDirectory() -> URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let directory = base.appendingPathComponent("LiquidCore", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    // MARK: Fallback catalog

    private static func fallbackSearch(_ query: String) async -> SearchResult {
        try? await Task.sleep(nanoseconds: 250_000_000)
        let needle = query.lowercased()
        let hits = needle.isEmpty
            ? curated
            : curated.filter {
                ($0.title + " " + $0.artistLine).lowercased().contains(needle)
            }
        return SearchResult(songs: hits, playlists: [], sources: [], failure: nil, fromCache: false)
    }

    static let curated: [Song] = [
        Song(id: "demo-1", title: "Night Drive", artists: ["Neon Kite"], album: "Afterglow",
             duration: 214, artwork: nil, source: .open,
             streamURL: "https://www.soundhelix.com/examples/mp3/SoundHelix-Song-1.mp3"),
        Song(id: "demo-2", title: "Glass Rooms", artists: ["Ivy Vale"], album: "Interiors",
             duration: 187, artwork: nil, source: .open,
             streamURL: "https://www.soundhelix.com/examples/mp3/SoundHelix-Song-2.mp3"),
        Song(id: "demo-3", title: "Low Orbit", artists: ["Kessler"], album: "Debris",
             duration: 241, artwork: nil, source: .open,
             streamURL: "https://www.soundhelix.com/examples/mp3/SoundHelix-Song-3.mp3"),
        Song(id: "demo-4", title: "Soft Static", artists: ["Mira Fen"], album: "Tape Hiss",
             duration: 198, artwork: nil, source: .open,
             streamURL: "https://www.soundhelix.com/examples/mp3/SoundHelix-Song-4.mp3"),
        Song(id: "demo-5", title: "Blue Hour", artists: ["Neon Kite"], album: "Afterglow",
             duration: 232, artwork: nil, source: .open,
             streamURL: "https://www.soundhelix.com/examples/mp3/SoundHelix-Song-5.mp3"),
    ]
}

enum CoreBridgeError: LocalizedError {
    case unavailable

    var errorDescription: String? {
        switch self {
        case .unavailable: "Ядро не подключено (соберите core через scripts/build-core.sh)"
        }
    }
}

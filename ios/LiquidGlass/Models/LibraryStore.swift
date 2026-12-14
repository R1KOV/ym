import Foundation

/// Favorites, offline files and user playlists. Everything is a small JSON
/// sidecar next to the downloaded audio, so nothing depends on a database.
@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var favorites: [Song] = []
    @Published private(set) var downloads: [Song] = []
    @Published private(set) var playlists: [PlaylistCard] = []

    private let root: URL
    private let defaults = UserDefaults.standard

    var downloadsDirectory: URL {
        root.appendingPathComponent("Downloads", isDirectory: true)
    }

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        root = base.appendingPathComponent("Library", isDirectory: true)
        try? FileManager.default.createDirectory(at: downloadsDirectory, withIntermediateDirectories: true)
        load()
    }

    func isFavorite(_ song: Song) -> Bool {
        favorites.contains { $0.cacheKey == song.cacheKey }
    }

    func toggleFavorite(_ song: Song) {
        if let index = favorites.firstIndex(where: { $0.cacheKey == song.cacheKey }) {
            favorites.remove(at: index)
        } else {
            favorites.insert(song, at: 0)
        }
        persist(favorites, as: "favorites.json")
    }

    func registerDownload(_ song: Song, file: URL, bytes: UInt64) {
        var copy = song
        copy.source = .local
        copy.streamURL = file.absolutePath
        downloads.removeAll { $0.cacheKey == copy.cacheKey }
        downloads.insert(copy, at: 0)
        persist(downloads, as: "downloads.json")
        defaults.set(Int(bytes), forKey: "lastDownloadBytes")
    }

    func removeDownload(_ song: Song) {
        downloads.removeAll { $0.cacheKey == song.cacheKey }
        if let path = song.streamURL, path.hasPrefix("/") {
            try? FileManager.default.removeItem(atPath: path)
        }
        persist(downloads, as: "downloads.json")
    }

    func downloadedFileURL(for song: Song) -> URL? {
        guard song.source == .local, let path = song.streamURL else { return nil }
        return URL(fileURLWithPath: path)
    }

    func storageBytes() -> UInt64 {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: downloadsDirectory,
            includingPropertiesForKeys: [.fileSizeKey]
        )) ?? []
        return files.reduce(into: UInt64(0)) { total, url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            total += UInt64(size)
        }
    }

    func removeAllDownloads() {
        try? FileManager.default.removeItem(at: downloadsDirectory)
        try? FileManager.default.createDirectory(at: downloadsDirectory, withIntermediateDirectories: true)
        downloads.removeAll()
        persist(downloads, as: "downloads.json")
    }

    private func load() {
        favorites = decode("favorites.json")
        downloads = decode("downloads.json")
        playlists = []
    }

    private func decode(_ name: String) -> [Song] {
        guard let data = try? Data(contentsOf: root.appendingPathComponent(name)) else { return [] }
        return (try? JSONDecoder().decode([Song].self, from: data)) ?? []
    }

    private func persist(_ songs: [Song], as name: String) {
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(songs) else { return }
        try? data.write(to: root.appendingPathComponent(name), options: .atomic)
    }
}

import Foundation

/// Owns in-flight downloads so rows can show progress and the library gets
/// updated exactly once.
@MainActor
final class DownloadCenter: ObservableObject {
    @Published private(set) var active: Set<String> = []
    @Published var errorText: String?

    func isActive(_ song: Song) -> Bool {
        active.contains(song.cacheKey)
    }

    func start(_ song: Song, library: LibraryStore) async {
        guard !active.contains(song.cacheKey) else { return }
        active.insert(song.cacheKey)
        defer { active.remove(song.cacheKey) }

        do {
            let url = try await CoreBridge.shared.download(song, to: library.downloadsDirectory)
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            library.registerDownload(song, file: url, bytes: UInt64(size))
        } catch {
            errorText = error.localizedDescription
        }
    }
}

import Foundation

enum SongSource: String, Codable, CaseIterable {
    case yandex
    case open
    case local

    var label: String {
        switch self {
        case .yandex: "Яндекс"
        case .open: "Открытые каталоги"
        case .local: "Скачано"
        }
    }
}

struct Song: Identifiable, Codable, Hashable {
    var id: String
    var title: String
    var artists: [String]
    var album: String?
    var duration: TimeInterval
    var artwork: String?
    var source: SongSource
    var streamURL: String?
    var available: Bool = true

    var artistLine: String {
        artists.isEmpty ? "Неизвестный исполнитель" : artists.joined(separator: ", ")
    }

    var cacheKey: String { "\(source.rawValue):\(id)" }

    var durationText: String {
        guard duration > 0 else { return "--:--" }
        return Self.format(duration)
    }

    static func format(_ value: TimeInterval) -> String {
        let total = Int(value.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

struct PlaylistCard: Identifiable, Hashable {
    var id: String
    var title: String
    var subtitle: String?
    var artwork: String?
    var trackCount: Int
    var source: SongSource
}

struct SearchResult {
    var songs: [Song]
    var playlists: [PlaylistCard]
    var sources: [String]
    var failure: String?
    var fromCache: Bool

    static let empty = SearchResult(songs: [], playlists: [], sources: [], failure: nil, fromCache: false)
}

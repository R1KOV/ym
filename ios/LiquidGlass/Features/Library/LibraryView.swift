import SwiftUI

struct LibraryView: View {
    var openPlayer: () -> Void

    private enum Mode: String, CaseIterable {
        case liked = "Мне нравится"
        case playlists = "Плейлисты"
        case downloaded = "Скачано"
    }

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var engine: AudioEngine
    @EnvironmentObject private var library: LibraryStore
    @StateObject private var downloads = DownloadCenter()
    @State private var mode: Mode = .liked
    @State private var confirmClear = false

    @State private var likedSongs: [Song] = []
    @State private var playlists: [PlaylistCard] = []
    @State private var loading = false
    @State private var errorText: String?

    private var songs: [Song] {
        mode == .downloaded ? library.downloads : likedSongs
    }

    var body: some View {
        VStack(spacing: 14) {
            header
            picker
            if mode == .playlists {
                playlistContent
            } else if songs.isEmpty {
                empty
            } else {
                list
            }
        }
        .padding(.top, 64)
        .task(id: mode) { await load() }
        .confirmationDialog("Удалить все скачанные треки?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) { library.removeAllDownloads() }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Медиатека")
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.5))
            }
            Spacer()
            if mode == .downloaded && !library.downloads.isEmpty {
                Button { confirmClear = true } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
            }
            if loading { ProgressView().tint(settings.accent).scaleEffect(0.8) }
        }
        .padding(.horizontal, Metrics.screenPadding)
    }

    private var subtitle: String {
        switch mode {
        case .liked: "\(likedSongs.count) треков из Яндекса"
        case .playlists: "\(playlists.count) подборок"
        case .downloaded: "\(library.downloads.count) треков · \(byteText(library.storageBytes()))"
        }
    }

    private var picker: some View {
        HStack(spacing: 4) {
            ForEach(Mode.allCases, id: \.self) { item in
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { mode = item }
                } label: {
                    Text(item.rawValue)
                        .font(.system(size: 11.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(mode == item ? settings.accent.opacity(0.9) : .clear)
                        )
                        .foregroundStyle(mode == item ? .black.opacity(0.8) : .white.opacity(0.6))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .glass(radius: 16, intensity: settings.blurIntensity, shadow: false)
        .padding(.horizontal, Metrics.screenPadding)
    }

    private var empty: some View {
        VStack(spacing: 11) {
            Spacer()
            Image(systemName: mode == .downloaded ? "arrow.down.circle" : "heart")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(.white.opacity(0.28))
            Text(mode == .downloaded ? "Пока ничего не скачано" : emptyTitle)
                .font(.system(size: 15, weight: .semibold))
            Text(mode == .downloaded
                 ? "Скачанные треки доступны офлайн и не требуют сети"
                 : emptyHint)
                .font(.system(size: 12.5))
                .foregroundStyle(.white.opacity(0.45))
                .multilineTextAlignment(.center)
            Spacer()
        }
        .padding(.horizontal, 40)
    }

    private var emptyTitle: String {
        settings.yandexToken.isEmpty ? "Войдите в Яндекс ID" : "Здесь пока пусто"
    }

    private var emptyHint: String {
        settings.yandexToken.isEmpty
            ? "Настройки → «Войти через Яндекс ID», чтобы видеть лайки и плейлисты"
            : "Ставьте лайки в плеере — они появятся здесь"
    }

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 4) {
                if let errorText {
                    Text(errorText)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.orange.opacity(0.9))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(songs) { song in
                    SongRow(
                        song: song,
                        isFavorite: mode == .liked || library.isFavorite(song),
                        isDownloading: downloads.isActive(song),
                        isDownloaded: library.downloads.contains { $0.cacheKey == song.cacheKey },
                        onPlay: {
                            engine.play(song, in: songs)
                            openPlayer()
                        },
                        onFavorite: {
                            if mode == .liked {
                                unlike(song)
                            } else {
                                library.toggleFavorite(song)
                            }
                        },
                        onDownload: { Task { await downloads.start(song, library: library) } }
                    )
                    .contextMenu {
                        if mode == .downloaded {
                            Button(role: .destructive) { library.removeDownload(song) } label: {
                                Label("Удалить файл", systemImage: "trash")
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, Metrics.screenPadding)
            .padding(.bottom, 150)
        }
    }

    private var playlistContent: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                if let errorText {
                    Text(errorText)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.orange.opacity(0.9))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(playlists) { playlist in
                    Button { openPlaylist(playlist) } label: {
                        HStack(spacing: 12) {
                            ArtworkView(url: playlist.artwork, radius: 14, seed: playlist.id)
                                .frame(width: 54, height: 54)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(playlist.title)
                                    .font(.system(size: 14.5, weight: .semibold))
                                    .lineLimit(1)
                                Text("\(playlist.trackCount) треков")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.white.opacity(0.5))
                            }
                            Spacer()
                            Image(systemName: "play.fill")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(settings.accent)
                                .frame(width: 34, height: 34)
                                .background(Circle().fill(settings.accent.opacity(0.14)))
                        }
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                }
                if playlists.isEmpty && !loading && errorText == nil {
                    Text("Плейлистов не нашлось")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.white.opacity(0.4))
                        .padding(.top, 40)
                }
            }
            .padding(.horizontal, Metrics.screenPadding)
            .padding(.bottom, 150)
        }
    }

    private func load() async {
        errorText = nil
        guard !settings.yandexToken.isEmpty else {
            likedSongs = library.favorites
            return
        }
        loading = true
        defer { loading = false }
        do {
            switch mode {
            case .liked:
                likedSongs = try await CoreBridge.shared.likedTracks()
            case .playlists:
                let mine = try await CoreBridge.shared.userPlaylists()
                if mine.isEmpty {
                    playlists = try await CoreBridge.shared.dailyPicks()
                } else {
                    playlists = mine
                }
            case .downloaded:
                break
            }
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func unlike(_ song: Song) {
        likedSongs.removeAll { $0.cacheKey == song.cacheKey }
        Task { try? await CoreBridge.shared.setLiked(song, liked: false) }
    }

    private func openPlaylist(_ playlist: PlaylistCard) {
        Task {
            guard let tracks = try? await CoreBridge.shared.playlistTracks(id: playlist.id),
                  let first = tracks.first else { return }
            engine.play(first, in: tracks)
            openPlayer()
        }
    }

    private func byteText(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}

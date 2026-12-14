import SwiftUI

struct LibraryView: View {
    var openPlayer: () -> Void

    private enum Mode: String, CaseIterable {
        case downloads = "Скачано"
        case favorites = "Избранное"
    }

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var engine: AudioEngine
    @EnvironmentObject private var library: LibraryStore
    @StateObject private var downloads = DownloadCenter()
    @State private var mode: Mode = .downloads
    @State private var confirmClear = false

    private var songs: [Song] { mode == .downloads ? library.downloads : library.favorites }

    var body: some View {
        VStack(spacing: 14) {
            header
            picker
            if songs.isEmpty {
                empty
            } else {
                list
            }
        }
        .padding(.top, 64)
        .confirmationDialog("Удалить все скачанные треки?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) { library.removeAllDownloads() }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Библиотека")
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                Text("\(library.downloads.count) треков · \(byteText(library.storageBytes()))")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.5))
            }
            Spacer()
            if !library.downloads.isEmpty {
                Button { confirmClear = true } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, Metrics.screenPadding)
    }

    private var picker: some View {
        HStack(spacing: 4) {
            ForEach(Mode.allCases, id: \.self) { item in
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { mode = item }
                } label: {
                    Text(item.rawValue)
                        .font(.system(size: 12.5, weight: .semibold))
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
            Image(systemName: mode == .downloads ? "arrow.down.circle" : "heart")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(.white.opacity(0.28))
            Text(mode == .downloads ? "Пока ничего не скачано" : "Избранное пустое")
                .font(.system(size: 15, weight: .semibold))
            Text(mode == .downloads
                 ? "Скачанные треки доступны офлайн и не требуют сети"
                 : "Отмечайте треки сердечком в поиске")
                .font(.system(size: 12.5))
                .foregroundStyle(.white.opacity(0.45))
                .multilineTextAlignment(.center)
            Spacer()
        }
        .padding(.horizontal, 40)
    }

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 4) {
                ForEach(songs) { song in
                    SongRow(
                        song: song,
                        isFavorite: library.isFavorite(song),
                        isDownloading: downloads.isActive(song),
                        isDownloaded: library.downloads.contains { $0.cacheKey == song.cacheKey },
                        onPlay: {
                            engine.play(song, in: songs)
                            openPlayer()
                        },
                        onFavorite: { library.toggleFavorite(song) },
                        onDownload: { Task { await downloads.start(song, library: library) } }
                    )
                    .contextMenu {
                        if mode == .downloads {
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

    private func byteText(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}

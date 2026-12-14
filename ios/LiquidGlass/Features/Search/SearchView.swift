import SwiftUI

struct SearchView: View {
    var openPlayer: () -> Void

    private enum Filter: String, CaseIterable, Identifiable {
        case all, yandex, open
        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: "Все"
            case .yandex: "Яндекс"
            case .open: "Открытые"
            }
        }
    }

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var engine: AudioEngine
    @EnvironmentObject private var library: LibraryStore
    @StateObject private var downloads = DownloadCenter()

    @State private var query = ""
    @State private var result = SearchResult.empty
    @State private var loading = false
    @State private var filter: Filter = .all
    @State private var task: Task<Void, Never>?
    @FocusState private var focused: Bool

    private var visibleSongs: [Song] {
        switch filter {
        case .all: result.songs
        case .yandex: result.songs.filter { $0.source == .yandex || $0.source == .local }
        case .open: result.songs.filter { $0.source == .open || $0.source == .local }
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            searchField
            controls
            content
        }
        .padding(.top, 64)
        .onChange(of: filter) { _, _ in
            if !query.isEmpty { run(immediately: true) }
        }
    }

    private var searchField: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white.opacity(0.5))
            TextField("Трек, исполнитель, альбом", text: $query)
                .focused($focused)
                .font(.system(size: 15))
                .submitLabel(.search)
                .onSubmit { run(immediately: true) }
                .onChange(of: query) { _, _ in run(immediately: false) }
            if !query.isEmpty {
                Button { query = ""; result = .empty } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.white.opacity(0.45))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 46)
        .glass(radius: 16, intensity: settings.blurIntensity, shadow: false)
        .padding(.horizontal, Metrics.screenPadding)
    }

    private var controls: some View {
        HStack(spacing: 8) {
            ForEach(Filter.allCases) { item in
                Button {
                    filter = item
                } label: {
                    Text(item.title)
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            Capsule().fill(
                                filter == item ? settings.accent.opacity(0.9) : .white.opacity(0.08)
                            )
                        )
                        .foregroundStyle(filter == item ? .black.opacity(0.8) : .white.opacity(0.7))
                }
                .buttonStyle(.plain)
            }
            Spacer()
            if loading { ProgressView().tint(settings.accent).scaleEffect(0.8) }
        }
        .padding(.horizontal, Metrics.screenPadding)
    }

    @ViewBuilder
    private var content: some View {
        if query.isEmpty {
            emptyState
        } else if visibleSongs.isEmpty && !loading {
            VStack(spacing: 10) {
                Spacer()
                Image(systemName: "waveform.badge.magnifyingglass")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(.white.opacity(0.3))
                Text("Ничего не нашлось")
                    .font(.system(size: 15, weight: .semibold))
                Text("Попробуйте другой запрос или включите прокси в настройках")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.white.opacity(0.5))
                    .multilineTextAlignment(.center)
                Spacer()
            }
            .padding(.horizontal, 40)
        } else {
            list
        }
    }

    private var emptyState: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Быстрый старт")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.45))
                ForEach(["liquid drum and bass", "ambient", "jazz trio", "synthwave"], id: \.self) { term in
                    Button { query = term; run(immediately: true) } label: {
                        HStack {
                            Image(systemName: "arrow.up.left")
                                .font(.system(size: 11.5, weight: .bold))
                            Text(term)
                                .font(.system(size: 14))
                            Spacer()
                        }
                        .foregroundStyle(.white.opacity(0.8))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .glass(radius: 15, intensity: settings.blurIntensity, shadow: false)
                    }
                    .buttonStyle(.plain)
                }
                if !result.sources.isEmpty {
                    Text(result.sources.joined(separator: " · "))
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.35))
                }
            }
            .padding(.horizontal, Metrics.screenPadding)
            .padding(.bottom, 140)
        }
    }

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 4) {
                if let failure = result.failure {
                    Text(failure)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.orange.opacity(0.9))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.bottom, 6)
                }
                if !result.sources.isEmpty {
                    Text("Источники: \(result.sources.prefix(3).joined(separator: ", "))")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.35))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(visibleSongs) { song in
                    SongRow(
                        song: song,
                        isFavorite: library.isFavorite(song),
                        isDownloading: downloads.isActive(song),
                        isDownloaded: library.downloads.contains { $0.cacheKey == song.cacheKey },
                        onPlay: {
                            engine.play(song, in: visibleSongs)
                            openPlayer()
                        },
                        onFavorite: { library.toggleFavorite(song) },
                        onDownload: { Task { await downloads.start(song, library: library) } }
                    )
                }
            }
            .padding(.horizontal, Metrics.screenPadding)
            .padding(.bottom, 150)
        }
    }

    private func run(immediately: Bool) {
        task?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            result = .empty
            loading = false
            return
        }
        loading = true
        task = Task {
            if !immediately {
                try? await Task.sleep(nanoseconds: 320_000_000)
            }
            guard !Task.isCancelled else { return }
            do {
                let found = try await CoreBridge.shared.search(trimmed, source: filter.rawValue)
                guard !Task.isCancelled else { return }
                result = found
            } catch {
                result = SearchResult(
                    songs: CoreBridge.shared.cachedSearch(trimmed),
                    playlists: [],
                    sources: [],
                    failure: error.localizedDescription,
                    fromCache: true
                )
            }
            loading = false
        }
    }
}

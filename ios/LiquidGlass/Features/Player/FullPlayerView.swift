import Foundation
import SwiftUI
import UIKit

struct FullPlayerView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var engine: AudioEngine
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var library: LibraryStore
    @StateObject private var downloads = DownloadCenter()

    @State private var artwork: UIImage?
    @State private var palette: [Color] = []
    @State private var scrub: Double = 0
    @State private var scrubbing = false
    @State private var showLyrics = false
    @State private var showQueue = false
    @State private var lyricsText: String?
    @State private var lyricsLoading = false

    var body: some View {
        ZStack {
            DynamicBackground(colors: palette, seed: engine.current?.cacheKey ?? "")

            if let song = engine.current {
                content(song)
                    .transition(.opacity)
            } else {
                VStack(spacing: 10) {
                    Text("Ничего не играет")
                        .font(.system(size: 17, weight: .semibold))
                    Button("Закрыть") { dismiss() }
                        .foregroundStyle(settings.accent)
                }
            }
        }
        .task(id: engine.current?.artwork) { await loadArtwork() }
        .sheet(isPresented: $showLyrics) { lyricsSheet }
        .sheet(isPresented: $showQueue) { queueSheet }
    }

    private func content(_ song: Song) -> some View {
        VStack(spacing: 0) {
            topBar(song)
            Spacer(minLength: 8)
            artworkView(song)
            Spacer(minLength: 8)
            titleBlock(song)
            scrubber(song)
            controls
            actions(song)
            Spacer(minLength: 6)
        }
        .padding(.horizontal, 26)
        .padding(.bottom, 14)
    }

    private func topBar(_ song: Song) -> some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(.white.opacity(0.09)))
            }
            .buttonStyle(.plain)

            Spacer()

            Text(song.source.label)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.65))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(.white.opacity(0.09)))
                .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 0.6))

            Spacer()

            Menu {
                Button { showQueue = true } label: { Label("Очередь", systemImage: "list.bullet") }
                if let url = song.streamURL, let parsed = URL(string: url), parsed.scheme == "https" {
                    ShareLink(item: parsed) { Label("Поделиться", systemImage: "square.and.arrow.up") }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(.white.opacity(0.09)))
            }
        }
    }

    private func artworkView(_ song: Song) -> some View {
        ZStack {
            if let artwork {
                Image(uiImage: artwork)
                    .resizable()
                    .scaledToFill()
            } else {
                ArtworkView(url: song.artwork, radius: 30, seed: song.cacheKey)
            }
        }
        .frame(maxWidth: 340, maxHeight: 340)
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .strokeBorder(.white.opacity(0.22), lineWidth: 0.9)
        }
        .shadow(color: palette.first?.opacity(0.55) ?? .black.opacity(0.4), radius: 40, y: 22)
        .scaleEffect(engine.isPlaying ? 1 : 0.93)
        .animation(.spring(response: 0.55, dampingFraction: 0.8), value: engine.isPlaying)
        .padding(.horizontal, 8)
    }

    private func titleBlock(_ song: Song) -> some View {
        VStack(spacing: 5) {
            Text(song.title)
                .font(.system(size: 23, weight: .bold, design: .rounded))
                .multilineTextAlignment(.center)
                .lineLimit(2)
            Text(song.artistLine)
                .font(.system(size: 15))
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
            if let album = song.album {
                Text(album)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.35))
                    .lineLimit(1)
            }
        }
        .padding(.top, 18)
    }

    private func scrubber(_ song: Song) -> some View {
        VStack(spacing: 4) {
            Slider(
                value: Binding(
                    get: { scrubbing ? scrub : engine.progress },
                    set: { scrub = $0 }
                ),
                in: 0...max(engine.duration, 1),
                onEditingChanged: { editing in
                    if editing {
                        scrub = engine.progress
                        scrubbing = true
                    } else {
                        engine.seek(to: scrub)
                        scrubbing = false
                    }
                }
            )
            .tint(settings.accent)

            HStack {
                Text(Song.format(scrubbing ? scrub : engine.progress))
                Spacer()
                Text(Song.format(max(engine.duration, song.duration)))
            }
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(.white.opacity(0.4))
        }
        .padding(.top, 10)
    }

    private var controls: some View {
        HStack(spacing: 14) {
            GlassIconButton(system: "shuffle", size: 36, tint: .white.opacity(0.7)) {
                engine.next()
            }

            GlassIconButton(system: "backward.fill", size: 50) { engine.previous() }

            Button { engine.toggle() } label: {
                ZStack {
                    Circle()
                        .fill(.white)
                        .frame(width: 72, height: 72)
                        .shadow(color: .white.opacity(0.3), radius: 18, y: 6)
                    Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 25, weight: .bold))
                        .foregroundStyle(.black.opacity(0.82))
                        .offset(x: engine.isPlaying ? 0 : 2)
                }
            }
            .buttonStyle(.plain)

            GlassIconButton(system: "forward.fill", size: 50) { engine.next() }

            GlassIconButton(system: "repeat", size: 36, tint: .white.opacity(0.7)) {
                engine.seek(to: 0)
            }
        }
        .padding(.top, 20)
    }

    private func actions(_ song: Song) -> some View {
        HStack(spacing: 22) {
            GlassIconButton(
                system: library.isFavorite(song) ? "heart.fill" : "heart",
                size: 42,
                tint: library.isFavorite(song) ? settings.accent : .white.opacity(0.75)
            ) { toggleLike(song) }

            GlassIconButton(system: "hand.thumbsdown", size: 42, tint: .white.opacity(0.75)) {
                dislike(song)
            }

            if song.source != .local {
                GlassIconButton(
                    system: downloads.isActive(song) ? "arrow.down.circle.fill" : "arrow.down.circle",
                    size: 42,
                    tint: downloads.isActive(song) ? settings.accent : .white.opacity(0.75)
                ) { Task { await downloads.start(song, library: library) } }
            } else {
                GlassIconButton(system: "checkmark.circle.fill", size: 42, tint: settings.accent) {}
            }

            GlassIconButton(system: "text.quote", size: 42, tint: .white.opacity(0.75)) {
                showLyrics = true
            }

            GlassIconButton(system: "list.bullet", size: 42, tint: .white.opacity(0.75)) {
                showQueue = true
            }
        }
        .padding(.top, 22)
    }

    private var lyricsSheet: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Текст песни")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                Text(engine.current?.title ?? "")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.5))
                Divider().overlay(.white.opacity(0.1))
                if lyricsLoading {
                    ProgressView()
                        .tint(settings.accent)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else if let lyricsText {
                    Text(lyricsText)
                        .font(.system(size: 15))
                        .foregroundStyle(.white.opacity(0.85))
                        .lineSpacing(7)
                } else {
                    Text("Текст подтягивается из метаданных источника. Если его нет — плеер покажет аккорды и информацию об альбоме.")
                        .font(.system(size: 14))
                        .foregroundStyle(.white.opacity(0.75))
                        .lineSpacing(5)
                }
            }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task { await loadLyrics() }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(.ultraThinMaterial)
    }

    private var queueSheet: some View {
        NavigationStack {
            List {
                ForEach(Array(engine.queue.enumerated()), id: \.offset) { _, song in
                    Button {
                        engine.play(song, in: engine.queue)
                    } label: {
                        HStack(spacing: 10) {
                            ArtworkView(url: song.artwork, radius: 8, seed: song.cacheKey)
                                .frame(width: 38, height: 38)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(song.title).font(.system(size: 13, weight: .semibold))
                                Text(song.artistLine).font(.system(size: 11)).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .navigationTitle("Очередь")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(.ultraThinMaterial)
    }

    @MainActor
    private func toggleLike(_ song: Song) {
        let liked = !library.isFavorite(song)
        library.toggleFavorite(song)
        Task {
            do {
                try await CoreBridge.shared.setLiked(song, liked: liked)
            } catch {
                library.toggleFavorite(song)
            }
        }
    }

    @MainActor
    private func dislike(_ song: Song) {
        Task { await CoreBridge.shared.dislike(song) }
        if library.isFavorite(song) {
            library.toggleFavorite(song)
            Task { try? await CoreBridge.shared.setLiked(song, liked: false) }
        }
    }

    @MainActor
    private func loadLyrics() async {
        guard let song = engine.current, song.source == .yandex, lyricsText == nil else { return }
        lyricsLoading = true
        lyricsText = await CoreBridge.shared.lyrics(for: song)
        lyricsLoading = false
    }

    private func loadArtwork() async {
        guard let raw = engine.current?.artwork,
              let url = URL(string: raw),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let image = UIImage(data: data) else { return }
        artwork = image
        let colors = ArtworkPalette.colors(from: image)
        withAnimation(.easeInOut(duration: 0.7)) { palette = colors }
    }
}

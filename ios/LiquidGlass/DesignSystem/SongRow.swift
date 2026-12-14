import SwiftUI

struct SongRow: View {
    let song: Song
    var isFavorite: Bool = false
    var isDownloading: Bool = false
    var isDownloaded: Bool = false
    var onPlay: () -> Void = {}
    var onFavorite: () -> Void = {}
    var onDownload: () -> Void = {}

    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onPlay) {
                ArtworkView(url: song.artwork, radius: 13, seed: song.cacheKey)
                    .frame(width: 52, height: 52)
                    .overlay {
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill(.black.opacity(0.18))
                        Image(systemName: "play.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white.opacity(0.92))
                    }
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 3) {
                Text(song.title)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(song.artistLine)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                    Text("·")
                        .foregroundStyle(.white.opacity(0.3))
                    Text(song.source.label)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(settings.accent.opacity(0.9))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(settings.accent.opacity(0.14)))
                }
            }

            Spacer(minLength: 4)

            Text(song.durationText)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(.white.opacity(0.4))

            Menu {
                Button(action: onFavorite) {
                    Label(isFavorite ? "Убрать из избранного" : "В избранное",
                          systemImage: isFavorite ? "heart.slash" : "heart")
                }
                if !isDownloaded && song.source != .local {
                    Button(action: onDownload) {
                        Label(isDownloading ? "Скачивается…" : "Скачать", systemImage: "arrow.down.circle")
                    }
                    .disabled(isDownloading)
                }
                if let url = song.streamURL, let parsed = URL(string: url), parsed.scheme == "https" {
                    ShareLink(item: parsed) { Label("Поделиться", systemImage: "square.and.arrow.up") }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
                    .frame(width: 30, height: 40)
                    .contentShape(Rectangle())
            }
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
        .onTapGesture(perform: onPlay)
    }
}

struct SectionHeader: View {
    let title: String
    var trailing: String?
    var action: (() -> Void)?

    var body: some View {
        HStack {
            Text(title)
                .font(.system(size: 19, weight: .bold, design: .rounded))
            Spacer()
            if let trailing, let action {
                Button(trailing, action: action)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
        .padding(.horizontal, 2)
    }
}

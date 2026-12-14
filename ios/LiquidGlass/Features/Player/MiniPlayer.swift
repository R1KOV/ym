import SwiftUI

/// Compact player that floats directly above the tab bar.
struct MiniPlayer: View {
    let song: Song
    var open: () -> Void

    @EnvironmentObject private var engine: AudioEngine
    @EnvironmentObject private var settings: AppSettings
    @GestureState private var drag: CGFloat = 0

    private var fraction: Double {
        guard engine.duration > 0 else { return 0 }
        return min(max(engine.progress / engine.duration, 0), 1)
    }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { proxy in
                Capsule()
                    .fill(settings.accent)
                    .frame(width: max(4, proxy.size.width * fraction))
            }
            .frame(height: 2)
            .padding(.horizontal, 10)

            HStack(spacing: 11) {
                ArtworkView(url: song.artwork, radius: 10, seed: song.cacheKey)
                    .frame(width: 40, height: 40)

                VStack(alignment: .leading, spacing: 1) {
                    Text(song.title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .lineLimit(1)
                    Text(song.artistLine)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                GlassIconButton(
                    system: engine.isPlaying ? "pause.fill" : "play.fill",
                    size: 36,
                    filled: true,
                    action: { engine.toggle() }
                )

                Button(action: { engine.stop() }) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white.opacity(0.65))
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
        .glass(radius: 20, intensity: settings.blurIntensity, shadow: true)
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
        .offset(y: min(0, drag))
        .gesture(
            DragGesture()
                .updating($drag) { value, state, _ in
                    state = value.translation.height
                }
                .onEnded { value in
                    if value.translation.height < -28 { open() }
                }
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Сейчас играет: \(song.title), \(song.artistLine)")
    }
}

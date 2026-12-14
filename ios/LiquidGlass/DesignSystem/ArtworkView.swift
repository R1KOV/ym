import Foundation
import SwiftUI
import UIKit

/// Remote cover with a deterministic gradient placeholder and disk cache.
struct ArtworkView: View {
    let url: String?
    var radius: CGFloat = 14
    var seed: String = ""

    @State private var image: UIImage?

    private var placeholderColors: [Color] {
        let hash = abs(seed.hashValue)
        return [
            Color(hex: Palette.accents[hash % Palette.accents.count].hex).opacity(0.85),
            Color(hex: Palette.accents[(hash / 7 + 2) % Palette.accents.count].hex).opacity(0.55),
        ]
    }

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                LinearGradient(colors: placeholderColors, startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "waveform")
                    .font(.system(size: radius * 0.9, weight: .light))
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(.white.opacity(0.14), lineWidth: 0.7)
        }
        .task(id: url) { await load() }
    }

    @MainActor
    private func load() async {
        guard let url, let parsed = URL(string: url), image == nil else { return }
        if let cached = await ImageCache.shared.image(for: parsed) {
            image = cached
            return
        }
        guard let (data, _) = try? await URLSession.shared.data(from: parsed),
              let decoded = UIImage(data: data) else { return }
        await ImageCache.shared.store(decoded, for: parsed)
        image = decoded
    }
}

actor ImageCache {
    static let shared = ImageCache()
    private let memory = NSCache<NSURL, UIImage>()

    func image(for url: URL) -> UIImage? {
        memory.object(forKey: url as NSURL)
    }

    func store(_ image: UIImage, for url: URL) {
        memory.setObject(image, forKey: url as NSURL)
    }
}

import CoreGraphics
import SwiftUI
import UIKit

/// Pulls a handful of dominant, saturated colors out of cover art so the
/// full-screen player can bloom into it.
enum ArtworkPalette {
    static func colors(from image: UIImage, limit: Int = 4) -> [Color] {
        guard let cgImage = image.cgImage else { return [] }
        let side = 24
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(
            data: &pixels,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: side * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return [] }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))

        var buckets: [Int: (count: Int, r: Int, g: Int, b: Int)] = [:]
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let alpha = Int(pixels[index + 3])
            if alpha < 40 { continue }
            let r = Int(pixels[index])
            let g = Int(pixels[index + 1])
            let b = Int(pixels[index + 2])
            let key = (r >> 5) << 6 | (g >> 5) << 3 | (b >> 5)
            var bucket = buckets[key] ?? (0, 0, 0, 0)
            bucket.count += 1
            bucket.r += r
            bucket.g += g
            bucket.b += b
            buckets[key] = bucket
        }

        let ranked = buckets.values
            .filter { $0.count > 4 }
            .sorted { $0.count > $1.count }
            .prefix(limit * 2)

        var output: [Color] = []
        for bucket in ranked {
            let base = UIColor(
                red: CGFloat(bucket.r) / CGFloat(bucket.count) / 255,
                green: CGFloat(bucket.g) / CGFloat(bucket.count) / 255,
                blue: CGFloat(bucket.b) / CGFloat(bucket.count) / 255,
                alpha: 1
            )
            var hue: CGFloat = 0
            var saturation: CGFloat = 0
            var brightness: CGFloat = 0
            guard base.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil) else {
                continue
            }
            if brightness < 0.08 { continue }
            let adjusted = UIColor(
                hue: hue,
                saturation: min(1, saturation * 1.35 + 0.12),
                brightness: min(0.92, max(0.42, brightness * 1.1)),
                alpha: 1
            )
            if output.contains(where: { $0.uiColor.isSimilar(to: adjusted) }) { continue }
            output.append(Color(adjusted))
            if output.count == limit { break }
        }
        return output
    }
}

private extension UIColor {
    func isSimilar(to other: UIColor) -> Bool {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return abs(r1 - r2) + abs(g1 - g2) + abs(b1 - b2) < 0.22
    }
}

/// Slow, breathing bloom behind the player. Never intercepts touches.
struct DynamicBackground: View {
    let colors: [Color]
    var seed: String = ""

    var body: some View {
        ZStack {
            Color(hex: "#06070B")
            if colors.isEmpty {
                Circle().fill(Color(hex: "#2C3B63")).blur(radius: 120).offset(x: -60, y: -160)
                Circle().fill(Color(hex: "#41305C")).blur(radius: 140).offset(x: 80, y: 180)
            } else {
                PhaseAnimator([0.0, 1.0], trigger: seed) { phase in
                    ZStack {
                        ForEach(Array(colors.enumerated()), id: \.offset) { index, color in
                            Circle()
                                .fill(color.opacity(0.62))
                                .frame(width: 360, height: 360)
                                .blur(radius: 110)
                                .offset(
                                    x: cos(Double(index) * 2.1 + phase * 1.8) * 130,
                                    y: sin(Double(index) * 1.7 + phase * 2.4) * 260
                                )
                        }
                    }
                } animation: { phase in
                    .easeInOut(duration: 9).repeatForever(autoreverses: true)
                }
            }
            LinearGradient(
                colors: [.black.opacity(0.10), .black.opacity(0.55)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

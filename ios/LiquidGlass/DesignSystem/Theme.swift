import SwiftUI
import UIKit

/// Accent palette + shared geometry. Kept tiny on purpose: one source of truth
/// for the whole app so the customization screen stays declarative.
enum Palette {
    struct Swatch: Identifiable, Hashable {
        let id: String
        let hex: String
        let name: String
    }

    static let accents: [Swatch] = [
        .init(id: "ice", hex: "#6EA8FF", name: "Лёд"),
        .init(id: "mint", hex: "#5FE3C0", name: "Мята"),
        .init(id: "violet", hex: "#B18CFF", name: "Ультрафиолет"),
        .init(id: "pink", hex: "#FF8FC7", name: "Розовый лёд"),
        .init(id: "amber", hex: "#FFC66E", name: "Янтарь"),
        .init(id: "coral", hex: "#FF8A6E", name: "Коралл"),
        .init(id: "steel", hex: "#A9B4C2", name: "Сталь"),
    ]

    static let fallback = accents[0]

    static func color(for hex: String) -> Color {
        Color(hex: hex)
    }
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# ")).uppercased()
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let r, g, b, a: Double
        switch cleaned.count {
        case 8:
            r = Double((value >> 24) & 0xFF) / 255
            g = Double((value >> 16) & 0xFF) / 255
            b = Double((value >> 8) & 0xFF) / 255
            a = Double(value & 0xFF) / 255
        case 6:
            r = Double((value >> 16) & 0xFF) / 255
            g = Double((value >> 8) & 0xFF) / 255
            b = Double(value & 0xFF) / 255
            a = 1
        default:
            r = 0.43; g = 0.66; b = 1; a = 1
        }
        self.init(.sRGB, red: r, green: g, blue: b, opacity: a)
    }

    var uiColor: UIColor { UIColor(self) }
}

enum Metrics {
    static let screenPadding: CGFloat = 20
    static let cardRadius: CGFloat = 26
    static let barRadius: CGFloat = 30
    static let tabBarHeight: CGFloat = 62
    static let miniPlayerHeight: CGFloat = 60
}

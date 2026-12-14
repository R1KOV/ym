import Foundation
import SwiftUI

enum AppTab: String, CaseIterable, Identifiable, Codable {
    case home
    case search
    case library
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: "Главная"
        case .search: "Поиск"
        case .library: "Библиотека"
        case .settings: "Настройки"
        }
    }

    var icon: String {
        switch self {
        case .home: "sparkles"
        case .search: "magnifyingglass"
        case .library: "square.stack"
        case .settings: "slider.horizontal.3"
        }
    }
}

@MainActor
final class AppSettings: ObservableObject {
    private let defaults = UserDefaults.standard

    @Published var accentHex: String {
        didSet { defaults.set(accentHex, forKey: "accentHex") }
    }
    @Published var blurIntensity: Double {
        didSet { defaults.set(blurIntensity, forKey: "blurIntensity") }
    }
    @Published var hiddenTabs: Set<AppTab> {
        didSet { defaults.set(hiddenTabs.map(\.rawValue), forKey: "hiddenTabs") }
    }
    @Published var reduceMotion: Bool {
        didSet { defaults.set(reduceMotion, forKey: "reduceMotion") }
    }

    @Published var proxyEnabled: Bool {
        didSet { defaults.set(proxyEnabled, forKey: "proxyEnabled") }
    }
    @Published var proxySocks: Bool {
        didSet { defaults.set(proxySocks, forKey: "proxySocks") }
    }
    @Published var proxyHost: String {
        didSet { defaults.set(proxyHost, forKey: "proxyHost") }
    }
    @Published var proxyPort: String {
        didSet { defaults.set(proxyPort, forKey: "proxyPort") }
    }
    @Published var proxyUser: String {
        didSet { defaults.set(proxyUser, forKey: "proxyUser") }
    }
    @Published var proxyPassword: String {
        didSet { defaults.set(proxyPassword, forKey: "proxyPassword") }
    }

    @Published var yandexToken: String {
        didSet { defaults.set(yandexToken, forKey: "yandexToken") }
    }
    @Published var githubToken: String {
        didSet { defaults.set(githubToken, forKey: "githubToken") }
    }
    @Published var cacheTTLSeconds: Double {
        didSet { defaults.set(cacheTTLSeconds, forKey: "cacheTTLSeconds") }
    }

    var accent: Color { Color(hex: accentHex) }

    var visibleTabs: [AppTab] {
        AppTab.allCases.filter { !hiddenTabs.contains($0) }
    }

    init() {
        accentHex = defaults.string(forKey: "accentHex") ?? Palette.fallback.hex
        let storedBlur = defaults.object(forKey: "blurIntensity") as? Double
        blurIntensity = storedBlur ?? 0.72
        let tabs = defaults.stringArray(forKey: "hiddenTabs") ?? []
        hiddenTabs = Set(tabs.compactMap(AppTab.init(rawValue:)))
        reduceMotion = defaults.bool(forKey: "reduceMotion")
        proxyEnabled = defaults.bool(forKey: "proxyEnabled")
        proxySocks = defaults.bool(forKey: "proxySocks")
        proxyHost = defaults.string(forKey: "proxyHost") ?? ""
        proxyPort = defaults.string(forKey: "proxyPort") ?? "1080"
        proxyUser = defaults.string(forKey: "proxyUser") ?? ""
        proxyPassword = defaults.string(forKey: "proxyPassword") ?? ""
        yandexToken = defaults.string(forKey: "yandexToken") ?? ""
        githubToken = defaults.string(forKey: "githubToken") ?? ""
        let ttl = defaults.object(forKey: "cacheTTLSeconds") as? Double
        cacheTTLSeconds = ttl ?? 43_200
    }
}

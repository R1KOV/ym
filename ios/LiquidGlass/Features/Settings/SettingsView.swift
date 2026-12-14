import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @State private var tokenDraft = ""
    @State private var binding = false
    @State private var bindMessage: String?
    @State private var cacheInfo: String = "…"
    @StateObject private var yandexAuth = YandexAuth()

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                Text("Настройки")
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                    .padding(.top, 64)

                appearance
                navigation
                network
                integrations
                storage
                about
            }
            .padding(.horizontal, Metrics.screenPadding)
            .padding(.bottom, 160)
        }
        .task { refreshCacheInfo() }
    }

    // MARK: Appearance

    private var appearance: some View {
        SettingsCard(title: "Внешний вид", icon: "paintpalette") {
            Text("Акцент")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.5))

            HStack(spacing: 10) {
                ForEach(Palette.accents) { swatch in
                    Button {
                        withAnimation(.easeInOut(duration: 0.25)) { settings.accentHex = swatch.hex }
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    } label: {
                        Circle()
                            .fill(Color(hex: swatch.hex))
                            .frame(width: 32, height: 32)
                            .overlay {
                                Circle().strokeBorder(.white.opacity(0.35), lineWidth: 0.7)
                                if settings.accentHex == swatch.hex {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(.black.opacity(0.75))
                                }
                            }
                            .shadow(color: Color(hex: swatch.hex).opacity(0.5), radius: 8)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(swatch.name)
                }
            }

            Divider().overlay(.white.opacity(0.1))

            HStack {
                Text("Стекло")
                    .font(.system(size: 13, weight: .medium))
                Spacer()
                Text("\(Int(settings.blurIntensity * 100))%")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.45))
            }
            Slider(value: $settings.blurIntensity, in: 0.15...1)
                .tint(settings.accent)

            Toggle("Меньше движения", isOn: $settings.reduceMotion)
                .font(.system(size: 13, weight: .medium))
                .tint(settings.accent)
        }
    }

    // MARK: Navigation

    private var navigation: some View {
        SettingsCard(title: "Вкладки", icon: "rectangle.split.3x1") {
            Text("Скрывайте лишнее — панель перестроится.")
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.45))
            ForEach(AppTab.allCases) { tab in
                let hidden = settings.hiddenTabs.contains(tab)
                Toggle(isOn: Binding(
                    get: { !hidden },
                    set: { show in
                        if show {
                            settings.hiddenTabs.remove(tab)
                        } else if settings.visibleTabs.count > 1 {
                            settings.hiddenTabs.insert(tab)
                        }
                    }
                )) {
                    Label(tab.title, systemImage: tab.icon)
                        .font(.system(size: 13, weight: .medium))
                }
                .tint(settings.accent)
            }
        }
    }

    // MARK: Network

    private var network: some View {
        SettingsCard(title: "Прокси и сеть", icon: "network") {
            Text("Для работы из-под VPN или в закрытых сетях поднимите локальный прокси (HTTP или SOCKS5). Весь трафик ядра пойдёт через него.")
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.45))
                .fixedSize(horizontal: false, vertical: true)

            Toggle("Использовать прокси", isOn: $settings.proxyEnabled)
                .font(.system(size: 13, weight: .medium))
                .tint(settings.accent)

            if settings.proxyEnabled {
                Picker("Тип", selection: $settings.proxySocks) {
                    Text("HTTP").tag(false)
                    Text("SOCKS5").tag(true)
                }
                .pickerStyle(.segmented)

                HStack(spacing: 8) {
                    TextField("host", text: $settings.proxyHost)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .settingsField()
                    TextField("port", text: $settings.proxyPort)
                        .keyboardType(.numberPad)
                        .frame(width: 74)
                        .settingsField()
                }
                TextField("логин (опционально)", text: $settings.proxyUser)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .settingsField()
                SecureField("пароль (опционально)", text: $settings.proxyPassword)
                    .settingsField()
            }
        }
    }

    // MARK: Integrations

    private var integrations: some View {
        SettingsCard(title: "Аккаунт Яндекс Музыки", icon: "person.badge.key") {
            Text("OAuth-токен хранится только в этом устройстве. Плюс-аккаунт открывает полные треки.")
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.45))

            Button {
                yandexAuth.signIn { token in bind(token) }
            } label: {
                HStack(spacing: 7) {
                    if yandexAuth.running {
                        ProgressView().scaleEffect(0.7).tint(.black)
                    } else {
                        Image(systemName: "person.crop.circle.badge.checkmark")
                    }
                    Text(yandexAuth.running ? "Открываем Яндекс…" : "Войти через Яндекс ID")
                }
                .font(.system(size: 13, weight: .semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background(Capsule().fill(settings.accent))
                .foregroundStyle(.black.opacity(0.82))
            }
            .buttonStyle(.plain)
            .disabled(yandexAuth.running || binding)

            if let error = yandexAuth.errorText {
                Text(error)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.orange.opacity(0.9))
            }

            SecureField("OAuth токен", text: $tokenDraft)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .settingsField()

            HStack(spacing: 8) {
                Button {
                    bindToken()
                } label: {
                    HStack(spacing: 6) {
                        if binding { ProgressView().scaleEffect(0.7).tint(.black) }
                        Text(binding ? "Проверяем…" : "Подключить")
                    }
                    .font(.system(size: 12.5, weight: .semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Capsule().fill(settings.accent))
                    .foregroundStyle(.black.opacity(0.8))
                }
                .buttonStyle(.plain)
                .disabled(tokenDraft.isEmpty || binding)

                if !settings.yandexToken.isEmpty {
                    Button("Выйти", role: .destructive) {
                        settings.yandexToken = ""
                        CoreBridge.shared.configure(with: settings)
                        bindMessage = nil
                    }
                    .font(.system(size: 12.5, weight: .semibold))
                }
            }

            if let bindMessage {
                Text(bindMessage)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.6))
            }

            Divider().overlay(.white.opacity(0.1))

            Text("GitHub token (поиск по коду)")
                .font(.system(size: 12.5, weight: .medium))
            SecureField("ghp_…", text: $settings.githubToken)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .settingsField()
            Text("Без токена открытый поиск работает по названиям репозиториев.")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.35))
        }
    }

    // MARK: Storage

    private var storage: some View {
        SettingsCard(title: "Кэш метаданных", icon: "internaldrive") {
            HStack {
                Text(cacheInfo)
                    .font(.system(size: 12.5, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.6))
                Spacer()
                Button("Очистить") {
                    CoreBridge.shared.clearCache()
                    refreshCacheInfo()
                }
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(settings.accent)
            }
        }
    }

    private var about: some View {
        SettingsCard(title: "О приложении", icon: "info.circle") {
            row("Версия", Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
            row("Ядро", "Rust + UniFFI")
            row("Лицензия", "MIT · без подписи")
            Text("Liquid Glass — независимый клиент. Скачанные файлы остаются у вас.")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.35))
        }
    }

    private func row(_ key: String, _ value: String) -> some View {
        HStack {
            Text(key).font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.55))
            Spacer()
            Text(value).font(.system(size: 12.5, weight: .medium))
        }
    }

    private func bind(_ token: String) {
        binding = true
        bindMessage = nil
        Task {
            defer { binding = false }
            do {
                settings.yandexToken = token
                CoreBridge.shared.configure(with: settings)
                let name = try await CoreBridge.shared.bindYandex(token: token)
                bindMessage = "Подключено: \(name)"
                tokenDraft = ""
            } catch {
                settings.yandexToken = ""
                CoreBridge.shared.configure(with: settings)
                bindMessage = error.localizedDescription
            }
        }
    }

    private func bindToken() {
        bind(tokenDraft.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private func refreshCacheInfo() {
        guard let status = CoreBridge.shared.status() else {
            cacheInfo = "ядро не подключено"
            return
        }
        cacheInfo = "\(status.cachedTracks) записей · \(ByteCountFormatter.string(fromByteCount: Int64(status.cacheBytes), countStyle: .file))"
    }
}

// MARK: - Building blocks

private struct SettingsCard<Content: View>: View {
    let title: String
    let icon: String
    @ViewBuilder var content: Content
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: icon)
                .font(.system(size: 12.5, weight: .bold))
                .foregroundStyle(.white.opacity(0.75))
            content
        }
        .padding(16)
        .glass(radius: 22, intensity: settings.blurIntensity, shadow: false)
    }
}

private extension View {
    func settingsField() -> some View {
        self
            .font(.system(size: 13))
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(.white.opacity(0.07))
            )
            .overlay {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(.white.opacity(0.12), lineWidth: 0.7)
            }
    }
}

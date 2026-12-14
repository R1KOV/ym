import SwiftUI
import UIKit

struct RootView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var engine: AudioEngine
    @EnvironmentObject private var library: LibraryStore
    @State private var tab: AppTab = .home
    @State private var playerOpen = false

    private var tabs: [AppTab] {
        let visible = settings.visibleTabs
        return visible.isEmpty ? [.home] : visible
    }

    private var glow: [Color] {
        [settings.accent.opacity(0.34), Color(hex: "#11162A"), Color(hex: "#05060A")]
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            background

            Group {
                switch tab {
                case .home: HomeView(select: { tab = $0 }, openPlayer: { playerOpen = true })
                case .search: SearchView(openPlayer: { playerOpen = true })
                case .library: LibraryView(openPlayer: { playerOpen = true })
                case .settings: SettingsView()
                }
            }
            .transition(.opacity.combined(with: .move(edge: .bottom)))
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if !playerOpen {
                bottomStack
                    .padding(.horizontal, 14)
                    .padding(.bottom, 6)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .task {
            await MainActor.run { CoreBridge.shared.configure(with: settings) }
        }
        .onChange(of: settings.hiddenTabs) { _, _ in
            if !tabs.contains(tab) { tab = tabs.first ?? .home }
        }
        .onChange(of: tab) { _, _ in
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        }
        .onChange(of: settings.accentHex) { _, _ in CoreBridge.shared.configure(with: settings) }
        .onChange(of: settings.proxyEnabled) { _, _ in CoreBridge.shared.configure(with: settings) }
        .onChange(of: settings.proxyHost) { _, _ in CoreBridge.shared.configure(with: settings) }
        .onChange(of: settings.proxyPort) { _, _ in CoreBridge.shared.configure(with: settings) }
        .onChange(of: settings.yandexToken) { _, _ in CoreBridge.shared.configure(with: settings) }
        .onChange(of: settings.githubToken) { _, _ in CoreBridge.shared.configure(with: settings) }
        .fullScreenCover(isPresented: $playerOpen) {
            FullPlayerView()
                .environmentObject(engine)
                .environmentObject(settings)
                .environmentObject(library)
        }
    }

    private var background: some View {
        ZStack {
            LinearGradient(colors: glow, startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
            Circle()
                .fill(settings.accent.opacity(0.22))
                .frame(width: 320, height: 320)
                .blur(radius: 120)
                .offset(x: 110, y: -300)
                .ignoresSafeArea()
        }
        .animation(.easeInOut(duration: 0.6), value: settings.accentHex)
    }

    private var bottomStack: some View {
        VStack(spacing: 8) {
            if let current = engine.current {
                MiniPlayer(song: current) { playerOpen = true }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            GlassTabBar(tabs: tabs, selection: $tab)
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.82), value: engine.current)
        .animation(.spring(response: 0.4, dampingFraction: 0.82), value: tabs)
    }
}


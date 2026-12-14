import SwiftUI

@main
struct LiquidGlassApp: App {
    @StateObject private var settings = AppSettings()
    @StateObject private var library = LibraryStore()
    @StateObject private var engine = AudioEngine()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environmentObject(library)
                .environmentObject(engine)
                .preferredColorScheme(.dark)
                .tint(settings.accent)
        }
    }
}

import SwiftUI

struct HomeView: View {
    var select: (AppTab) -> Void
    var openPlayer: () -> Void

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var engine: AudioEngine
    @EnvironmentObject private var library: LibraryStore
    @StateObject private var downloads = DownloadCenter()

    private var catalog: [Song] { CoreBridge.curated }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: .now) {
        case 5..<12: "Доброе утро"
        case 12..<18: "Добрый день"
        case 18..<23: "Добрый вечер"
        default: "Доброй ночи"
        }
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 24) {
                header
                hero
                forYou
                openCatalogBanner
                if !library.downloads.isEmpty { recent }
                if !library.favorites.isEmpty { favorites }
            }
            .padding(.horizontal, Metrics.screenPadding)
            .padding(.top, 64)
            .padding(.bottom, 150)
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text(greeting)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                Text("Liquid Glass")
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [.white, settings.accent.opacity(0.9)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
            }
            Spacer()
            Button { select(.settings) } label: {
                ZStack {
                    Circle().fill(.ultraThinMaterial)
                    Circle().strokeBorder(.white.opacity(0.3), lineWidth: 0.8)
                    Image(systemName: "person.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(settings.accent)
                }
                .frame(width: 42, height: 42)
            }
            .buttonStyle(.plain)
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Слушай без границ")
                .font(.system(size: 23, weight: .bold, design: .rounded))
            Text("Яндекс Музыка и открытые каталоги GitHub в одном лёгком плеере — с прокси, кэшем и полной кастомизацией.")
                .font(.system(size: 13.5))
                .foregroundStyle(.white.opacity(0.65))
                .fixedSize(horizontal: false, vertical: true)
            Button {
                select(.search)
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass")
                    Text("Найти музыку")
                }
                .font(.system(size: 13.5, weight: .semibold))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Capsule().fill(settings.accent))
                .foregroundStyle(.black.opacity(0.82))
            }
            .buttonStyle(.plain)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [settings.accent.opacity(0.30), .white.opacity(0.04)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay {
                    RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
                        .fill(.ultraThinMaterial)
                        .opacity(0.35)
                }
        }
        .overlay { GradientRim(radius: Metrics.cardRadius) }
        .clipShape(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
    }

    private var forYou: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Для вас", trailing: "Всё") { select(.search) }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(catalog) { song in
                        Button {
                            engine.play(song, in: catalog)
                            openPlayer()
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                ArtworkView(url: song.artwork, radius: 18, seed: song.cacheKey)
                                    .frame(width: 148, height: 148)
                                    .overlay(alignment: .bottomTrailing) {
                                        Image(systemName: "play.fill")
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundStyle(.black.opacity(0.8))
                                            .frame(width: 34, height: 34)
                                            .background(Circle().fill(.white.opacity(0.92)))
                                            .padding(9)
                                    }
                                Text(song.title)
                                    .font(.system(size: 13, weight: .semibold))
                                    .lineLimit(1)
                                Text(song.artistLine)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.white.opacity(0.55))
                                    .lineLimit(1)
                            }
                            .frame(width: 148, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 2)
            }
        }
    }

    private var openCatalogBanner: some View {
        Button { select(.search) } label: {
            HStack(spacing: 13) {
                Image(systemName: "shippingbox.and.arrow.backward")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(settings.accent)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(settings.accent.opacity(0.15)))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Открытые каталоги")
                        .font(.system(size: 14.5, weight: .semibold))
                    Text("Поиск по публичным индексам GitHub, без привязки к аккаунту")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(2)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white.opacity(0.35))
            }
            .padding(14)
            .glass(radius: 20, intensity: settings.blurIntensity, shadow: false)
        }
        .buttonStyle(.plain)
    }

    private var recent: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Скачано", trailing: "Библиотека") { select(.library) }
            ForEach(library.downloads.prefix(4)) { song in
                SongRow(
                    song: song,
                    isFavorite: library.isFavorite(song),
                    onPlay: {
                        engine.play(song, in: library.downloads)
                        openPlayer()
                    },
                    onFavorite: { library.toggleFavorite(song) }
                )
            }
        }
    }

    private var favorites: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Избранное", trailing: "Библиотека") { select(.library) }
            ForEach(library.favorites.prefix(4)) { song in
                SongRow(
                    song: song,
                    isFavorite: true,
                    onPlay: {
                        engine.play(song, in: library.favorites)
                        openPlayer()
                    },
                    onFavorite: { library.toggleFavorite(song) },
                    onDownload: { Task { await downloads.start(song, library: library) } }
                )
            }
        }
    }
}

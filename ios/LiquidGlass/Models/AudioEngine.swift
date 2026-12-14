import AVFoundation
import MediaPlayer
import SwiftUI

/// Single AVPlayer owner, remote command wiring and progress publishing.
@MainActor
final class AudioEngine: NSObject, ObservableObject {
    @Published private(set) var current: Song?
    @Published private(set) var isPlaying = false
    @Published private(set) var progress: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var resolving = false
    @Published var errorText: String?

    private var player: AVPlayer?
    private var timeObserver: Any?
    @Published private(set) var queue: [Song] = []
    private var index: Int = 0
    private let bridge: CoreBridge

    init(bridge: CoreBridge = .shared) {
        self.bridge = bridge
        super.init()
        configureSession()
        configureRemoteCommands()
    }

    private func configureSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [])
        try? session.setActive(true)
    }

    func play(_ song: Song, in list: [Song] = []) {
        queue = list.isEmpty ? [song] : list
        index = queue.firstIndex(of: song) ?? 0
        Task { await start(song) }
    }

    private func start(_ song: Song) async {
        resolving = true
        errorText = nil
        defer { resolving = false }

        let url: URL?
        if let raw = song.streamURL, let parsed = URL(string: raw), parsed.scheme != nil {
            url = parsed
        } else {
            url = try? await bridge.streamURL(for: song)
        }
        guard let url else {
            errorText = "Не удалось получить поток"
            return
        }

        teardown()
        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        player.allowsExternalPlayback = true
        self.player = player
        current = song
        duration = song.duration

        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            guard let self else { return }
            Task { @MainActor in
                self.progress = time.seconds
                if let itemDuration = self.player?.currentItem?.duration.seconds,
                   itemDuration.isFinite, itemDuration > 0 {
                    self.duration = itemDuration
                }
            }
        }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(didFinish),
            name: .AVPlayerItemDidPlayToEndTime,
            object: item
        )

        player.play()
        isPlaying = true
        updateNowPlaying()
    }

    func toggle() {
        guard let player else { return }
        if player.timeControlStatus == .playing {
            player.pause()
            isPlaying = false
        } else {
            player.play()
            isPlaying = true
        }
        updateNowPlaying()
    }

    func seek(to time: TimeInterval) {
        guard let player else { return }
        player.seek(to: CMTime(seconds: time, preferredTimescale: 600))
        progress = time
    }

    func seek(fraction: Double) {
        guard duration > 0 else { return }
        seek(to: duration * min(max(fraction, 0), 1))
    }

    func next() {
        guard !queue.isEmpty else { return }
        index = (index + 1) % queue.count
        Task { await start(queue[index]) }
    }

    func previous() {
        if progress > 3 { seek(to: 0); return }
        guard !queue.isEmpty else { return }
        index = (index - 1 + queue.count) % queue.count
        Task { await start(queue[index]) }
    }

    func stop() {
        teardown()
        current = nil
        isPlaying = false
        progress = 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    @objc private func didFinish() {
        next()
    }

    private func teardown() {
        if let timeObserver, let player {
            player.removeTimeObserver(timeObserver)
        }
        timeObserver = nil
        player?.pause()
        player = nil
        NotificationCenter.default.removeObserver(self, name: .AVPlayerItemDidPlayToEndTime, object: nil)
    }

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.toggle() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.toggle() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.next() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previous() }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(to: event.positionTime) }
            return .success
        }
    }

    private func updateNowPlaying() {
        guard let current else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: current.title,
            MPMediaItemPropertyArtist: current.artistLine,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: progress,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1 : 0,
        ]
        if let album = current.album { info[MPMediaItemPropertyAlbumTitle] = album }
        if duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}

import AVFoundation
import Foundation
import Combine

@MainActor
final class AudioPlayerManager: ObservableObject {
    @Published var activeTrackId: String?
    @Published var isPlaying: Bool = false
    @Published var currentTime: Double = 0.0
    @Published var duration: Double = 0.0
    @Published var isScrubbing: Bool = false

    private var player: AVPlayer?
    private var timeObserverToken: Any?
    private var endObserver: AnyCancellable?

    func togglePlay(trackId: String, fileURL: URL) {
        if activeTrackId == trackId, let player = player {
            if isPlaying {
                pause()
            } else {
                resume()
            }
            return
        }

        // Stop existing playback
        stop()

        activeTrackId = trackId

        let playerItem = AVPlayerItem(url: fileURL)
        let newPlayer = AVPlayer(playerItem: playerItem)
        newPlayer.automaticallyWaitsToMinimizeStalling = false
        self.player = newPlayer

        // Extract duration
        Task { [weak self] in
            guard let self = self else { return }
            let asset = AVURLAsset(url: fileURL)
            if let assetDuration = try? await asset.load(.duration) {
                let seconds = CMTimeGetSeconds(assetDuration)
                if seconds.isFinite && seconds > 0 {
                    self.duration = seconds
                }
            }
        }

        // Periodic time observer
        let interval = CMTime(seconds: 0.1, preferredTimescale: 600)
        timeObserverToken = newPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            guard let self = self else { return }
            if !self.isScrubbing {
                let secs = CMTimeGetSeconds(time)
                if secs.isFinite && secs >= 0 {
                    self.currentTime = secs
                }
            }
        }

        // Play to end observer
        endObserver = NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime, object: playerItem)
            .sink { [weak self] _ in
                guard let self = self else { return }
                self.isPlaying = false
                self.currentTime = 0.0
                self.player?.seek(to: .zero)
            }

        newPlayer.play()
        isPlaying = true
    }

    func pause() {
        player?.pause()
        isPlaying = false
    }

    func resume() {
        guard let player = player else { return }
        player.play()
        isPlaying = true
    }

    func seek(to seconds: Double) {
        guard let player = player else { return }
        let maxDuration = duration > 0 ? duration : seconds
        let clamped = max(0, min(seconds, maxDuration))
        self.currentTime = clamped
        let targetCM = CMTime(seconds: clamped, preferredTimescale: 600)
        player.seek(to: targetCM, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func stop() {
        if let token = timeObserverToken {
            player?.removeTimeObserver(token)
            timeObserverToken = nil
        }
        endObserver?.cancel()
        endObserver = nil
        player?.pause()
        player = nil
        activeTrackId = nil
        isPlaying = false
        currentTime = 0.0
        duration = 0.0
        isScrubbing = false
    }
}

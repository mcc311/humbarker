import BarCore
import Foundation
import MediaPlayer

/// Media keys, AirPods buttons and the Now Playing panel in Control Center.
@MainActor
final class NowPlaying {
    private let engine: Engine
    private var shown: Player?

    init(engine: Engine) {
        self.engine = engine
        let center = MPRemoteCommandCenter.shared()
        on(center.playCommand) { $0.play() }
        on(center.pauseCommand) { $0.pause() }
        on(center.togglePlayPauseCommand) { $0.togglePlay() }
        on(center.nextTrackCommand) { $0.next() }
        on(center.previousTrackCommand) { $0.previous() }
        center.changePlaybackPositionCommand.addTarget { [weak engine] event in
            guard let time = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime else { return .commandFailed }
            Task { @MainActor in engine?.seek(to: time) }
            return .success
        }
    }

    private func on(_ command: MPRemoteCommand, _ action: @escaping @MainActor @Sendable (Engine) -> Void) {
        command.addTarget { [weak engine] _ in
            Task { @MainActor in if let engine { action(engine) } }
            return .success
        }
    }

    func refresh() {
        let player = engine.player
        guard player != shown, !player.uri.isEmpty else { return }
        shown = player
        let center = MPNowPlayingInfoCenter.default()
        center.nowPlayingInfo = [
            MPMediaItemPropertyTitle: player.title,
            MPMediaItemPropertyArtist: player.artist,
            MPMediaItemPropertyAlbumTitle: player.album,
            MPMediaItemPropertyPlaybackDuration: player.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: player.elapsed(),
            MPNowPlayingInfoPropertyPlaybackRate: player.isPlayingHere ? 1.0 : 0.0,
        ]
        center.playbackState = player.isPlayingHere ? .playing : .paused
    }
}

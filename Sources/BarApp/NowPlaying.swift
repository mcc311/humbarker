import BarCore
import CoreAudio
import Foundation
import MediaPlayer

/// Media keys, AirPods buttons and the Now Playing panel in Control Center.
@MainActor
final class NowPlaying {
    private let engine: Engine
    private var shown: Player?
    private var hasClaimed = false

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
        if !hasClaimed { hasClaimed = true; if !player.isPlayingHere { claimKeys() } }
    }

    /// macOS gives the media keys to the app that played last, and a paused one that was just opened never gets them.
    /// So it says "playing" for a moment, unless the keys may belong to something that can be heard.
    private func claimKeys() {
        guard !Self.isSoundPlaying else { return }
        MPNowPlayingInfoCenter.default().playbackState = .playing
        Task {
            try? await Task.sleep(for: .milliseconds(200))
            MPNowPlayingInfoCenter.default().playbackState = engine.player.isPlayingHere ? .playing : .paused
        }
    }

    /// Whether any app uses the output device right now.
    private static var isSoundPlaying: Bool {
        func read(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
            var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            var value: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
            return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
        }
        guard let device = read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice) else { return false }
        return read(device, kAudioDevicePropertyDeviceIsRunningSomewhere) == 1
    }
}

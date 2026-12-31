import Foundation
import Network

/// Phones find this Mac over the local network, and macOS blocks that until the person allows it.
/// Looking for Spotify devices makes macOS ask, and tells whether it is blocked.
@MainActor
final class LocalNetwork {
    static let service = "_spotify-connect._tcp"
    private(set) var isBlocked = false
    private var browser: NWBrowser?
    var changed: () -> Void = {}
    /// Access came after Soloist had started, so Soloist has to announce itself again.
    var allowed: () -> Void = {}

    func start() {
        guard browser == nil else { return }
        let new = NWBrowser(for: .bonjour(type: Self.service, domain: nil), using: NWParameters())
        browser = new
        new.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                guard let self, self.browser === new else { return }
                switch state {
                case .waiting(.dns(let code)) where code == DNSServiceErrorType(-65570): self.set(blocked: true)
                case .ready: self.set(blocked: false)
                case .failed: self.stop()
                default: break
                }
            }
        }
        new.start(queue: .main)
    }

    func stop() {
        browser?.cancel()
        browser = nil
        isBlocked = false
    }

    private func set(blocked: Bool) {
        guard blocked != isBlocked else { return }
        isBlocked = blocked
        changed()
        if !blocked { allowed() }
    }
}

import AuthenticationServices
import BarCore

/// Shows Spotify's own login page in the person's browser. The app never sees the password.
@MainActor
final class SpotifyLogin: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    /// nil when the person closed the page.
    func open(_ url: URL) async throws -> URL? {
        defer { session = nil }
        return try await withCheckedThrowingContinuation { (done: CheckedContinuation<URL?, Error>) in
            let new = ASWebAuthenticationSession(url: url, callbackURLScheme: WebAPI.scheme) { @Sendable answer, error in
                if let answer { done.resume(returning: answer) }
                else if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin { done.resume(returning: nil) }
                else { done.resume(throwing: error ?? WebAPIError.login) }
            }
            new.presentationContextProvider = self
            session = new
            // When this returns false the handler above still gets the error.
            new.start()
        }
    }

    func cancel() { session?.cancel() }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated { NSApp.keyWindow ?? NSApp.windows.first ?? NSWindow() }
    }
}

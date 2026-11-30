import AuthenticationServices
import EponaKit
import UIKit

/// "Continue with Google" through the system's web sheet (`ASWebAuthenticationSession`), never a
/// web view: the sheet opens the API's `/v1/auth/google/start?native=ios&code_challenge=…`, Google's
/// redirect goes back to the server's own callback, and the server's last redirect is
/// `epona-business://auth/google?code=…`, which ends the sheet and comes back here. The session is
/// ephemeral, so no Google cookie stays behind in Safari.
@MainActor
final class GoogleWebSignIn: NSObject {
    enum Failure: Error {
        case cancelled
        case failed
    }

    private var session: ASWebAuthenticationSession?
    private let anchor = WindowAnchor()

    /// Runs the sheet; the callback URL (`code` or `error` in its query), or why there's none.
    func start(url: URL) async -> Result<URL, Failure> {
        let result: Result<URL, Failure> = await withCheckedContinuation { continuation in
            let session = ASWebAuthenticationSession(
                url: url, callbackURLScheme: GoogleHandoff.callbackScheme
            ) { @Sendable callback, error in
                // @Sendable: not tied to the main actor, whatever queue the system calls it on.
                if let callback {
                    continuation.resume(returning: .success(callback))
                } else if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
                    continuation.resume(returning: .failure(.cancelled))
                } else {
                    continuation.resume(returning: .failure(.failed))
                }
            }
            session.prefersEphemeralWebBrowserSession = true
            session.presentationContextProvider = anchor
            self.session = session
            if !session.start() {
                self.session = nil
                continuation.resume(returning: .failure(.failed))
            }
        }
        session = nil
        return result
    }
}

/// The key window the sheet presents over.
private final class WindowAnchor: NSObject, ASWebAuthenticationPresentationContextProviding {
    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            let windows = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
            return windows.first(where: \.isKeyWindow) ?? windows.first ?? ASPresentationAnchor()
        }
    }
}

import CryptoKit
import Foundation

// "Continue with Google" and Sign in with Apple (`app/modules/auth/native.py`, `apple.py`).
// Both sign in existing office accounts only; the session then goes through the same
// second-factor phases as a password sign-in.

/// base64url without padding (RFC 4648 §5), as PKCE and the API's tokens use it.
public enum Base64URL {
    public static func encode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// `count` bytes from the system's secure random generator (through CryptoKit).
func secureRandomBytes(_ count: Int) -> Data {
    SymmetricKey(size: SymmetricKeySize(bitCount: count * 8)).withUnsafeBytes { Data($0) }
}

/// PKCE (RFC 7636, S256): the verifier never leaves this app; the server only ever sees its hash
/// at the start, then the verifier itself together with the one-time code.
public struct PKCE: Sendable, Equatable {
    public static let method = "S256"
    public let verifier: String
    public let challenge: String

    public init(verifier: String) {
        self.verifier = verifier
        self.challenge = PKCE.challenge(for: verifier)
    }

    /// 32 random bytes → a 43-character verifier.
    public static func generate() -> PKCE {
        PKCE(verifier: Base64URL.encode(secureRandomBytes(32)))
    }

    public static func challenge(for verifier: String) -> String {
        Base64URL.encode(Data(SHA256.hash(data: Data(verifier.utf8))))
    }
}

/// Sign in with Apple's nonce: the request carries `hashed`, the API gets `raw` and checks the
/// identity token's `nonce` claim against its SHA-256 (so a token can't be replayed elsewhere).
public struct AppleNonce: Sendable, Equatable {
    public let raw: String

    public init(raw: String) {
        self.raw = raw
    }

    public static func generate() -> AppleNonce {
        AppleNonce(raw: Base64URL.encode(secureRandomBytes(32)))
    }

    public var hashed: String { AppleNonce.sha256Hex(raw) }

    public static func sha256Hex(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

/// The Google round trip through the system's web sheet.
public enum GoogleHandoff {
    /// The app's URL scheme (registered in `project.yml`); only the last hop uses it, Google's
    /// redirect stays the server's own callback.
    public static let callbackScheme = "epona-business"

    public enum Outcome: Equatable, Sendable {
        case code(String)
        /// `cancelled`, `failed`, `expired` or `unavailable` (the server's reasons).
        case failed(String)
    }

    /// `https://app.<base>/api/v1/auth/google/start?native=ios&code_challenge=…`.
    public static func startURL(environment: AppEnvironment, pkce: PKCE, platform: String = "ios") -> URL {
        var components = URLComponents(
            url: environment.apiBase.appendingPathComponent("v1/auth/google/start"),
            resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "native", value: platform),
            URLQueryItem(name: "code_challenge", value: pkce.challenge),
            URLQueryItem(name: "code_challenge_method", value: PKCE.method),
        ]
        return components.url!
    }

    /// `epona-business://auth/google?code=…` or `…?error=<reason>`.
    public static func parse(_ url: URL) -> Outcome {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme == callbackScheme,
              components.host == "auth",
              components.path == "/google"
        else { return .failed("failed") }
        let items = components.queryItems ?? []
        if let code = items.first(where: { $0.name == "code" })?.value, !code.isEmpty {
            return .code(code)
        }
        return .failed(items.first(where: { $0.name == "error" })?.value ?? "failed")
    }

    /// A reason from the redirect as a problem the sign-in screen already knows how to show.
    /// Nil for a cancel: the person closed the sheet, nothing to say.
    public static func problem(for reason: String) -> APIError? {
        if reason == "cancelled" { return nil }
        if reason == "unavailable" {
            return APIError.problem(
                Problem(type: "urn:epona:problem:google-unavailable", title: "Unavailable", status: 503))
        }
        return APIError.problem(Problem(type: "urn:epona:problem:google-failed", title: "Failed", status: 400))
    }
}

/// Which provider buttons the sign-in screen shows, from `GET /v1/auth/options`.
///
/// App Store guideline 4.8: Google is offered only next to Sign in with Apple, so a deployment
/// with Google set up but Apple not (yet) shows neither.
public struct SignInProviders: Sendable, Equatable {
    public let google: Bool
    public let apple: Bool

    public static let none = SignInProviders(google: false, apple: false)

    /// Guideline 4.8 applies to the App Store build: there, Google shows only next to Sign in
    /// with Apple. Debug builds (the simulator, demos) show Google whenever the API offers it.
    public static var requireAppleForGoogle: Bool {
        #if DEBUG
        false
        #else
        true
        #endif
    }

    public init(google: Bool, apple: Bool, requireApple: Bool = SignInProviders.requireAppleForGoogle) {
        self.google = google && (apple || !requireApple)
        self.apple = apple
    }

    public init(_ options: AuthOptionsOut?, requireApple: Bool = SignInProviders.requireAppleForGoogle) {
        self.init(
            google: options?.google ?? false, apple: options?.apple ?? false, requireApple: requireApple)
    }

    public var any: Bool { google || apple }

    /// The no-account answers from either provider: the screen offers "open a business".
    public static func isNoAccount(_ error: APIError?) -> Bool {
        guard let key = error?.problem?.key else { return false }
        return key == "google-no-account" || key == "apple-no-account"
    }
}

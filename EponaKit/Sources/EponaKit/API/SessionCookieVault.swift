import Foundation

/// The back-office session is the same cookie the web office uses (`__Host-ep_session`,
/// ADR 0007). The URLSession keeps it in an in-memory `HTTPCookieStorage` (an ephemeral
/// configuration, so nothing is written to the app's cookie files); this vault mirrors that one
/// cookie into the Keychain after every response and puts it back on launch.
public final class SessionCookieVault: @unchecked Sendable {
    public let storage: HTTPCookieStorage
    private let store: any SecureStore
    private let environment: AppEnvironment
    private let lock = NSLock()

    public init(storage: HTTPCookieStorage, store: any SecureStore, environment: AppEnvironment) {
        self.storage = storage
        self.store = store
        self.environment = environment
        storage.cookieAcceptPolicy = .always
    }

    struct Saved: Codable {
        var name: String
        var value: String
        var domain: String
        var path: String
        var expires: Date?
        var secure: Bool
    }

    private var key: String { "\(SecureKey.sessionCookie).\(environment.rawValue)" }

    /// The session cookie currently held, if any.
    public var sessionCookie: HTTPCookie? {
        storage.cookies(for: environment.apiBase)?.first { $0.name == environment.sessionCookieName }
    }

    /// Puts the saved cookie back into the session's storage (app launch).
    public func restore() {
        lock.withLock {
            guard let data = store.data(for: key),
                  let saved = try? JSONDecoder().decode(Saved.self, from: data)
            else { return }
            if let expires = saved.expires, expires < Date() {
                store.remove(key)
                return
            }
            var props: [HTTPCookiePropertyKey: Any] = [
                .name: saved.name,
                .value: saved.value,
                .domain: saved.domain,
                .path: saved.path,
            ]
            if let expires = saved.expires { props[.expires] = expires }
            if saved.secure { props[.secure] = "TRUE" }
            if let cookie = HTTPCookie(properties: props) {
                storage.setCookie(cookie)
            }
        }
    }

    /// Mirrors the current session cookie into the Keychain (or removes it when the server
    /// cleared it). Called after every response, so a rotated cookie is never lost.
    public func persist() {
        lock.withLock {
            guard let cookie = sessionCookie, !cookie.value.isEmpty else {
                store.remove(key)
                return
            }
            let saved = Saved(
                name: cookie.name, value: cookie.value, domain: cookie.domain,
                path: cookie.path, expires: cookie.expiresDate, secure: cookie.isSecure)
            if let data = try? JSONEncoder().encode(saved) {
                store.set(data, for: key)
            }
        }
    }

    /// Sign-out: forget every cookie for the office host and the saved copy.
    public func clear() {
        lock.withLock {
            for cookie in storage.cookies ?? [] {
                storage.deleteCookie(cookie)
            }
            store.remove(key)
        }
    }
}

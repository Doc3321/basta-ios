import Foundation

/// Where the app talks to. The build configuration picks the default (`EPONA_ENV` in the
/// Info.plist, set by `Config/*.xcconfig`); debug builds can switch in Settings.
public enum AppEnvironment: String, CaseIterable, Sendable, Codable {
    case production
    case staging
    case local

    /// The back-office host. Business data is scoped by the session, never by the host
    /// (`app/core/auth.py`), so the app always talks to `app.<base>`.
    public var officeHost: String {
        switch self {
        case .production: "app.eponaapp.com"
        case .staging: "app.staging.eponaapp.com"
        // Add `127.0.0.1 app.epona.localhost` to the Mac's /etc/hosts for the simulator.
        case .local: "app.epona.localhost"
        }
    }

    public var scheme: String { self == .local ? "http" : "https" }

    /// `https://app.eponaapp.com/api`: the web proxy forwards `/api/*` to the API with the host.
    public var apiBase: URL {
        var c = URLComponents()
        c.scheme = scheme
        c.host = officeHost
        if self == .local { c.port = 3000 }
        c.path = "/api"
        return c.url!
    }

    /// The office's web address, for flows the app links out to (2FA setup fallback, settings).
    public var officeWeb: URL {
        var c = URLComponents()
        c.scheme = scheme
        c.host = officeHost
        if self == .local { c.port = 3000 }
        return c.url!
    }

    /// The marketing site (`www.<base>`): the privacy policy lives at `/privacy` (`/en/privacy`).
    public var marketingWeb: URL {
        var c = URLComponents()
        c.scheme = scheme
        switch self {
        case .production: c.host = "www.eponaapp.com"
        case .staging: c.host = "www.staging.eponaapp.com"
        case .local:
            c.host = "www.epona.localhost"
            c.port = 3000
        }
        return c.url!
    }

    /// The privacy policy in the app's language.
    public func privacyURL(locale: AppLocale) -> URL {
        marketingWeb.appendingPathComponent(locale == .en ? "en/privacy" : "privacy")
    }

    /// The session cookie's name (`app/core/auth.py::cookie_name`): `__Host-` only over HTTPS.
    public var sessionCookieName: String {
        self == .local ? "ep_session" : "__Host-ep_session"
    }

    public static func fromBundle(_ raw: String?) -> AppEnvironment {
        raw.flatMap(AppEnvironment.init(rawValue:)) ?? .production
    }
}

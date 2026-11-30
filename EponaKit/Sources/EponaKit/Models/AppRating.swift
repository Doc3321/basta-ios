import Foundation

// The app's own rating ask (`app/modules/app_rating`, docs/runbooks/app-rating.md): our stars
// first; 4-5 open the App Store's review prompt, 1-3 ask what wasn't good and keep it with us.

/// `GET /v1/app-rating/next?platform=ios`: may the app ask now, and what.
/// spec: AppRatingNextOut
public struct AppRatingNextOut: Codable, Sendable, Hashable {
    /// `survey` (our stars) | `store` (the store's own prompt, no question first) | `none`.
    public let ask: String
    /// `gated` | `direct` | `off`.
    public let storePolicy: String

    public init(ask: String, storePolicy: String) {
        self.ask = ask
        self.storePolicy = storePolicy
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case ask
        case storePolicy = "store_policy"
    }
}

/// `POST /v1/app-rating`: the stars, and for 1-3 what wasn't good. Idempotent per `client_uuid`.
/// spec: AppRatingIn
public struct AppRatingIn: Codable, Sendable, Hashable {
    public let platform: String
    public let rating: Int
    public let comment: String?
    /// `auto` (a good moment) | `settings` (the person opened it).
    public let source: String?
    public let appVersion: String?
    public let clientUUID: String

    public init(rating: Int, comment: String?, source: String, appVersion: String?, clientUUID: String) {
        self.platform = "ios"
        self.rating = rating
        self.comment = comment
        self.source = source
        self.appVersion = appVersion
        self.clientUUID = clientUUID
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case platform, rating, comment, source
        case appVersion = "app_version"
        case clientUUID = "client_uuid"
    }
}

/// spec: AppRatingOut
public struct AppRatingOut: Codable, Sendable, Hashable {
    /// Open the App Store's review prompt now (4-5 stars when the policy is `gated`).
    public let storePrompt: Bool

    public init(storePrompt: Bool) { self.storePrompt = storePrompt }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case storePrompt = "store_prompt"
    }
}

/// `POST /v1/app-rating/events`: "not now", or the app asked the store for its prompt.
/// spec: AppRatingEventIn
public struct AppRatingEventIn: Codable, Sendable, Hashable {
    public let platform: String
    /// `dismissed` | `store_asked`.
    public let kind: String
    public let appVersion: String?
    public let clientUUID: String

    public init(kind: String, appVersion: String?, clientUUID: String) {
        self.platform = "ios"
        self.kind = kind
        self.appVersion = appVersion
        self.clientUUID = clientUUID
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case platform, kind
        case appVersion = "app_version"
        case clientUUID = "client_uuid"
    }
}

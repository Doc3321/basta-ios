import Foundation

// Notification preferences (`app/modules/ops_rules/router.py`, the web's
// `components/ops/NotificationCenter.tsx`): each person's own channels, least severity, quiet
// hours, alert number and new-sale pushes (`/v1/ops/prefs`), and the owner's short update a few
// times a day (`/v1/ops/settings`, `/v1/ops/digest/preview`). String enums stay strings here
// because the screens send the whole object back (an unknown value must survive the round trip).

/// One person's notification preferences. `PUT` replaces them all, so the screen sends back
/// what it loaded with its edits.
/// spec: PrefsIO
public struct NotificationPrefsIO: Codable, Sendable, Hashable {
    /// `inapp` | `push` | `whatsapp` | `sms` (the bell is always on; the server adds it).
    public var channels: [String]?
    /// The owner's short update a few times a day.
    public var digest: Bool?
    /// `info` | `warning` | `critical`.
    public var minSeverity: String?
    /// Quiet hours, minutes after midnight (local); both nil = none.
    public var quietEnd: Int?
    public var quietStart: Int?
    /// New-sale summaries as push too (the bell always shows them, never SMS).
    public var sales: Bool?
    /// The person's own number for WhatsApp and SMS alerts (the API normalizes it).
    public var whatsappPhone: String?

    public init(
        channels: [String]? = nil, digest: Bool? = nil, minSeverity: String? = nil, quietStart: Int? = nil,
        quietEnd: Int? = nil, sales: Bool? = nil, whatsappPhone: String? = nil
    ) {
        self.channels = channels
        self.digest = digest
        self.minSeverity = minSeverity
        self.quietStart = quietStart
        self.quietEnd = quietEnd
        self.sales = sales
        self.whatsappPhone = whatsappPhone
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case channels, digest, sales
        case minSeverity = "min_severity"
        case quietEnd = "quiet_end"
        case quietStart = "quiet_start"
        case whatsappPhone = "whatsapp_phone"
    }
}

/// The business's alert rules switch and the owner's short update (`chain:read` to read,
/// `chain:manage` over the whole chain to change). `PUT` replaces every field.
/// spec: OpsRulesSettingsIO
public struct OpsRulesSettingsIO: Codable, Sendable, Hashable {
    /// Word the update with AI (`ops_smart_digest` credits; numbers are checked).
    public var digestAi: Bool?
    public var digestEnabled: Bool?
    /// Local hours (the server keeps 6–22, at most six).
    public var digestHours: [Int]?
    /// The alert rules as a whole.
    public var enabled: Bool?
    public var weatherEnabled: Bool?

    public init(digestAi: Bool? = nil, digestEnabled: Bool? = nil, digestHours: [Int]? = nil,
                enabled: Bool? = nil, weatherEnabled: Bool? = nil) {
        self.digestAi = digestAi
        self.digestEnabled = digestEnabled
        self.digestHours = digestHours
        self.enabled = enabled
        self.weatherEnabled = weatherEnabled
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case enabled
        case digestAi = "digest_ai"
        case digestEnabled = "digest_enabled"
        case digestHours = "digest_hours"
        case weatherEnabled = "weather_enabled"
    }
}

/// Today's owner update as it would be sent now (`POST /v1/ops/digest/preview`).
/// spec: DigestOut
public struct DigestOut: Codable, Sendable, Hashable {
    public let facts: [String: JSONValue]
    /// `ai` | `template`.
    public let source: String
    public let text: String
    public let title: String

    enum CodingKeys: String, CodingKey, CaseIterable { case facts, source, text, title }
}

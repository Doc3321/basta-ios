import Foundation

// Broadcasts and the occasion calendar (`app/modules/broadcasts`, `docs/runbooks/stalls-and-flowers.md`)
// and "Where are we today" (`app/modules/stall`).

public enum BroadcastKind: String, OpenEnum, CaseIterable {
    case hotNow = "hot_now"
    case lastItems = "last_items"
    case openUntil = "open_until"
    case preordersOpen = "preorders_open"
    case occasion, custom
    case unknown
    public static var unknownValue: BroadcastKind { .unknown }
}

public enum BroadcastAudience: String, OpenEnum, CaseIterable {
    case all
    case recentBuyers = "recent_buyers"
    case tag
    case unknown
    public static var unknownValue: BroadcastAudience { .unknown }
}

public enum BroadcastStatus: String, OpenEnum, CaseIterable {
    case draft, scheduled, sending, sent, cancelled, failed
    case unknown
    public static var unknownValue: BroadcastStatus { .unknown }
}

public enum SendBlock: String, OpenEnum, CaseIterable {
    case quietHours = "quiet_hours"
    case shabbat
    case unknown
    public static var unknownValue: SendBlock { .unknown }
}

/// spec: BroadcastSetupOut
public struct BroadcastSetupOut: Codable, Sendable, Hashable {
    public let audience: AudienceCounts
    public let enabled: Bool
    public let now: SendCheckOut
    public let quick: [QuickMessage]
    public let settings: BroadcastSettingsOut

    enum CodingKeys: String, CodingKey, CaseIterable { case audience, enabled, now, quick, settings }
}

/// spec: AudienceCounts
public struct AudienceCounts: Codable, Sendable, Hashable {
    public let customers: Int
    public let optedIn: Int
    public let recentBuyers: Int
    public let tags: [String: Int]

    enum CodingKeys: String, CodingKey, CaseIterable {
        case customers
        case optedIn = "opted_in"
        case recentBuyers = "recent_buyers"
        case tags
    }
}

/// spec: SendCheckOut
public struct SendCheckOut: Codable, Sendable, Hashable {
    public let allowed: Bool
    public let block: SendBlock?
    public let nextAllowed: Date?
    public let overridable: Bool

    public init(allowed: Bool, block: SendBlock?, nextAllowed: Date?, overridable: Bool) {
        self.allowed = allowed
        self.block = block
        self.nextAllowed = nextAllowed
        self.overridable = overridable
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case allowed, block
        case nextAllowed = "next_allowed"
        case overridable
    }
}

/// spec: QuickMessage
public struct QuickMessage: Codable, Sendable, Hashable, Identifiable {
    public let fields: [String]
    public let kind: BroadcastKind
    public let textEn: String
    public let textHe: String

    public var id: String { kind.rawValue }
    public func text(_ locale: AppLocale) -> String { locale == .en ? textEn : textHe }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case fields, kind
        case textEn = "text_en"
        case textHe = "text_he"
    }
}

/// spec: BroadcastSettingsOut
public struct BroadcastSettingsOut: Codable, Sendable, Hashable {
    public let fixedFriday: String?
    public let fixedSaturday: String?
    public let holidays: Bool?
    public let shabbatMode: String
    public let smsFallback: Bool?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case fixedFriday = "fixed_friday"
        case fixedSaturday = "fixed_saturday"
        case holidays
        case shabbatMode = "shabbat_mode"
        case smsFallback = "sms_fallback"
    }
}

/// spec: BroadcastIn
public struct BroadcastIn: Codable, Sendable, Hashable {
    public var aiDrafted: Bool?
    public var audience: BroadcastAudience?
    public var body: String
    public var channels: [String]?
    public var kind: BroadcastKind?
    public var occasionKey: String?
    public var sendAt: Date?
    public var tag: String?
    public var title: String?
    public var urgent: Bool?

    public init(
        body: String, title: String = "", kind: BroadcastKind = .custom, audience: BroadcastAudience = .all,
        tag: String? = nil, channels: [String] = ["push", "whatsapp", "sms"], sendAt: Date? = nil,
        urgent: Bool = false, occasionKey: String? = nil, aiDrafted: Bool = false
    ) {
        self.body = body
        self.title = title
        self.kind = kind
        self.audience = audience
        self.tag = tag
        self.channels = channels
        self.sendAt = sendAt
        self.urgent = urgent
        self.occasionKey = occasionKey
        self.aiDrafted = aiDrafted
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case aiDrafted = "ai_drafted"
        case audience, body, channels, kind
        case occasionKey = "occasion_key"
        case sendAt = "send_at"
        case tag, title, urgent
    }
}

/// spec: BroadcastOut
public struct BroadcastOut: Codable, Sendable, Hashable, Identifiable {
    public let aiDrafted: Bool
    public let audience: BroadcastAudience
    public let body: String
    public let channels: [String]
    public let createdAt: Date
    public let demo: Bool
    public let id: UUID
    public let kind: String
    public let sendAt: Date?
    public let sentAt: Date?
    public let stats: BroadcastStats
    public let status: BroadcastStatus
    public let tag: String?
    public let title: String
    public let urgent: Bool

    enum CodingKeys: String, CodingKey, CaseIterable {
        case aiDrafted = "ai_drafted"
        case audience, body, channels
        case createdAt = "created_at"
        case demo, id, kind
        case sendAt = "send_at"
        case sentAt = "sent_at"
        case stats, status, tag, title, urgent
    }
}

/// spec: BroadcastStats
public struct BroadcastStats: Codable, Sendable, Hashable {
    public let push: Int?
    public let recipients: Int?
    public let skipped: Int?
    public let sms: Int?
    public let whatsapp: Int?

    enum CodingKeys: String, CodingKey, CaseIterable { case push, recipients, skipped, sms, whatsapp }
}

/// spec: BroadcastDraftIn
public struct BroadcastDraftIn: Codable, Sendable, Hashable {
    public var count: Int?
    public var deadline: String?
    public var item: String?
    public var kind: BroadcastKind?
    public var locale: String?
    public var note: String?
    public var occasionKey: String?
    public var until: String?

    public init(kind: BroadcastKind, locale: AppLocale, item: String? = nil, count: Int? = nil, until: String? = nil,
                deadline: String? = nil, note: String? = nil, occasionKey: String? = nil) {
        self.kind = kind
        self.locale = locale.rawValue
        self.item = item
        self.count = count
        self.until = until
        self.deadline = deadline
        self.note = note
        self.occasionKey = occasionKey
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case count, deadline, item, kind, locale, note
        case occasionKey = "occasion_key"
        case until
    }
}

/// spec: BroadcastDraftOut
public struct BroadcastDraftOut: Codable, Sendable, Hashable {
    public let body: String
    public let title: String

    enum CodingKeys: String, CodingKey, CaseIterable { case body, title }
}

/// spec: PreviewOut
public struct BroadcastPreviewOut: Codable, Sendable, Hashable {
    public let check: SendCheckOut
    public let reachable: [String: Int]
    public let recipients: Int
    public let segments: Int
    public let smsText: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case check, reachable, recipients, segments
        case smsText = "sms_text"
    }
}

// MARK: occasion calendar (`/v1/campaigns`)

/// spec: CampaignsOut
public struct CampaignsOut: Codable, Sendable, Hashable {
    public let upcoming: [CampaignOut]
    public let vertical: String?

    enum CodingKeys: String, CodingKey, CaseIterable { case upcoming, vertical }
}

/// spec: CampaignOut
public struct CampaignOut: Codable, Sendable, Hashable, Identifiable {
    public let actions: [CampaignAction]
    public let date: LocalDate
    public let daysLeft: Int
    public let dismissed: Bool
    public let ideaEn: String
    public let ideaHe: String
    public let key: String
    public let nameEn: String
    public let nameHe: String
    public let notified: Bool
    public let reminderWindow: Bool

    public var id: String { key + "@" + date.description }
    public func name(_ locale: AppLocale) -> String { locale == .en ? nameEn : nameHe }
    public func idea(_ locale: AppLocale) -> String { locale == .en ? ideaEn : ideaHe }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case actions, date
        case daysLeft = "days_left"
        case dismissed
        case ideaEn = "idea_en"
        case ideaHe = "idea_he"
        case key
        case nameEn = "name_en"
        case nameHe = "name_he"
        case notified
        case reminderWindow = "reminder_window"
    }
}

public enum CampaignActionKind: String, OpenEnum, CaseIterable {
    case preorders, broadcast, landing
    case unknown
    public static var unknownValue: CampaignActionKind { .unknown }
}

/// spec: CampaignAction
public struct CampaignAction: Codable, Sendable, Hashable {
    public let href: String
    public let kind: CampaignActionKind

    enum CodingKeys: String, CodingKey, CaseIterable { case href, kind }
}

/// spec: DismissIn
public struct DismissIn: Codable, Sendable, Hashable {
    public var date: LocalDate

    public init(date: LocalDate) { self.date = date }

    enum CodingKeys: String, CodingKey, CaseIterable { case date }
}

// MARK: where are we today (`/v1/stall`)

/// spec: StallSetupOut
public struct StallSetupOut: Codable, Sendable, Hashable {
    public let changes: [ChangeOut]
    /// The weekly editor (WP3): closed on Israeli holidays, the next holidays, the week's slots.
    public var closedOnHolidays: Bool? = nil
    public let enabled: Bool
    public var holidays: [HolidayOut]? = nil
    public let live: LiveOut
    public let places: [PlaceOut]
    public var slots: [StallSlotOut]? = nil
    public let status: StallTodayOut

    enum CodingKeys: String, CodingKey, CaseIterable {
        case changes
        case closedOnHolidays = "closed_on_holidays"
        case enabled, holidays, live, places, slots, status
    }
}

/// spec: PlaceOut
public struct PlaceOut: Codable, Sendable, Hashable {
    public let address: String?
    public let id: UUID?
    public let mapsUrl: String?
    public let name: String
    /// "Next to the fountain": shown with the place (WP3 places editor).
    public var note: String? = nil
    public let wazeUrl: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case address, id
        case mapsUrl = "maps_url"
        case name, note
        case wazeUrl = "waze_url"
    }
}

/// spec: ChangeOut
public struct ChangeOut: Codable, Sendable, Hashable, Identifiable {
    public let date: LocalDate
    public let end: String?
    public let id: UUID
    public let kind: String
    public let note: String?
    public let place: PlaceOut?
    public let start: String?

    enum CodingKeys: String, CodingKey, CaseIterable { case date, end, id, kind, note, place, start }
}

/// spec: LiveOut
public struct LiveOut: Codable, Sendable, Hashable {
    public let on: Bool
    public let place: PlaceOut?
    public let startedAt: Date?
    public let until: Date?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case on, place
        case startedAt = "started_at"
        case until
    }
}

/// spec: StallTodayOut
public struct StallTodayOut: Codable, Sendable, Hashable {
    public let closure: ClosureOut?
    public let current: OpeningOut?
    public let live: Bool
    public let next: OpeningOut?
    public let open: Bool
    public let today: [OpeningOut]

    enum CodingKeys: String, CodingKey, CaseIterable { case closure, current, live, next, open, today }
}

/// spec: ClosureOut
public struct ClosureOut: Codable, Sendable, Hashable {
    public let date: LocalDate
    public let holiday: Bool
    public let holidayNameEn: String?
    public let holidayNameHe: String?
    public let note: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case date, holiday
        case holidayNameEn = "holiday_name_en"
        case holidayNameHe = "holiday_name_he"
        case note
    }
}

/// spec: OpeningOut
public struct OpeningOut: Codable, Sendable, Hashable {
    public let endsAt: Date
    public let place: PlaceOut
    public let source: String
    public let startsAt: Date

    enum CodingKeys: String, CodingKey, CaseIterable {
        case endsAt = "ends_at"
        case place, source
        case startsAt = "starts_at"
    }
}

/// spec: LiveIn
public struct LiveIn: Codable, Sendable, Hashable {
    public var note: String?
    public var placeId: UUID?
    public var placeName: String?
    public var until: String?

    public init(placeId: UUID? = nil, placeName: String? = nil, until: String? = nil, note: String? = nil) {
        self.placeId = placeId
        self.placeName = placeName
        self.until = until
        self.note = note
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case note
        case placeId = "place_id"
        case placeName = "place_name"
        case until
    }
}

/// spec: ChangeIn
public struct ChangeIn: Codable, Sendable, Hashable {
    public var date: LocalDate
    public var end: String?
    public var kind: String
    public var note: String?
    public var placeId: UUID?
    public var placeName: String?
    public var start: String?

    public init(date: LocalDate, kind: String, start: String? = nil, end: String? = nil, placeId: UUID? = nil, placeName: String? = nil, note: String? = nil) {
        self.date = date
        self.kind = kind
        self.start = start
        self.end = end
        self.placeId = placeId
        self.placeName = placeName
        self.note = note
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case date, end, kind, note
        case placeId = "place_id"
        case placeName = "place_name"
        case start
    }
}

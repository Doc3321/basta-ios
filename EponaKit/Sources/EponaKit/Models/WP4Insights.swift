import Foundation

// Insights and decisions depth (WP4): the evening briefing's settings and filling a day's stock
// from the forecast (`app/modules/insights/router.py`), "worth ~₪X" before acting
// (`app/modules/decisions/router.py`), the device test push (`notifications/router.py`) and the
// broadcasts' opt-in list and sending rules (`app/modules/broadcasts/router.py`).

// MARK: the evening briefing's settings

/// The parts of `GET /v1/insights/setup` the briefing settings read.
/// spec: InsightsSetupOut
public struct InsightsSetupOut: Codable, Sendable, Hashable {
    public let forecast: Bool
    public let insights: Bool
    public let settings: InsightsSettingsOut

    enum CodingKeys: String, CodingKey, CaseIterable { case forecast, insights, settings }
}

/// Every field has a server default, so each may be absent.
/// spec: InsightsSettingsOut
public struct InsightsSettingsOut: Codable, Sendable, Hashable {
    public let aiInsight: Bool?
    public let briefingEnabled: Bool?
    public let briefingTime: String?
    public let channels: [String]?
    public let markdownLeadMinutes: Int?
    public let markdownThresholdPct: Int?
    public let whatsappPhone: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case aiInsight = "ai_insight"
        case briefingEnabled = "briefing_enabled"
        case briefingTime = "briefing_time"
        case channels
        case markdownLeadMinutes = "markdown_lead_minutes"
        case markdownThresholdPct = "markdown_threshold_pct"
        case whatsappPhone = "whatsapp_phone"
    }
}

/// `PUT /v1/insights/settings` replaces the whole row, so the markdown rules the briefing screen
/// doesn't edit are sent back as they were (the web does the same).
/// spec: InsightsSettingsIn
public struct InsightsSettingsIn: Codable, Sendable, Hashable {
    public var aiInsight: Bool?
    public var briefingEnabled: Bool?
    public var briefingTime: String?
    public var channels: [String]?
    public var markdownLeadMinutes: Int?
    public var markdownThresholdPct: Int?
    public var whatsappPhone: String?

    public init(
        briefingEnabled: Bool, briefingTime: String, channels: [String], whatsappPhone: String?,
        aiInsight: Bool, markdownLeadMinutes: Int?, markdownThresholdPct: Int?
    ) {
        self.briefingEnabled = briefingEnabled
        self.briefingTime = briefingTime
        self.channels = channels
        self.whatsappPhone = whatsappPhone
        self.aiInsight = aiInsight
        self.markdownLeadMinutes = markdownLeadMinutes
        self.markdownThresholdPct = markdownThresholdPct
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case aiInsight = "ai_insight"
        case briefingEnabled = "briefing_enabled"
        case briefingTime = "briefing_time"
        case channels
        case markdownLeadMinutes = "markdown_lead_minutes"
        case markdownThresholdPct = "markdown_threshold_pct"
        case whatsappPhone = "whatsapp_phone"
    }
}

// MARK: filling the stock from the forecast

/// `branch_id` nil = every branch of the forecast.
/// spec: ApplyForecastIn
public struct ApplyForecastIn: Codable, Sendable, Hashable {
    public var branchId: UUID?
    public var day: LocalDate

    public init(day: LocalDate, branchId: UUID?) {
        self.day = day
        self.branchId = branchId
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case day
    }
}

/// spec: ApplyForecastOut
public struct ApplyForecastOut: Codable, Sendable, Hashable {
    public let day: LocalDate
    public let updated: Int

    enum CodingKeys: String, CodingKey, CaseIterable { case day, updated }
}

// MARK: "worth ~₪X" before acting

/// One suggestion to price: a transfer (product, from, to, quantity) or an end-of-day deal
/// (product, new price, regular price, left now, expected left at closing).
/// spec: DecisionEstimateItem
public struct DecisionEstimateItem: Codable, Sendable, Hashable {
    public var expectedLeft: Int?
    public var fromBranchId: UUID?
    /// `transfer` or `markdown`.
    public var kind: String
    public var left: Int?
    public var priceAgorot: Int?
    public var productId: UUID
    public var quantity: Int?
    public var regularAgorot: Int?
    public var toBranchId: UUID?

    public init(kind: String, productId: UUID) {
        self.kind = kind
        self.productId = productId
    }

    public static func transfer(product: UUID, from: UUID, to: UUID, quantity: Int) -> DecisionEstimateItem {
        var item = DecisionEstimateItem(kind: "transfer", productId: product)
        item.fromBranchId = from
        item.toBranchId = to
        item.quantity = max(1, quantity)
        return item
    }

    public static func markdown(product: UUID, priceAgorot: Int, regularAgorot: Int, left: Int, expectedLeft: Int) -> DecisionEstimateItem {
        var item = DecisionEstimateItem(kind: "markdown", productId: product)
        item.priceAgorot = max(0, priceAgorot)
        item.regularAgorot = max(0, regularAgorot)
        item.left = max(0, left)
        item.expectedLeft = max(0, expectedLeft)
        return item
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case expectedLeft = "expected_left"
        case fromBranchId = "from_branch_id"
        case kind, left
        case priceAgorot = "price_agorot"
        case productId = "product_id"
        case quantity
        case regularAgorot = "regular_agorot"
        case toBranchId = "to_branch_id"
    }
}

/// spec: DecisionEstimatesIn
public struct DecisionEstimatesIn: Codable, Sendable, Hashable {
    public var day: LocalDate?
    /// At most 50 per call.
    public var items: [DecisionEstimateItem]

    public init(items: [DecisionEstimateItem], day: LocalDate? = nil) {
        self.items = items
        self.day = day
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case day, items }
}

/// spec: DecisionEstimatesOut
public struct DecisionEstimatesOut: Codable, Sendable, Hashable {
    /// In the order asked.
    public let items: [DecisionEstimateOut]

    enum CodingKeys: String, CodingKey, CaseIterable { case items }
}

/// `agorot` nil = no estimate (unknown product, a stand outside the caller's, missing numbers).
/// spec: DecisionEstimateOut
public struct DecisionEstimateOut: Codable, Sendable, Hashable {
    public let agorot: Int?
    public let facts: [String: JSONValue]?

    enum CodingKeys: String, CodingKey, CaseIterable { case agorot, facts }
}

// MARK: the device test push

/// spec: PushTestOut
public struct PushTestOut: Codable, Sendable, Hashable {
    public let devices: Int

    enum CodingKeys: String, CodingKey, CaseIterable { case devices }
}

// MARK: broadcasts: who agreed to get updates, and the sending rules

public enum BroadcastOptInStatus: String, OpenEnum, CaseIterable {
    case optedIn = "opted_in"
    case optedOut = "opted_out"
    case none
    case unknown
    public static var unknownValue: BroadcastOptInStatus { .unknown }
}

/// spec: OptInRow
public struct BroadcastOptInRow: Codable, Sendable, Hashable, Identifiable {
    public let clientId: UUID
    public let consentedAt: Date?
    public let demo: Bool
    public let hasPhone: Bool
    public let name: String
    public let source: String?
    public let status: BroadcastOptInStatus

    public var id: UUID { clientId }

    public init(clientId: UUID, consentedAt: Date?, demo: Bool, hasPhone: Bool, name: String, source: String?, status: BroadcastOptInStatus) {
        self.clientId = clientId
        self.consentedAt = consentedAt
        self.demo = demo
        self.hasPhone = hasPhone
        self.name = name
        self.source = source
        self.status = status
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case clientId = "client_id"
        case consentedAt = "consented_at"
        case demo
        case hasPhone = "has_phone"
        case name, source, status
    }
}

/// Recording consent needs a note (how the customer agreed); taking it back doesn't.
/// spec: OptInIn
public struct BroadcastOptInIn: Codable, Sendable, Hashable {
    public var note: String?
    /// `opted_in` or `opted_out`.
    public var status: String

    public init(status: BroadcastOptInStatus, note: String?) {
        self.status = status == .optedIn ? "opted_in" : "opted_out"
        self.note = note
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case note, status }
}

/// spec: BroadcastSettingsIn
public struct BroadcastSettingsIn: Codable, Sendable, Hashable {
    public var fixedFriday: String?
    public var fixedSaturday: String?
    public var holidays: Bool?
    /// `off`, `sunset` or `fixed`.
    public var shabbatMode: String
    public var smsFallback: Bool?

    public init(shabbatMode: String, fixedFriday: String?, fixedSaturday: String?, holidays: Bool, smsFallback: Bool) {
        self.shabbatMode = shabbatMode
        self.fixedFriday = fixedFriday
        self.fixedSaturday = fixedSaturday
        self.holidays = holidays
        self.smsFallback = smsFallback
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case fixedFriday = "fixed_friday"
        case fixedSaturday = "fixed_saturday"
        case holidays
        case shabbatMode = "shabbat_mode"
        case smsFallback = "sms_fallback"
    }
}

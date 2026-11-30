import Foundation

// Operations rules, notifications and reports (`app/modules/ops_rules`, `docs/runbooks/ops-rules.md`):
// the bell, smart transfers, the supply split, learned factors, the rules list, the audit log and
// report exports.

// MARK: the bell (`/v1/ops/notifications`)

/// spec: NotificationsOut
public struct NotificationsOut: Codable, Sendable, Hashable {
    public var items: [NotificationOut]
    public var unread: Int

    enum CodingKeys: String, CodingKey, CaseIterable { case items, unread }
}

/// spec: NotificationOut
public struct NotificationOut: Codable, Sendable, Hashable, Identifiable {
    /// A one-tap action on the bell sheet (a transfer from the alert, or open its screen).
    public let action: NotificationActionOut?
    /// The rule type of the alert behind it (`ops_rules/catalog.py`), when there is one.
    public let alertType: String?
    public let bodyEn: String?
    public let bodyHe: String?
    /// The stand's name, when it's about one.
    public let branch: String?
    public let createdAt: Date
    public let id: UUID
    public let kind: String
    public var read: Bool
    public let severity: String
    public let titleEn: String
    public let titleHe: String
    public let url: String?

    public func title(_ locale: AppLocale) -> String { locale == .en ? titleEn : titleHe }
    public func body(_ locale: AppLocale) -> String? { locale == .en ? bodyEn : bodyHe }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case action
        case alertType = "alert_type"
        case bodyEn = "body_en"
        case bodyHe = "body_he"
        case branch
        case createdAt = "created_at"
        case id, kind, read, severity
        case titleEn = "title_en"
        case titleHe = "title_he"
        case url
    }
}

public enum NotificationActionKind: String, OpenEnum, CaseIterable {
    case transfer, open
    case unknown
    public static var unknownValue: NotificationActionKind { .unknown }
}

/// spec: NotificationActionOut
public struct NotificationActionOut: Codable, Sendable, Hashable {
    /// The ops alert whose transfer the action makes (`POST /v1/ops/alerts/{id}/transfer`).
    public let alertId: UUID?
    public let kind: NotificationActionKind
    public let labelEn: String
    public let labelHe: String
    public let quantity: Int?

    public func label(_ locale: AppLocale) -> String { locale == .en ? labelEn : labelHe }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case alertId = "alert_id"
        case kind
        case labelEn = "label_en"
        case labelHe = "label_he"
        case quantity
    }
}

/// spec: UnreadOut
public struct UnreadOut: Codable, Sendable, Hashable {
    public let unread: Int

    enum CodingKeys: String, CodingKey, CaseIterable { case unread }
}

// MARK: the big red alert (`GET /v1/ops/notifications/urgent`)

/// spec: UrgentOut
public struct UrgentOut: Codable, Sendable, Hashable {
    public let items: [UrgentAlertOut]

    enum CodingKeys: String, CodingKey, CaseIterable { case items }
}

/// One unread top-priority alert of the last day for the big red banner: the reason in words,
/// the stand, and the products involved with their photos. `id` is the notification's id
/// (dismissed with `POST /v1/ops/notifications/{id}/read`).
/// spec: UrgentAlertOut
public struct UrgentAlertOut: Codable, Sendable, Hashable, Identifiable {
    public let alertType: String?
    public let bodyEn: String?
    public let bodyHe: String?
    /// The stand's name, when it's about one.
    public let branch: String?
    public let createdAt: Date
    public let id: UUID
    /// `critical` (red) or `transfer` (the bell's transfer suggestion, shown while it stands).
    public let kind: String?
    public let products: [UrgentProductOut]
    public let titleEn: String
    public let titleHe: String
    /// The live transfer that answers it (computed by the API when served; nil: plain alert).
    public let transfer: UrgentTransferOut?
    /// The office path where it's handled (mapped by `DeepLink`).
    public let url: String?

    public var isCritical: Bool { kind != "transfer" }

    public func title(_ locale: AppLocale) -> String { locale == .en && !titleEn.isEmpty ? titleEn : titleHe }
    public func body(_ locale: AppLocale) -> String? {
        if locale == .en, let bodyEn, !bodyEn.isEmpty { return bodyEn }
        return bodyHe
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case alertType = "alert_type"
        case bodyEn = "body_en"
        case bodyHe = "body_he"
        case branch
        case createdAt = "created_at"
        case id, kind, products
        case titleEn = "title_en"
        case titleHe = "title_he"
        case transfer, url
    }
}

/// The control center's live transfer suggestion behind an urgent alert
/// (`stall_ops/urgent_transfer.py`): the instruction, the reason from the numbers, each product
/// before and after, the revenue it saves and the exact batch body for "בצע".
/// spec: UrgentTransferOut
public struct UrgentTransferOut: Codable, Sendable, Hashable {
    public let approve: UrgentTransferApproveOut
    /// The caller moves stock (`supply:manage`): "בצע" and "אשר הגעה" show.
    public let canApprove: Bool?
    public let extraRevenueAgorot: Int?
    /// "עוד כ־₪X היום" in whole shekels (0: nothing to show).
    public let extraShekels: Int?
    public let extraUnits: Int?
    public let fromBranchId: UUID
    public let fromName: String
    public let headlineEn: String
    /// "קח 3 זרים מצומת כרכור והעבר למחנה 80".
    public let headlineHe: String
    public let lines: [UrgentTransferLineOut]
    public let reason: String?
    public let reasonEn: String
    public let reasonHe: String
    public let runsOutInMin: Int?
    public let toBranchId: UUID
    public let toName: String
    public let unitEn: String
    public let unitHe: String

    public func headline(_ locale: AppLocale) -> String { locale == .en && !headlineEn.isEmpty ? headlineEn : headlineHe }
    public func reasonText(_ locale: AppLocale) -> String { locale == .en && !reasonEn.isEmpty ? reasonEn : reasonHe }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case approve
        case canApprove = "can_approve"
        case extraRevenueAgorot = "extra_revenue_agorot"
        case extraShekels = "extra_shekels"
        case extraUnits = "extra_units"
        case fromBranchId = "from_branch_id"
        case fromName = "from_name"
        case headlineEn = "headline_en"
        case headlineHe = "headline_he"
        case lines, reason
        case reasonEn = "reason_en"
        case reasonHe = "reason_he"
        case runsOutInMin = "runs_out_in_min"
        case toBranchId = "to_branch_id"
        case toName = "to_name"
        case unitEn = "unit_en"
        case unitHe = "unit_he"
    }
}

/// One product of the transfer card: how many move, both stands now and once it arrives.
/// spec: UrgentTransferLineOut
public struct UrgentTransferLineOut: Codable, Sendable, Hashable, Identifiable {
    public let fromLeftAfter: Int
    public let fromLeftNow: Int
    public let nameEn: String
    public let nameHe: String
    public let photoUrl: String?
    public let priceAgorot: Int?
    public let productId: UUID
    public let quantity: Int
    public let toLeftAfter: Int
    public let toLeftNow: Int

    public var id: UUID { productId }
    public func name(_ locale: AppLocale) -> String { locale == .en && !nameEn.isEmpty ? nameEn : nameHe }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case fromLeftAfter = "from_left_after"
        case fromLeftNow = "from_left_now"
        case nameEn = "name_en"
        case nameHe = "name_he"
        case photoUrl = "photo_url"
        case priceAgorot = "price_agorot"
        case productId = "product_id"
        case quantity
        case toLeftAfter = "to_left_after"
        case toLeftNow = "to_left_now"
    }
}

/// The exact `POST /v1/stall-ops/transfers/batch` body for "בצע" (stable client uuids).
/// spec: UrgentTransferApproveOut
public struct UrgentTransferApproveOut: Codable, Sendable, Hashable {
    public let done: Bool?
    public let fromBranchId: UUID
    public let lines: [UrgentTransferApproveLineOut]
    public let toBranchId: UUID

    enum CodingKeys: String, CodingKey, CaseIterable {
        case done
        case fromBranchId = "from_branch_id"
        case lines
        case toBranchId = "to_branch_id"
    }
}

/// spec: UrgentTransferApproveLineOut
public struct UrgentTransferApproveLineOut: Codable, Sendable, Hashable {
    public let clientUuid: String
    public let productId: UUID
    public let quantity: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case clientUuid = "client_uuid"
        case productId = "product_id"
        case quantity
    }
}

/// spec: UrgentProductOut
public struct UrgentProductOut: Codable, Sendable, Hashable, Identifiable {
    /// Units left at the stand now (nil when the alert isn't about stock: the price shows).
    public let left: Int?
    public let nameEn: String
    public let nameHe: String
    /// A signed file link (relative to the office host).
    public let photoUrl: String?
    public let priceAgorot: Int
    public let productId: UUID
    /// Units the stand got today.
    public let supplied: Int?

    public var id: UUID { productId }
    public func name(_ locale: AppLocale) -> String { locale == .en && !nameEn.isEmpty ? nameEn : nameHe }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case left
        case nameEn = "name_en"
        case nameHe = "name_he"
        case photoUrl = "photo_url"
        case priceAgorot = "price_agorot"
        case productId = "product_id"
        case supplied
    }
}

// MARK: smart transfers (`/v1/ops/rebalance`, `/v1/ops/alerts`)

/// spec: RebalanceOut
public struct RebalanceOut: Codable, Sendable, Hashable {
    public let at: Date
    public let suggestions: [SuggestionOut]

    enum CodingKeys: String, CodingKey, CaseIterable { case at, suggestions }
}

/// A transfer worth making now. Also the body of `POST /v1/ops/rebalance/transfer` (the server
/// recomputes it before moving anything), so every property is kept.
/// spec: SuggestionOut
public struct SuggestionOut: Codable, Sendable, Hashable, Identifiable {
    public let day: LocalDate
    public let messageEn: String
    public let messageHe: String
    public let moves: [MoveOut]
    public let need: Int
    public let product: String
    public let productId: UUID
    public let quantity: Int
    public let toBranch: String
    public let toBranchId: UUID

    public var id: String { toBranchId.uuidString + ":" + productId.uuidString }
    public func message(_ locale: AppLocale) -> String { locale == .en ? messageEn : messageHe }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case day
        case messageEn = "message_en"
        case messageHe = "message_he"
        case moves, need, product
        case productId = "product_id"
        case quantity
        case toBranch = "to_branch"
        case toBranchId = "to_branch_id"
    }
}

/// spec: MoveOut
public struct MoveOut: Codable, Sendable, Hashable {
    public let fromBranch: String
    public let fromBranchId: UUID
    public let km: Double
    public let quantity: Int
    public let sourceRemaining: Int
    public let sourceVelocity: Double
    public let surplus: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case fromBranch = "from_branch"
        case fromBranchId = "from_branch_id"
        case km, quantity
        case sourceRemaining = "source_remaining"
        case sourceVelocity = "source_velocity"
        case surplus
    }
}

/// spec: TransferIn
public struct TransferIn: Codable, Sendable, Hashable {
    public var moves: [Int]?
    public var quantity: Int?

    public init(moves: [Int]? = nil, quantity: Int? = nil) {
        self.moves = moves
        self.quantity = quantity
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case moves, quantity }
}

/// spec: TransferOut
public struct TransferOut: Codable, Sendable, Hashable {
    public let quantity: Int
    public let transfers: [UUID]

    enum CodingKeys: String, CodingKey, CaseIterable { case quantity, transfers }
}

/// spec: OpsAlertsOut
public struct OpsAlertsOut: Codable, Sendable, Hashable {
    public let alerts: [OpsAlertOut]
    public let unread: Int

    enum CodingKeys: String, CodingKey, CaseIterable { case alerts, unread }
}

/// spec: OpsAlertOut
public struct OpsAlertOut: Codable, Sendable, Hashable, Identifiable {
    public var acted: Bool
    public let bodyEn: String
    public let bodyHe: String
    public let branch: String
    public let branchId: UUID?
    public let createdAt: Date
    public let id: UUID
    public var read: Bool
    public var resolved: Bool
    public let severity: String
    public let suggestion: SuggestionOut?
    public let titleEn: String
    public let titleHe: String
    public let type: String

    public func title(_ locale: AppLocale) -> String { locale == .en ? titleEn : titleHe }
    public func body(_ locale: AppLocale) -> String { locale == .en ? bodyEn : bodyHe }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case acted
        case bodyEn = "body_en"
        case bodyHe = "body_he"
        case branch
        case branchId = "branch_id"
        case createdAt = "created_at"
        case id, read, resolved, severity, suggestion
        case titleEn = "title_en"
        case titleHe = "title_he"
        case type
    }
}

// MARK: supply split (`/v1/ops/supply`)

/// spec: SupplyIn
public struct SupplyIn: Codable, Sendable, Hashable {
    public var bunch: Int?
    public var day: LocalDate
    public var productId: UUID
    public var total: Int

    public init(productId: UUID, day: LocalDate, total: Int, bunch: Int? = nil) {
        self.productId = productId
        self.day = day
        self.total = total
        self.bunch = bunch
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case bunch, day
        case productId = "product_id"
        case total
    }
}

/// spec: SupplyPlanOut
public struct SupplyPlanOut: Codable, Sendable, Hashable, Identifiable {
    public let allocated: Int
    public let bunch: Int
    public let createdAt: Date
    public let day: LocalDate
    public let id: UUID
    public let lines: [SupplyLineOut]
    public let product: String
    public let productId: UUID
    public let status: String
    public let total: Int
    public let unallocated: Int

    public var applied: Bool { status == "applied" }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case allocated, bunch
        case createdAt = "created_at"
        case day, id, lines, product
        case productId = "product_id"
        case status, total, unallocated
    }
}

/// spec: SupplyLineOut
public struct SupplyLineOut: Codable, Sendable, Hashable {
    public let branch: String
    public let branchId: UUID
    public let capped: Bool
    public let forecast: Int
    public let need: Int
    public let quantity: Int
    public let reason: String
    public let reasonEn: String
    public let reasonHe: String
    public let stock: Int

    public func reason(_ locale: AppLocale) -> String { locale == .en ? reasonEn : reasonHe }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branch
        case branchId = "branch_id"
        case capped, forecast, need, quantity, reason
        case reasonEn = "reason_en"
        case reasonHe = "reason_he"
        case stock
    }
}

/// spec: SupplyPlansOut
public struct SupplyPlansOut: Codable, Sendable, Hashable {
    public let plans: [SupplyPlanOut]

    enum CodingKeys: String, CodingKey, CaseIterable { case plans }
}

// MARK: learned factors (`/v1/ops/factors`)

/// spec: FactorsOut
public struct FactorsOut: Codable, Sendable, Hashable {
    public let backtest: [BacktestPointOut]
    public let baselineMape: Double?
    public let best: BestOut?
    public let fittedAt: Date?
    public let mape: Double?
    public let profile: [String: JSONValue]
    public let samples: Int
    public let stands: [String: String]
    public let summary: [String: JSONValue]?
    public let tomorrow: [FactorChipOut]
    public let upcoming: [WeatherDayOut]
    public let weatherProvider: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case backtest
        case baselineMape = "baseline_mape"
        case best
        case fittedAt = "fitted_at"
        case mape, profile, samples, stands, summary, tomorrow, upcoming
        case weatherProvider = "weather_provider"
    }
}

/// spec: BacktestPointOut
public struct BacktestPointOut: Codable, Sendable, Hashable {
    public let actual: Double
    public let day: LocalDate
    public let predicted: Double

    enum CodingKeys: String, CodingKey, CaseIterable { case actual, day, predicted }
}

/// spec: BestOut
public struct BestOut: Codable, Sendable, Hashable {
    public let hour: Int?
    public let hourShare: Double?
    public let stand: String?
    public let standPerDayAgorot: Double?
    public let weekday: Int?
    public let weekdayLift: Double?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case hour
        case hourShare = "hour_share"
        case stand
        case standPerDayAgorot = "stand_per_day_agorot"
        case weekday
        case weekdayLift = "weekday_lift"
    }
}

/// spec: FactorChipOut
public struct FactorChipOut: Codable, Sendable, Hashable {
    public let kind: String
    public let labelEn: String
    public let labelHe: String
    public let multiplier: Double

    public func label(_ locale: AppLocale) -> String { locale == .en ? labelEn : labelHe }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case kind
        case labelEn = "label_en"
        case labelHe = "label_he"
        case multiplier
    }
}

/// spec: WeatherDayOut
public struct WeatherDayOut: Codable, Sendable, Hashable {
    public let city: String
    public let day: LocalDate
    public let hot: Bool
    public let precipMm: Double?
    public let rainy: Bool
    public let tempMax: Double?
    public let tempMin: Double?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case city, day, hot
        case precipMm = "precip_mm"
        case rainy
        case tempMax = "temp_max"
        case tempMin = "temp_min"
    }
}

// MARK: rules (`/v1/ops/rules`)

/// spec: RulesOut
public struct RulesOut: Codable, Sendable, Hashable {
    public let canManage: Bool
    public let catalog: [RuleTypeOut]
    public var rules: [RuleOut]

    enum CodingKeys: String, CodingKey, CaseIterable {
        case canManage = "can_manage"
        case catalog, rules
    }
}

/// spec: RuleTypeOut
public struct RuleTypeOut: Codable, Sendable, Hashable, Identifiable {
    public let available: Bool
    /// The channels a new rule of this type starts with.
    public let channels: [String]
    public let dedupMinutes: Int
    public let describeEn: String
    public let describeHe: String
    public let group: String
    public let key: String
    public let nameEn: String
    public let nameHe: String
    public let params: [ParamOut]
    public let rebalance: Bool
    /// The fact providers (modules) it needs; a missing one makes it unavailable, never wrong.
    public let requires: [String]
    /// How a rule of this type can be limited (`business`, `branch`, `employee`, `product_type`).
    public let scopes: [String]
    public let severity: String
    public let wraps: String?

    public var id: String { key }
    public func name(_ locale: AppLocale) -> String { locale == .en ? nameEn : nameHe }
    public func describe(_ locale: AppLocale) -> String { locale == .en ? describeEn : describeHe }

    public init(key: String, group: String = "", nameHe: String = "", nameEn: String = "",
                describeHe: String = "", describeEn: String = "", params: [ParamOut] = [],
                requires: [String] = [], available: Bool = true, scopes: [String] = ["business"],
                severity: String = "warning", dedupMinutes: Int = 240, channels: [String] = ["inapp"],
                wraps: String? = nil, rebalance: Bool = false) {
        self.key = key
        self.group = group
        self.nameHe = nameHe
        self.nameEn = nameEn
        self.describeHe = describeHe
        self.describeEn = describeEn
        self.params = params
        self.requires = requires
        self.available = available
        self.scopes = scopes
        self.severity = severity
        self.dedupMinutes = dedupMinutes
        self.channels = channels
        self.wraps = wraps
        self.rebalance = rebalance
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case available, channels
        case dedupMinutes = "dedup_minutes"
        case describeEn = "describe_en"
        case describeHe = "describe_he"
        case group, key
        case nameEn = "name_en"
        case nameHe = "name_he"
        case params, rebalance, requires, scopes, severity, wraps
    }
}

/// spec: ParamOut
public struct ParamOut: Codable, Sendable, Hashable {
    public let defaultValue: Double
    public let key: String
    public let kind: String
    public let labelEn: String
    public let labelHe: String
    public let max: Double
    public let min: Double

    public init(key: String, kind: String, defaultValue: Double, min: Double, max: Double, labelHe: String = "", labelEn: String = "") {
        self.key = key
        self.kind = kind
        self.defaultValue = defaultValue
        self.min = min
        self.max = max
        self.labelHe = labelHe
        self.labelEn = labelEn
    }

    public func label(_ locale: AppLocale) -> String { locale == .en ? labelEn : labelHe }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case defaultValue = "default"
        case key, kind
        case labelEn = "label_en"
        case labelHe = "label_he"
        case max, min
    }
}

/// spec: RuleOut
public struct RuleOut: Codable, Sendable, Hashable, Identifiable {
    public let available: Bool
    public let channels: [String]?
    public let dedupMinutes: Int?
    public let describeEn: String
    public let describeHe: String
    public var enabled: Bool?
    public let fired7d: Int?
    public let id: UUID
    public let name: String?
    public var params: [String: JSONValue]?
    public let position: Int
    public let quietEnd: Int?
    public let quietStart: Int?
    public let roles: [String]?
    public let scopeIds: [String]?
    public let scopeKind: String?
    public let severity: String?
    public let type: String

    public var isOn: Bool { enabled ?? true }
    public func describe(_ locale: AppLocale) -> String { locale == .en ? describeEn : describeHe }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case available, channels
        case dedupMinutes = "dedup_minutes"
        case describeEn = "describe_en"
        case describeHe = "describe_he"
        case enabled
        case fired7d = "fired_7d"
        case id, name, params, position
        case quietEnd = "quiet_end"
        case quietStart = "quiet_start"
        case roles
        case scopeIds = "scope_ids"
        case scopeKind = "scope_kind"
        case severity, type
    }
}

/// The full rule as `PUT /v1/ops/rules/{id}` replaces it: built from the saved rule so only the
/// switch or the threshold the screen changed differs.
/// spec: RuleIn
public struct RuleIn: Codable, Sendable, Hashable {
    public var channels: [String]?
    public var dedupMinutes: Int?
    public var enabled: Bool?
    public var name: String?
    public var params: [String: JSONValue]?
    public var quietEnd: Int?
    public var quietStart: Int?
    public var roles: [String]?
    public var scopeIds: [String]?
    public var scopeKind: String?
    public var severity: String?
    public var type: String

    /// A new rule of a catalogue type, as the web's "כלל חדש" makes it: on, the whole chain, the
    /// type's own channels and repeat window; params left to the server's defaults.
    public init(type: RuleTypeOut) {
        channels = type.channels
        dedupMinutes = type.dedupMinutes
        enabled = true
        name = nil
        params = nil
        quietEnd = nil
        quietStart = nil
        roles = nil
        scopeIds = nil
        scopeKind = "business"
        severity = nil
        self.type = type.key
    }

    public init(rule: RuleOut) {
        channels = rule.channels
        dedupMinutes = rule.dedupMinutes
        enabled = rule.enabled
        name = rule.name
        params = rule.params
        quietEnd = rule.quietEnd
        quietStart = rule.quietStart
        roles = rule.roles
        scopeIds = rule.scopeIds
        scopeKind = rule.scopeKind
        severity = rule.severity
        type = rule.type
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case channels
        case dedupMinutes = "dedup_minutes"
        case enabled, name, params
        case quietEnd = "quiet_end"
        case quietStart = "quiet_start"
        case roles
        case scopeIds = "scope_ids"
        case scopeKind = "scope_kind"
        case severity, type
    }
}

/// "בדיקה על אתמול": the rule (saved or not) against a past day.
/// spec: PreviewIn
public struct PreviewIn: Codable, Sendable, Hashable {
    public let day: LocalDate?
    public let rule: RuleIn

    public init(rule: RuleIn, day: LocalDate? = nil) {
        self.rule = rule
        self.day = day
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case day, rule }
}

/// spec: OpsPreviewHitOut
public struct OpsPreviewHitOut: Codable, Sendable, Hashable {
    public let at: Date
    public let bodyEn: String
    public let bodyHe: String
    public let branch: String
    public let branchId: UUID?
    public let severity: String
    public let titleEn: String
    public let titleHe: String

    public func title(_ locale: AppLocale) -> String { locale == .en ? titleEn : titleHe }
    public func body(_ locale: AppLocale) -> String { locale == .en ? bodyEn : bodyHe }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case at
        case bodyEn = "body_en"
        case bodyHe = "body_he"
        case branch
        case branchId = "branch_id"
        case severity
        case titleEn = "title_en"
        case titleHe = "title_he"
    }
}

/// spec: OpsPreviewOut
public struct OpsPreviewOut: Codable, Sendable, Hashable {
    public let available: Bool
    public let byBranch: [String: Int]
    public let day: LocalDate
    public let hits: [OpsPreviewHitOut]

    enum CodingKeys: String, CodingKey, CaseIterable {
        case available
        case byBranch = "by_branch"
        case day, hits
    }
}

/// "לבדוק עכשיו": one pass of the rules now.
/// spec: OpsRunOut
public struct OpsRunOut: Codable, Sendable, Hashable {
    public let created: Int
    public let delivered: Int
    public let providers: [String]

    enum CodingKeys: String, CodingKey, CaseIterable { case created, delivered, providers }
}

// MARK: audit log (`/v1/ops/audit`, `audit:read`)

/// spec: OpsAuditOut
public struct OpsAuditOut: Codable, Sendable, Hashable {
    public let actions: [String]
    public let actors: [String: String]
    public let nextBefore: Date?
    public let rows: [OpsAuditRowOut]

    enum CodingKeys: String, CodingKey, CaseIterable {
        case actions, actors
        case nextBefore = "next_before"
        case rows
    }
}

/// spec: OpsAuditRowOut
public struct OpsAuditRowOut: Codable, Sendable, Hashable, Identifiable {
    public let action: String
    public let actor: String
    public let actorId: UUID?
    public let actorType: String
    public let branch: String
    public let branchId: String?
    public let createdAt: Date
    public let id: UUID
    public let meta: [String: JSONValue]
    public let targetType: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case action, actor
        case actorId = "actor_id"
        case actorType = "actor_type"
        case branch
        case branchId = "branch_id"
        case createdAt = "created_at"
        case id, meta
        case targetType = "target_type"
    }
}

// MARK: report exports (`/v1/ops/exports`)

public enum ExportKind: String, OpenEnum, CaseIterable {
    case dailyClose = "daily_close"
    case employeePerformance = "employee_performance"
    case sales, discounts
    case cashGaps = "cash_gaps"
    case transfers, alerts
    case businessData = "business_data"
    case unknown
    public static var unknownValue: ExportKind { .unknown }

    /// What the request form offers (the business data backup is the owner's web action).
    public static let requestable: [ExportKind] = [
        .sales, .dailyClose, .employeePerformance, .discounts, .cashGaps, .transfers, .alerts,
    ]
}

/// spec: OpsExportIn
public struct OpsExportIn: Codable, Sendable, Hashable {
    public var branchId: UUID?
    public var end: LocalDate
    public var format: String?
    public var kind: ExportKind
    public var locale: String?
    public var start: LocalDate

    public init(kind: ExportKind, start: LocalDate, end: LocalDate, branchId: UUID? = nil, format: String = "xlsx", locale: AppLocale = .he) {
        self.kind = kind
        self.start = start
        self.end = end
        self.branchId = branchId
        self.format = format
        self.locale = locale.rawValue
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case end, format, kind, locale, start
    }
}

/// spec: ExportJobsOut
public struct ExportJobsOut: Codable, Sendable, Hashable {
    public let jobs: [ExportJobOut]

    enum CodingKeys: String, CodingKey, CaseIterable { case jobs }
}

/// spec: ExportJobOut
public struct ExportJobOut: Codable, Sendable, Hashable, Identifiable {
    public let createdAt: Date
    public let error: String?
    public let filename: String?
    public let finishedAt: Date?
    public let format: String
    public let id: UUID
    public let kind: String
    public let params: [String: JSONValue]
    public let size: Int?
    public let status: String

    public var exportKind: ExportKind { ExportKind(rawValue: kind) ?? .unknown }
    public var done: Bool { status == "done" }
    public var failed: Bool { status == "failed" }
    public var waiting: Bool { status == "queued" || status == "running" }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case createdAt = "created_at"
        case error, filename
        case finishedAt = "finished_at"
        case format, id, kind, params, size, status
    }
}

// MARK: the business's features (`/v1/app-features`, ADR 0008)

public enum FeaturePlacement: String, OpenEnum, CaseIterable {
    case office, client, both
    case unknown
    public static var unknownValue: FeaturePlacement { .unknown }
}

/// spec: FeatureOut
public struct FeatureOut: Codable, Sendable, Hashable {
    public let enabled: Bool
    public let key: String
    public let placement: FeaturePlacement

    public init(key: String, enabled: Bool, placement: FeaturePlacement = .both) {
        self.key = key
        self.enabled = enabled
        self.placement = placement
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case enabled, key, placement }
}

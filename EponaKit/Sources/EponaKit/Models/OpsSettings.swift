import Foundation

// Stand settings ("הגדרות דוכנים", `GET/PUT /v1/stall-ops/settings`, `stall_ops/ops_router.py`;
// the web's `components/stall-ops/OpsSettings.tsx`): discount reasons and limits per role, alert
// thresholds, stock colours, the unit's name, transfers, stand presence, the daily target,
// bonuses and the leaderboard. Read with `ops:read`, changed with `ops:manage` by managers of
// every stand. `PUT` replaces nearly every field, so the screen sends back the whole object it
// loaded (bonus rules and expense categories included) with its edits.

/// spec: OpsSettingsIO
public struct StallOpsSettingsIO: Codable, Sendable, Hashable {
    /// Suggested stand transfers go out by themselves (managers can cancel).
    public var autoTransfers: Bool?
    public var bonusRules: [BonusRule]?
    public var cashGapAgorot: Int?
    /// The daily sales target per employee; nil = none.
    public var dailyTargetAgorot: Int?
    public var discountAlertCount: Int?
    public var discountAlertPct: Int?
    public var discountReasons: [DiscountReason]?
    /// Not edited here (the profit calculator's), sent back as loaded.
    public var expenseCategories: [String]?
    /// `named` | `anonymous`.
    public var leaderboardMode: String?
    /// Percent per role bundle (`stall_employee`, `shift_manager`, `branch_manager`, `manager`, …).
    public var maxDiscountPct: [String: Int]?
    public var missingAlertUnits: Int?
    /// Stand presence: off until the owner turns it on (each employee still consents).
    public var presenceEnabled: Bool?
    /// Minutes outside before the owner is alerted (the server keeps 5–60).
    public var presenceGraceMin: Int?
    /// Metres around the stand's point that count as at the stand (the server keeps 50–1000).
    public var presenceRadiusM: Int?
    /// Stock status: more than this share of the day's stock left is green…
    public var statusGreenPct: Int?
    /// …at or below this share (or `statusRedUnits`) is red; orange between.
    public var statusRedPct: Int?
    public var statusRedUnits: Int?
    public var transferExpiryMinutes: Int?
    public var unitEn: String?
    public var unitHe: String?
    /// Missing-stock alerts on WhatsApp too.
    public var whatsappAlerts: Bool?

    public init() {}

    enum CodingKeys: String, CodingKey, CaseIterable {
        case autoTransfers = "auto_transfers"
        case bonusRules = "bonus_rules"
        case cashGapAgorot = "cash_gap_agorot"
        case dailyTargetAgorot = "daily_target_agorot"
        case discountAlertCount = "discount_alert_count"
        case discountAlertPct = "discount_alert_pct"
        case discountReasons = "discount_reasons"
        case expenseCategories = "expense_categories"
        case leaderboardMode = "leaderboard_mode"
        case maxDiscountPct = "max_discount_pct"
        case missingAlertUnits = "missing_alert_units"
        case presenceEnabled = "presence_enabled"
        case presenceGraceMin = "presence_grace_min"
        case presenceRadiusM = "presence_radius_m"
        case statusGreenPct = "status_green_pct"
        case statusRedPct = "status_red_pct"
        case statusRedUnits = "status_red_units"
        case transferExpiryMinutes = "transfer_expiry_minutes"
        case unitEn = "unit_en"
        case unitHe = "unit_he"
        case whatsappAlerts = "whatsapp_alerts"
    }
}

/// A bonus for the team: the week's top seller (an amount), a percent over the daily target,
/// or a streak of days (an amount).
/// spec: BonusRule
public struct BonusRule: Codable, Sendable, Hashable {
    public var amountAgorot: Int?
    /// The streak's length (1–60).
    public var days: Int?
    /// `top_week` | `over_target` | `streak`.
    public var kind: String
    /// Over target: basis points (1% = 100).
    public var pctBps: Int?

    public init(kind: String, amountAgorot: Int? = nil, pctBps: Int? = nil, days: Int? = nil) {
        self.kind = kind
        self.amountAgorot = amountAgorot
        self.pctBps = pctBps
        self.days = days
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case days, kind
        case amountAgorot = "amount_agorot"
        case pctBps = "pct_bps"
    }
}

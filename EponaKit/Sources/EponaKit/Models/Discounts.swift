import Foundation

// MARK: "כמה סה״כ הנחות" (`GET /v1/stall-ops/discounts/summary`, `ops:read`)

/// One breakdown row: a reason, employee, stand or product with its discounts.
/// spec: DiscountGroupOut
public struct DiscountGroupOut: Codable, Sendable, Hashable, Identifiable {
    public let amountAgorot: Int
    /// The reason key, or the worker / stand / product id ("" when unknown).
    public let key: String
    /// The reason's Hebrew label, or the employee's / stand's / product's name.
    public let label: String
    /// The reason's (or product's) English label, when the business has one.
    public let labelEn: String?
    public let lines: Int

    public var id: String { key }

    /// The label in the app's language, falling back to Hebrew.
    public func name(locale: String) -> String {
        if locale == "en", let en = labelEn, !en.isEmpty { return en }
        return label
    }

    public init(amountAgorot: Int, key: String, label: String, labelEn: String? = nil, lines: Int) {
        self.amountAgorot = amountAgorot
        self.key = key
        self.label = label
        self.labelEn = labelEn
        self.lines = lines
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case amountAgorot = "amount_agorot"
        case key
        case label
        case labelEn = "label_en"
        case lines
    }
}

/// spec: DiscountDayOut
public struct DiscountDayOut: Codable, Sendable, Hashable, Identifiable {
    public let amountAgorot: Int
    public let day: LocalDate
    public let lines: Int

    public var id: LocalDate { day }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case amountAgorot = "amount_agorot"
        case day
        case lines
    }
}

/// The period's discounts (voided lines left out), breakdowns largest first; every number is
/// the API's (summed in SQL).
/// spec: DiscountsSummaryOut
public struct DiscountsSummaryOut: Codable, Sendable, Hashable {
    /// The average discount per line, in percent.
    public let avgPct: Double
    public let branchId: UUID?
    public let byDay: [DiscountDayOut]
    public let byProduct: [DiscountGroupOut]
    public let byReason: [DiscountGroupOut]
    public let byStand: [DiscountGroupOut]
    public let byWorker: [DiscountGroupOut]
    /// Discounted sales (a sale counts once).
    public let count: Int
    public let end: LocalDate
    /// Discounted sale lines.
    public let lines: Int
    /// The sales at list price: what was charged + the discounts.
    public let listRevenueAgorot: Int
    public let maxPct: Double
    /// What the period's completed sales charged.
    public let revenueAgorot: Int
    /// Discounts as a percent of the list-price sales (nil without sales).
    public let sharePct: Double?
    public let start: LocalDate
    public let totalAgorot: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case avgPct = "avg_pct"
        case branchId = "branch_id"
        case byDay = "by_day"
        case byProduct = "by_product"
        case byReason = "by_reason"
        case byStand = "by_stand"
        case byWorker = "by_worker"
        case count
        case end
        case lines
        case listRevenueAgorot = "list_revenue_agorot"
        case maxPct = "max_pct"
        case revenueAgorot = "revenue_agorot"
        case sharePct = "share_pct"
        case start
        case totalAgorot = "total_agorot"
    }
}

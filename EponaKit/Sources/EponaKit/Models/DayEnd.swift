import Foundation

// MARK: End of Day (`stall_ops/day_end.py`, the web's `DayEnd.tsx`): every number comes from the
// API; the app never recomputes them.

/// `POST /v1/stall-ops/day-end/close`: with open checklist lines it needs `overrideReason`.
/// spec: DayCloseIn
public struct DayCloseIn: Codable, Sendable, Hashable {
    public let acknowledgeWarnings: Bool?
    public let clientUuid: String
    public let day: LocalDate?
    public let note: String?
    public let overrideReason: String?

    public init(acknowledgeWarnings: Bool? = nil, clientUuid: String, day: LocalDate? = nil, note: String? = nil, overrideReason: String? = nil) {
        self.acknowledgeWarnings = acknowledgeWarnings
        self.clientUuid = clientUuid
        self.day = day
        self.note = note
        self.overrideReason = overrideReason
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case acknowledgeWarnings = "acknowledge_warnings"
        case clientUuid = "client_uuid"
        case day
        case note
        case overrideReason = "override_reason"
    }
}

/// spec: DayClosingDetailOut
public struct DayClosingDetailOut: Codable, Sendable, Hashable {
    public let closing: DayClosingOut
    public let report: DayEndReportOut

    enum CodingKeys: String, CodingKey, CaseIterable {
        case closing
        case report
    }
}

/// A closed (or reopened) day in the history.
/// spec: DayClosingOut
public struct DayClosingOut: Codable, Sendable, Hashable, Identifiable {
    public let bitAgorot: Int
    public let cashAgorot: Int
    public let changes: [DayEndChangeOut]?
    public let closedAt: Date
    public let closedByName: String
    public let day: LocalDate
    public let discrepancies: Int
    public let discrepancyAgorot: Int
    public let expensesAgorot: Int
    public let id: UUID
    public let netAgorot: Int
    public let note: String?
    public let overrideReason: String?
    public let payboxAgorot: Int
    public let previousId: UUID?
    public let reopenReason: String?
    public let reopenedAt: Date?
    public let reopenedByName: String?
    public let revenueAgorot: Int
    public let status: String
    public let unverified: Int
    public let warnings: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case bitAgorot = "bit_agorot"
        case cashAgorot = "cash_agorot"
        case changes
        case closedAt = "closed_at"
        case closedByName = "closed_by_name"
        case day
        case discrepancies
        case discrepancyAgorot = "discrepancy_agorot"
        case expensesAgorot = "expenses_agorot"
        case id
        case netAgorot = "net_agorot"
        case note
        case overrideReason = "override_reason"
        case payboxAgorot = "paybox_agorot"
        case previousId = "previous_id"
        case reopenReason = "reopen_reason"
        case reopenedAt = "reopened_at"
        case reopenedByName = "reopened_by_name"
        case revenueAgorot = "revenue_agorot"
        case status
        case unverified
        case warnings
    }
}

/// spec: DayEndBonusOut
public struct DayEndBonusOut: Codable, Sendable, Hashable {
    public let amountAgorot: Int
    public let competition: String
    public let name: String
    public let place: Int
    public let workerId: UUID?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case amountAgorot = "amount_agorot"
        case competition
        case name
        case place
        case workerId = "worker_id"
    }
}

/// spec: DayEndChangeOut
public struct DayEndChangeOut: Codable, Sendable, Hashable, Identifiable {
    public let after: Int
    public let before: Int
    public let field: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case after
        case before
        case field
    }
}

/// One line of "רשימת בדיקה לפני סגירה"; `info` lines never block.
/// spec: DayEndCheckOut
public struct DayEndCheckOut: Codable, Sendable, Hashable, Identifiable {
    public let amountAgorot: Int?
    public let count: Int?
    public let info: Bool?
    public let key: String
    public let names: [String]?
    public let ok: Bool

    enum CodingKeys: String, CodingKey, CaseIterable {
        case amountAgorot = "amount_agorot"
        case count
        case info
        case key
        case names
        case ok
    }
}

/// One employee at one stand: money by method, expected vs counted cash, sales, stock left.
/// spec: DayEndEmployeeOut
public struct DayEndEmployeeOut: Codable, Sendable, Hashable, Identifiable {
    public let bitAgorot: Int
    public let branchId: UUID
    public let branchName: String
    public let cardAgorot: Int
    public let cashSalesAgorot: Int
    public let closedAt: Date?
    public let countedCashAgorot: Int?
    public let differenceAgorot: Int?
    public let expectedCashAgorot: Int
    public let name: String
    public let payboxAgorot: Int
    public let salesCount: Int?
    public let status: String
    public let stockLeft: Int?
    public let totalSalesAgorot: Int
    public let unitsSold: Int?
    public let workerId: UUID

    enum CodingKeys: String, CodingKey, CaseIterable {
        case bitAgorot = "bit_agorot"
        case branchId = "branch_id"
        case branchName = "branch_name"
        case cardAgorot = "card_agorot"
        case cashSalesAgorot = "cash_sales_agorot"
        case closedAt = "closed_at"
        case countedCashAgorot = "counted_cash_agorot"
        case differenceAgorot = "difference_agorot"
        case expectedCashAgorot = "expected_cash_agorot"
        case name
        case payboxAgorot = "paybox_agorot"
        case salesCount = "sales_count"
        case status
        case stockLeft = "stock_left"
        case totalSalesAgorot = "total_sales_agorot"
        case unitsSold = "units_sold"
        case workerId = "worker_id"
    }

    public var id: String { "\(workerId.uuidString):\(branchId.uuidString)" }
}

/// סגירת יום (`GET /v1/stall-ops/day-end`): the day's report, frozen when the day is closed
/// (then `closing` is set), live otherwise.
/// spec: DayEndOut
public struct DayEndOut: Codable, Sendable, Hashable {
    public let canClose: Bool
    public let closing: DayClosingOut?
    public let report: DayEndReportOut

    enum CodingKeys: String, CodingKey, CaseIterable {
        case canClose = "can_close"
        case closing
        case report
    }
}

/// spec: DayEndPaymentsOut
public struct DayEndPaymentsOut: Codable, Sendable, Hashable {
    public let buckets: [DayEndProofBucketOut]
    public let totalAgorot: Int
    public let transactions: Int
    public let unresolved: Int
    public let verifiedAgorot: Int
    public let verifiedCount: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case buckets
        case totalAgorot = "total_agorot"
        case transactions
        case unresolved
        case verifiedAgorot = "verified_agorot"
        case verifiedCount = "verified_count"
    }
}

/// spec: DayEndProofBucketOut
public struct DayEndProofBucketOut: Codable, Sendable, Hashable, Identifiable {
    public let amountAgorot: Int
    public let bucket: String
    public let count: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case amountAgorot = "amount_agorot"
        case bucket
        case count
    }
}

/// The whole business's day: summary, employees' tills, stands, receipts, warnings and the
/// closing checklist. Built by the API only; the app shows it as is.
/// spec: DayEndReportOut
public struct DayEndReportOut: Codable, Sendable, Hashable {
    public let blocked: Bool?
    public let bonuses: [DayEndBonusOut]?
    public let checklist: [DayEndCheckOut]?
    public let day: LocalDate
    public let discrepancies: Int
    public let discrepancyAgorot: Int
    public let employees: [DayEndEmployeeOut]
    public let generatedAt: Date
    public let payments: DayEndPaymentsOut
    public let stands: [DayEndStandOut]?
    public let summary: DayEndSummaryOut
    public let transfers: DayEndTransfersOut?
    public let warnings: [DayEndWarningOut]
    public let weekday: Int?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case blocked
        case bonuses
        case checklist
        case day
        case discrepancies
        case discrepancyAgorot = "discrepancy_agorot"
        case employees
        case generatedAt = "generated_at"
        case payments
        case stands
        case summary
        case transfers
        case warnings
        case weekday
    }
}

/// spec: DayEndStandOut
public struct DayEndStandOut: Codable, Sendable, Hashable, Identifiable {
    public let branchId: UUID
    public let employees: Int
    public let name: String
    public let products: [DayEndStockLineOut]?
    public let revenueAgorot: Int
    public let salesCount: Int
    public let stockLeft: Int
    public let unitsSold: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case employees
        case name
        case products
        case revenueAgorot = "revenue_agorot"
        case salesCount = "sales_count"
        case stockLeft = "stock_left"
        case unitsSold = "units_sold"
    }
}

/// spec: DayEndStockLineOut
public struct DayEndStockLineOut: Codable, Sendable, Hashable, Identifiable {
    public let left: Int
    public let nameEn: String
    public let nameHe: String
    public let productId: UUID

    enum CodingKeys: String, CodingKey, CaseIterable {
        case left
        case nameEn = "name_en"
        case nameHe = "name_he"
        case productId = "product_id"
    }
}

/// Net = revenue − goods − wages − bonuses − expenses (no VAT).
/// spec: DayEndSummaryOut
public struct DayEndSummaryOut: Codable, Sendable, Hashable {
    public let bitAgorot: Int
    public let bonusesAgorot: Int
    public let cardAgorot: Int
    public let cashAgorot: Int
    public let discountsAgorot: Int
    public let expensesAgorot: Int
    public let goodsAgorot: Int
    public let netAgorot: Int
    public let payboxAgorot: Int
    public let revenueAgorot: Int
    public let salesCount: Int?
    public let units: Int
    public let wagesAgorot: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case bitAgorot = "bit_agorot"
        case bonusesAgorot = "bonuses_agorot"
        case cardAgorot = "card_agorot"
        case cashAgorot = "cash_agorot"
        case discountsAgorot = "discounts_agorot"
        case expensesAgorot = "expenses_agorot"
        case goodsAgorot = "goods_agorot"
        case netAgorot = "net_agorot"
        case payboxAgorot = "paybox_agorot"
        case revenueAgorot = "revenue_agorot"
        case salesCount = "sales_count"
        case units
        case wagesAgorot = "wages_agorot"
    }
}

/// spec: DayEndTransfersOut
public struct DayEndTransfersOut: Codable, Sendable, Hashable {
    public let done: Int?
    public let doneUnits: Int?
    public let pending: Int?
    public let pendingUnits: Int?
    public let suggested: Int?
    public let suggestedDone: Int?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case done
        case doneUnits = "done_units"
        case pending
        case pendingUnits = "pending_units"
        case suggested
        case suggestedDone = "suggested_done"
    }
}

/// spec: DayEndWarningOut
public struct DayEndWarningOut: Codable, Sendable, Hashable, Identifiable {
    public let amountAgorot: Int
    public let count: Int
    public let kind: String
    public let names: [String]
    public let severity: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case amountAgorot = "amount_agorot"
        case count
        case kind
        case names
        case severity
    }
}

/// spec: DayReopenIn
public struct DayReopenIn: Codable, Sendable, Hashable {
    public let reason: String

    public init(reason: String) {
        self.reason = reason
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case reason
    }
}

// Stable list identities for SwiftUI.
public extension DayEndStandOut { var id: UUID { branchId } }
public extension DayEndStockLineOut { var id: UUID { productId } }
public extension DayEndProofBucketOut { var id: String { bucket } }
public extension DayEndWarningOut { var id: String { kind } }
public extension DayEndCheckOut { var id: String { key } }
public extension DayEndChangeOut { var id: String { field } }

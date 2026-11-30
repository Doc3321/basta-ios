import Foundation

// Stock reports ("דיווחי מלאי", `stall_ops/stock_reports.py`, the web's
// `components/control/StockReports.tsx`): what employees reported as damaged, returned or short
// (fewer arrived than approved). Their stock doesn't change until a manager (`supply:manage`, their
// stands) approves; rejecting keeps it theirs. Sales are the only thing that lowers an
// employee's stock on its own.

/// A report's (or an employee's sale-correction request's) decision state.
public enum StallReviewStatus: String, OpenEnum, CaseIterable {
    case pending, approved, rejected
    case unknown
    public static var unknownValue: StallReviewStatus { .unknown }

    /// The three filters the managers' queues offer (the API's `status` query).
    public static let filters: [StallReviewStatus] = [.pending, .approved, .rejected]
}

/// What the employee reported.
public enum StockReportKind: String, OpenEnum, CaseIterable {
    case waste, returned, short
    case unknown
    public static var unknownValue: StockReportKind { .unknown }
}

/// One employee's report, waiting for (or after) a manager's decision.
/// spec: StockReportOut
public struct StockReportOut: Codable, Sendable, Hashable, Identifiable {
    public let branchId: UUID
    public let branchName: String
    public let createdAt: Date
    public let decidedAt: Date?
    public let decisionNote: String?
    public let id: UUID
    public let kind: StockReportKind
    /// The employee's own words.
    public let note: String?
    /// The employee's photo (a signed file link).
    public let photoUrl: String?
    public let productEn: String
    public let productHe: String
    public let productId: UUID
    public let productPhotoUrl: String?
    public let quantity: Int
    /// Waste: `wilted` | `broken` | `damaged` | `stolen` | `other`; a short delivery:
    /// `short_delivery`.
    public let reason: String?
    public let status: StallReviewStatus
    public let workerId: UUID
    public let workerName: String

    public func product(locale: String) -> String {
        locale == "en" && !productEn.isEmpty ? productEn : productHe
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, kind, note, quantity, reason, status
        case branchId = "branch_id"
        case branchName = "branch_name"
        case createdAt = "created_at"
        case decidedAt = "decided_at"
        case decisionNote = "decision_note"
        case photoUrl = "photo_url"
        case productEn = "product_en"
        case productHe = "product_he"
        case productId = "product_id"
        case productPhotoUrl = "product_photo_url"
        case workerId = "worker_id"
        case workerName = "worker_name"
    }
}

/// "אישור – להוריד מהמלאי" / "לא מאשר", with an optional note to the employee.
/// spec: StockReportDecisionIn
public struct StockReportDecisionIn: Codable, Sendable, Hashable {
    public let approve: Bool
    public let note: String?

    public init(approve: Bool, note: String?) {
        self.approve = approve
        self.note = note
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case approve, note }
}

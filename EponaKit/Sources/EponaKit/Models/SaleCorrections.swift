import Foundation

// Correcting recorded sales (`stall_ops/sale_edit.py`, `sale_requests.py`; the web's
// `components/control/EmployeeSales.tsx`, `SaleRequests.tsx` and `stall-ops/MySales.tsx`):
// managers (`ops:manage`) edit or cancel a sale from an employee's מכירות tab, always with a
// reason; employees only ask ("דווח על טעות", a request of kind `sale_edit`) and managers decide
// those on "בקשות לתיקון מכירה". Sales are never deleted and no refund is issued.

/// A recorded sale's state on the lists.
public enum ManagedSaleStatus: String, OpenEnum, CaseIterable {
    case completed, held, cancelled
    case unknown
    public static var unknownValue: ManagedSaleStatus { .unknown }
}

/// Which close locks a sale's day (`service.locked_kinds`): the worker's till, the stand, or End
/// of Day. The first two are reopened under סגירות קופה, End of Day under סגירת יום.
public enum SaleLockKind: String, OpenEnum, CaseIterable {
    case station, branch
    case dayEnd = "day_end"
    case unknown
    public static var unknownValue: SaleLockKind { .unknown }
}

/// A correction (or a request for one): new details, or cancelling the sale.
public enum SaleCorrectionKind: String, OpenEnum, CaseIterable {
    case edit, cancel
    case unknown
    public static var unknownValue: SaleCorrectionKind { .unknown }
}

/// One line of a recorded sale. Lines never move: a removed line stays with quantity 0.
/// spec: ManagedSaleLineOut
public struct ManagedSaleLineOut: Codable, Sendable, Hashable {
    /// Added by a correction (another product that was really sold).
    public let added: Bool
    public let line: Int
    public let name: String
    public let productId: UUID?
    public let quantity: Int
    public let totalAgorot: Int
    public let unitPriceAgorot: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case added, line, name, quantity
        case productId = "product_id"
        case totalAgorot = "total_agorot"
        case unitPriceAgorot = "unit_price_agorot"
    }
}

/// Who corrected a sale, when, why, and the total before → after.
/// spec: SaleCorrectionOut
public struct SaleCorrectionOut: Codable, Sendable, Hashable, Identifiable {
    public let afterMethod: String
    public let afterTotalAgorot: Int
    public let at: Date
    public let beforeMethod: String
    public let beforeTotalAgorot: Int
    public let byName: String
    public let id: UUID
    public let kind: SaleCorrectionKind
    public let reason: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case at, id, kind, reason
        case afterMethod = "after_method"
        case afterTotalAgorot = "after_total_agorot"
        case beforeMethod = "before_method"
        case beforeTotalAgorot = "before_total_agorot"
        case byName = "by_name"
    }
}

/// One recorded sale, with its payment check, its corrections and whether it can be corrected.
/// spec: ManagedSaleOut
public struct ManagedSaleOut: Codable, Sendable, Hashable, Identifiable {
    public let autoVerified: Bool
    public let branchId: UUID
    public let branchName: String
    public let clientUuid: String
    public let corrected: Bool
    public let corrections: [SaleCorrectionOut]
    public let day: LocalDate
    /// A manager may correct it now (not cancelled, not locked, no gift card / coupon / reward).
    public let editable: Bool
    public let id: UUID
    public let items: [ManagedSaleLineOut]
    /// Its day is closed (`lockedBy` says which close).
    public let locked: Bool
    public let lockedBy: SaleLockKind?
    /// `cash` | `bit` | `paybox` | `card`.
    public let method: String
    /// The employee must report it: no payment photo, or a fault on the receipt.
    public let mustReport: Bool?
    public let proofReview: String?
    public let proofStatus: String?
    public let reportReasons: [String]?
    /// The employee's correction request on it, if any.
    public let requestStatus: StallReviewStatus?
    public let soldAt: Date
    public let status: ManagedSaleStatus
    public let tipAgorot: Int
    public let totalAgorot: Int
    public let workerId: UUID?
    public let workerName: String?

    /// The method as the till's enum (nil for a method this build doesn't know).
    public var payMethod: PayMethod? { PayMethod(rawValue: method) }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case corrected, corrections, day, editable, id, items, locked, method, status
        case autoVerified = "auto_verified"
        case branchId = "branch_id"
        case branchName = "branch_name"
        case clientUuid = "client_uuid"
        case lockedBy = "locked_by"
        case mustReport = "must_report"
        case proofReview = "proof_review"
        case proofStatus = "proof_status"
        case reportReasons = "report_reasons"
        case requestStatus = "request_status"
        case soldAt = "sold_at"
        case tipAgorot = "tip_agorot"
        case totalAgorot = "total_agorot"
        case workerId = "worker_id"
        case workerName = "worker_name"
    }
}

/// A product a correction can add or swap in, at its list price.
/// spec: SaleProductOut
public struct SaleProductOut: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public let name: String
    public let priceAgorot: Int

    public init(id: UUID, name: String, priceAgorot: Int) {
        self.id = id
        self.name = name
        self.priceAgorot = priceAgorot
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, name
        case priceAgorot = "price_agorot"
    }
}

/// One day's sales (`GET /v1/stall-ops/sales` for a worker, `GET /v1/station/sales` for me).
/// spec: ManagedSalesOut
public struct ManagedSalesOut: Codable, Sendable, Hashable {
    public let count: Int
    public let day: LocalDate
    public let products: [SaleProductOut]
    public let sales: [ManagedSaleOut]
    public let totalAgorot: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case count, day, products, sales
        case totalAgorot = "total_agorot"
    }
}

/// A line of a correction: an existing `line` (quantity 0 removes it, a price replaces it) or a
/// new `product_id`.
/// spec: SaleLineIn
public struct SaleLineIn: Codable, Sendable, Hashable {
    public let line: Int?
    public let productId: UUID?
    public let quantity: Int
    public let unitPriceAgorot: Int?

    public init(line: Int? = nil, productId: UUID? = nil, quantity: Int, unitPriceAgorot: Int? = nil) {
        self.line = line
        self.productId = productId
        self.quantity = quantity
        self.unitPriceAgorot = unitPriceAgorot
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case line, quantity
        case productId = "product_id"
        case unitPriceAgorot = "unit_price_agorot"
    }
}

/// "שמירת התיקון" (`POST /v1/stall-ops/sales/{id}/edit`, idempotent by `client_uuid`).
/// spec: SaleEditIn
public struct SaleEditIn: Codable, Sendable, Hashable {
    public let clientUuid: String
    public let lines: [SaleLineIn]
    public let method: PayMethod?
    public let reason: String
    /// A lower amount actually paid (nil: the items' total).
    public let totalAgorot: Int?

    public init(clientUuid: String, lines: [SaleLineIn], method: PayMethod?, reason: String, totalAgorot: Int?) {
        self.clientUuid = clientUuid
        self.lines = lines
        self.method = method
        self.reason = reason
        self.totalAgorot = totalAgorot
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case lines, method, reason
        case clientUuid = "client_uuid"
        case totalAgorot = "total_agorot"
    }
}

/// "ביטול המכירה" (`POST /v1/stall-ops/sales/{id}/cancel`, idempotent by `client_uuid`).
/// spec: SaleCancelIn
public struct SaleCancelIn: Codable, Sendable, Hashable {
    public let clientUuid: String
    public let reason: String

    public init(clientUuid: String, reason: String) {
        self.clientUuid = clientUuid
        self.reason = reason
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case reason
        case clientUuid = "client_uuid"
    }
}

/// An employee's "דווח על טעות" as the managers see it: the sale now and the sale asked for.
/// spec: SaleCorrectionRequestOut
public struct SaleCorrectionRequestOut: Codable, Sendable, Hashable, Identifiable {
    public let branchId: UUID
    public let branchName: String
    public let createdAt: Date
    public let decidedAt: Date?
    public let decidedByName: String?
    public let decisionNote: String?
    public let id: UUID
    public let kind: SaleCorrectionKind
    public let photoUrl: String?
    public let reason: String
    public let requestedItems: [ManagedSaleLineOut]
    public let requestedMethod: String?
    public let requestedTotalAgorot: Int?
    public let sale: ManagedSaleOut
    public let status: StallReviewStatus
    public let workerId: UUID?
    public let workerName: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, kind, reason, sale, status
        case branchId = "branch_id"
        case branchName = "branch_name"
        case createdAt = "created_at"
        case decidedAt = "decided_at"
        case decidedByName = "decided_by_name"
        case decisionNote = "decision_note"
        case photoUrl = "photo_url"
        case requestedItems = "requested_items"
        case requestedMethod = "requested_method"
        case requestedTotalAgorot = "requested_total_agorot"
        case workerId = "worker_id"
        case workerName = "worker_name"
    }
}

/// "אשר תיקון" / "דחה בקשה", with an optional note to the employee.
/// spec: SaleRequestDecisionIn
public struct SaleRequestDecisionIn: Codable, Sendable, Hashable {
    public let approve: Bool
    public let note: String?

    public init(approve: Bool, note: String?) {
        self.approve = approve
        self.note = note
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case approve, note }
}

/// The sale part of a `sale_edit` request (`POST /v1/station/tickets`): creates the existing
/// "דווח על טעות" row for a manager.
/// spec: TicketSaleIn
public struct TicketSaleIn: Codable, Sendable, Hashable {
    public let action: SaleCorrectionKind?
    public let lines: [SaleLineIn]?
    /// cash / Bit / PayBox only (a card sale left as card sends none).
    public let method: PayMethod?
    public let saleId: UUID
    public let totalAgorot: Int?

    public init(saleId: UUID, action: SaleCorrectionKind, lines: [SaleLineIn]? = nil, method: PayMethod? = nil,
                totalAgorot: Int? = nil) {
        self.saleId = saleId
        self.action = action
        self.lines = lines
        self.method = method
        self.totalAgorot = totalAgorot
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case action, lines, method
        case saleId = "sale_id"
        case totalAgorot = "total_agorot"
    }
}

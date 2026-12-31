import Foundation

// Stall operations (`app/modules/stall_ops`, `docs/runbooks/stall-ops.md`): the employee's own
// station (`/v1/station`), supply requests, close of day, discounts with a reason, and the
// managers' live board (`/v1/stall-ops`). Money is integer agorot; counts are units.

/// The methods a station reports at the close (`stall_ops/logic.py::METHODS`).
public enum CloseMethod: String, CaseIterable, Sendable, Hashable, Codable {
    case cash, bit, paybox, card
}

// MARK: employee sign-in (back-office host only)

/// spec: StationAuthStartIn
public struct StationAuthStartIn: Codable, Sendable, Hashable {
    public let phone: String

    public init(phone: String) { self.phone = phone }

    enum CodingKeys: String, CodingKey, CaseIterable { case phone }
}

/// spec: StationAuthStartOut
public struct StationAuthStartOut: Codable, Sendable, Hashable {
    public let expiresIn: Int
    public let sent: Bool

    enum CodingKeys: String, CodingKey, CaseIterable {
        case expiresIn = "expires_in"
        case sent
    }
}

/// spec: StationAuthVerifyIn
public struct StationAuthVerifyIn: Codable, Sendable, Hashable {
    public let code: String
    public let phone: String

    public init(phone: String, code: String) {
        self.phone = phone
        self.code = code
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case code, phone }
}

// MARK: the station

/// spec: ExpectedLineOut
public struct ExpectedLineOut: Codable, Sendable, Hashable, Identifiable {
    public let nameEn: String
    public let nameHe: String
    public let priceAgorot: Int
    public let productId: UUID
    public let totalAgorot: Int
    /// The product's own counting word ("קופסאות"); nil = the business's.
    public let unitEn: String?
    public let unitHe: String?
    public let units: Int

    public var id: UUID { productId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case nameEn = "name_en"
        case nameHe = "name_he"
        case priceAgorot = "price_agorot"
        case productId = "product_id"
        case totalAgorot = "total_agorot"
        case unitEn = "unit_en"
        case unitHe = "unit_he"
        case units
    }

    public func name(locale: String) -> String {
        locale == "en" && !nameEn.isEmpty ? nameEn : nameHe
    }
}

/// The expected revenue's lines added up: the breakdown's bottom line (mirrors the web's
/// `control-logic.breakdownTotals`).
public enum ExpectedBreakdown {
    public static func totals(_ lines: [ExpectedLineOut]) -> (units: Int, totalAgorot: Int) {
        lines.reduce((0, 0)) { ($0.0 + $1.units, $0.1 + $1.totalAgorot) }
    }
}

/// spec: StationOut
public struct StationOut: Codable, Sendable, Hashable {
    /// Completed sales (held Bit/PayBox left out); never mixed with `expectedAgorot`.
    public let actualAgorot: Int?
    public let branchId: UUID
    public let branchName: String
    public let byMethod: [String: Int]
    public let close: CloseOut?
    public let day: LocalDate
    public let discountsCount: Int
    public let expenses: [ExpenseOut]
    /// Today's stock at list prices: what it brings if all of it sells.
    public let expectedAgorot: Int?
    /// The same per product ("10 × ₪10 = ₪100").
    public let expectedLines: [ExpectedLineOut]?
    public let lastSaleAt: Date?
    public let left: Int
    public let openingFloatAgorot: Int
    /// Reported by me, still waiting for a manager (and still my stock).
    public var pendingReports: [PendingReportOut]? = nil
    public let products: [StationProductOut]
    public let remainingValueAgorot: Int?
    public let requests: [SupplyRequestOut]
    public let salesAgorot: Int
    public let salesCount: Int
    public let shiftOpen: Bool
    public let sold: Int
    public let stationId: UUID?
    public let status: String
    public let supplied: Int
    public let workerId: UUID
    public let workerName: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case actualAgorot = "actual_agorot"
        case branchId = "branch_id"
        case branchName = "branch_name"
        case byMethod = "by_method"
        case close, day
        case discountsCount = "discounts_count"
        case expectedAgorot = "expected_agorot"
        case expectedLines = "expected_lines"
        case expenses
        case lastSaleAt = "last_sale_at"
        case left
        case openingFloatAgorot = "opening_float_agorot"
        case pendingReports = "pending_reports"
        case products
        case remainingValueAgorot = "remaining_value_agorot"
        case requests
        case salesAgorot = "sales_agorot"
        case salesCount = "sales_count"
        case shiftOpen = "shift_open"
        case sold
        case stationId = "station_id"
        case status, supplied
        case workerId = "worker_id"
        case workerName = "worker_name"
    }

    /// Closed (or approved) today: the day is locked for this employee.
    public var isClosed: Bool { close.map { $0.status != "reopened" } ?? false }
}

/// spec: StationProductOut
public struct StationProductOut: Codable, Sendable, Hashable, Identifiable {
    public let category: String?
    public let counted: Int?
    public let expected: Int
    public let issued: Int
    public let kind: String?
    public let missing: Int?
    public let nameEn: String
    public let nameHe: String
    public let productId: UUID
    public let received: Int
    public let returned: Int
    public let sold: Int
    public let supplied: Int
    public let transferIn: Int
    public let transferOut: Int
    public let waste: Int
    /// When it runs out (`GET /v1/station` only; nil: lasts to closing).
    public var etaAt: Date? = nil
    public var etaConfidence: EtaConfidence? = nil
    public var etaMin: Int? = nil
    public var priceAgorot: Int? = nil

    public var id: UUID { productId }

    public init(productId: UUID, nameHe: String, supplied: Int, sold: Int, expected: Int, waste: Int = 0, returned: Int = 0) {
        self.productId = productId
        self.nameHe = nameHe
        self.nameEn = ""
        self.category = nil
        self.kind = nil
        self.counted = nil
        self.missing = nil
        self.issued = supplied
        self.received = 0
        self.transferIn = 0
        self.transferOut = 0
        self.supplied = supplied
        self.sold = sold
        self.expected = expected
        self.waste = waste
        self.returned = returned
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case category, counted
        case etaAt = "eta_at"
        case etaConfidence = "eta_confidence"
        case etaMin = "eta_min"
        case expected, issued, kind, missing
        case nameEn = "name_en"
        case nameHe = "name_he"
        case priceAgorot = "price_agorot"
        case productId = "product_id"
        case received, returned, sold, supplied
        case transferIn = "transfer_in"
        case transferOut = "transfer_out"
        case waste
    }

    public func name(locale: String) -> String {
        locale == "en" && !nameEn.isEmpty ? nameEn : nameHe
    }
}

/// spec: ExpenseOut
public struct ExpenseOut: Codable, Sendable, Hashable, Identifiable {
    public let amountAgorot: Int
    public let category: String
    public let createdAt: Date
    public let hasPhoto: Bool
    public let id: UUID
    public let note: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case amountAgorot = "amount_agorot"
        case category
        case createdAt = "created_at"
        case hasPhoto = "has_photo"
        case id, note
    }
}

/// spec: StockLineIn
public struct StockLineIn: Codable, Sendable, Hashable {
    public let branchId: UUID?
    public let clientUuid: String
    public let note: String?
    public let photoId: UUID?
    public let productId: UUID
    public let quantity: Int
    public let reason: String?

    public init(productId: UUID, quantity: Int, reason: String?, note: String?, photoId: UUID?, clientUuid: String, branchId: UUID? = nil) {
        self.productId = productId
        self.quantity = quantity
        self.reason = reason
        self.note = note
        self.photoId = photoId
        self.clientUuid = clientUuid
        self.branchId = branchId
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case clientUuid = "client_uuid"
        case note
        case photoId = "photo_id"
        case productId = "product_id"
        case quantity, reason
    }
}

// MARK: supply requests

public enum SupplyStatus: String, OpenEnum, CaseIterable {
    case pending, approved, partial, rejected, received, cancelled
    case unknown
    public static var unknownValue: SupplyStatus { .unknown }
}

/// spec: SupplyRequestOut
public struct SupplyRequestOut: Codable, Sendable, Hashable, Identifiable {
    public let approvedQuantity: Int?
    public let branchId: UUID
    public let branchName: String
    public let createdAt: Date
    public let day: LocalDate
    public let decidedAt: Date?
    public let decisionNote: String?
    public let id: UUID
    public let note: String?
    public let productId: UUID
    public let productName: String
    public let quantity: Int
    public let receivedAt: Date?
    public let receivedQuantity: Int?
    public let sourceBranchId: UUID?
    public var status: String
    public let workerId: UUID
    public let workerName: String
    /// A restock request's part ordered from outside (a manager approves it); 0 or absent otherwise.
    public let externalQuantity: Int?
    /// A restock request's parts coming from nearby stands as pending stand transfers.
    public let transfers: [RestockSourceOut]?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case approvedQuantity = "approved_quantity"
        case externalQuantity = "external_quantity"
        case transfers
        case branchId = "branch_id"
        case branchName = "branch_name"
        case createdAt = "created_at"
        case day
        case decidedAt = "decided_at"
        case decisionNote = "decision_note"
        case id, note
        case productId = "product_id"
        case productName = "product_name"
        case quantity
        case receivedAt = "received_at"
        case receivedQuantity = "received_quantity"
        case sourceBranchId = "source_branch_id"
        case status
        case workerId = "worker_id"
        case workerName = "worker_name"
    }

    public var state: SupplyStatus { SupplyStatus(rawValue: status) ?? .unknown }

    /// Approved (in full or in part) and not yet confirmed by the employee.
    public var awaitingReceipt: Bool {
        (state == .approved || state == .partial) && receivedAt == nil && (approvedQuantity ?? 0) > 0
    }
}

/// spec: SupplyRequestIn
public struct SupplyRequestIn: Codable, Sendable, Hashable {
    public let branchId: UUID?
    public let clientUuid: String
    public let note: String?
    public let productId: UUID
    public let quantity: Int

    public init(productId: UUID, quantity: Int, note: String?, clientUuid: String, branchId: UUID? = nil) {
        self.productId = productId
        self.quantity = quantity
        self.note = note
        self.clientUuid = clientUuid
        self.branchId = branchId
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case clientUuid = "client_uuid"
        case note
        case productId = "product_id"
        case quantity
    }
}

/// spec: SupplyReceivedIn
public struct SupplyReceivedIn: Codable, Sendable, Hashable {
    public let quantity: Int?

    public init(quantity: Int?) { self.quantity = quantity }

    enum CodingKeys: String, CodingKey, CaseIterable { case quantity }
}

/// spec: SupplyDecisionIn
public struct SupplyDecisionIn: Codable, Sendable, Hashable {
    public let approvedQuantity: Int
    public let note: String?
    public let sourceBranchId: UUID?

    /// `approvedQuantity` 0 declines, less than asked is a partial approval.
    public init(approvedQuantity: Int, note: String? = nil, sourceBranchId: UUID? = nil) {
        self.approvedQuantity = approvedQuantity
        self.note = note
        self.sourceBranchId = sourceBranchId
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case approvedQuantity = "approved_quantity"
        case note
        case sourceBranchId = "source_branch_id"
    }
}

// MARK: close of day

/// spec: CloseOut
public struct CloseOut: Codable, Sendable, Hashable, Identifiable {
    public let approvedAt: Date?
    public let branchId: UUID
    public let branchName: String
    public let day: LocalDate
    public let expected: [String: Int]
    public let expensesAgorot: Int
    public let gaps: [String: Int]
    public let id: UUID
    public let missingUnits: Int
    public let netAgorot: Int
    public let note: String?
    public let openStations: [String]?
    public let products: [CloseProductOut]
    public let reported: [String: Int]
    public let salesAgorot: Int
    public let scope: String
    public let stationId: UUID?
    public let status: String
    public let submittedAt: Date
    public let workerId: UUID?
    public let workerName: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case approvedAt = "approved_at"
        case branchId = "branch_id"
        case branchName = "branch_name"
        case day, expected
        case expensesAgorot = "expenses_agorot"
        case gaps, id
        case missingUnits = "missing_units"
        case netAgorot = "net_agorot"
        case note
        case openStations = "open_stations"
        case products, reported
        case salesAgorot = "sales_agorot"
        case scope
        case stationId = "station_id"
        case status
        case submittedAt = "submitted_at"
        case workerId = "worker_id"
        case workerName = "worker_name"
    }
}

/// spec: CloseProductOut
public struct CloseProductOut: Codable, Sendable, Hashable, Identifiable {
    public let counted: Int
    public let expected: Int
    public let missing: Int
    public let nameEn: String
    public let nameHe: String
    public let productId: UUID

    public var id: UUID { productId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case counted, expected, missing
        case nameEn = "name_en"
        case nameHe = "name_he"
        case productId = "product_id"
    }

    public func name(locale: String) -> String {
        locale == "en" && !nameEn.isEmpty ? nameEn : nameHe
    }
}

/// spec: CloseIn
public struct CloseIn: Codable, Sendable, Hashable {
    public let branchId: UUID?
    /// The employee's own cash count from a photo ("צלם את הקופה"), kept on the close.
    public let cashCountId: UUID?
    public let clientUuid: String
    public let counts: [CloseCountIn]?
    public let day: LocalDate?
    public let expenses: [ExpenseIn]?
    public let note: String?
    public let photoExifAt: Date?
    public let reported: CloseReportedIn?
    public let tillPhotoId: UUID?
    public let zPhotoId: UUID?

    public init(
        clientUuid: String, counts: [CloseCountIn], reported: CloseReportedIn, expenses: [ExpenseIn],
        tillPhotoId: UUID?, zPhotoId: UUID?, photoExifAt: Date?, note: String?,
        branchId: UUID? = nil, day: LocalDate? = nil, cashCountId: UUID? = nil
    ) {
        self.cashCountId = cashCountId
        self.clientUuid = clientUuid
        self.counts = counts
        self.reported = reported
        self.expenses = expenses
        self.tillPhotoId = tillPhotoId
        self.zPhotoId = zPhotoId
        self.photoExifAt = photoExifAt
        self.note = note
        self.branchId = branchId
        self.day = day
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case cashCountId = "cash_count_id"
        case clientUuid = "client_uuid"
        case counts, day, expenses, note
        case photoExifAt = "photo_exif_at"
        case reported
        case tillPhotoId = "till_photo_id"
        case zPhotoId = "z_photo_id"
    }
}

/// spec: CloseCountIn
public struct CloseCountIn: Codable, Sendable, Hashable {
    public let counted: Int
    public let productId: UUID

    public init(productId: UUID, counted: Int) {
        self.productId = productId
        self.counted = counted
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case counted
        case productId = "product_id"
    }
}

/// spec: CloseReportedIn
public struct CloseReportedIn: Codable, Sendable, Hashable {
    public let bit: Int?
    public let card: Int?
    public let cash: Int?
    public let paybox: Int?

    public init(_ amounts: [CloseMethod: Int]) {
        cash = amounts[.cash] ?? 0
        bit = amounts[.bit] ?? 0
        paybox = amounts[.paybox] ?? 0
        card = amounts[.card] ?? 0
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case bit, card, cash, paybox }
}

/// spec: ExpenseIn
public struct ExpenseIn: Codable, Sendable, Hashable, Identifiable {
    public let amountAgorot: Int
    public let category: String
    public let clientUuid: String
    public let note: String?
    public let photoId: UUID?

    public var id: String { clientUuid }

    public init(amountAgorot: Int, category: String, note: String?, photoId: UUID?, clientUuid: String) {
        self.amountAgorot = amountAgorot
        self.category = category
        self.note = note
        self.photoId = photoId
        self.clientUuid = clientUuid
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case amountAgorot = "amount_agorot"
        case category
        case clientUuid = "client_uuid"
        case note
        case photoId = "photo_id"
    }
}

/// spec: BranchCloseIn
public struct BranchCloseIn: Codable, Sendable, Hashable {
    public let branchId: UUID
    public let clientUuid: String
    public let day: LocalDate?
    public let force: Bool?
    public let note: String?

    public init(branchId: UUID, clientUuid: String, force: Bool, note: String? = nil, day: LocalDate? = nil) {
        self.branchId = branchId
        self.clientUuid = clientUuid
        self.force = force
        self.note = note
        self.day = day
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case clientUuid = "client_uuid"
        case day, force, note
    }
}

// MARK: performance, wallet, leaderboard

/// spec: PerformanceOut
public struct PerformanceOut: Codable, Sendable, Hashable {
    public let days: [StallDaySales]
    public let monthAgorot: Int
    public let ofWeek: Int
    public let rankWeek: Int?
    public let streak: Int
    public let targetAgorot: Int?
    public let todayAgorot: Int
    public let todayCount: Int
    public let weekAgorot: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case days
        case monthAgorot = "month_agorot"
        case ofWeek = "of_week"
        case rankWeek = "rank_week"
        case streak
        case targetAgorot = "target_agorot"
        case todayAgorot = "today_agorot"
        case todayCount = "today_count"
        case weekAgorot = "week_agorot"
    }
}

/// spec: StallDaySales
public struct StallDaySales: Codable, Sendable, Hashable {
    public let day: LocalDate
    public let salesAgorot: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case day
        case salesAgorot = "sales_agorot"
    }
}

public enum StallPeriod: String, OpenEnum, CaseIterable {
    case day, week, month
    case unknown
    public static var unknownValue: StallPeriod { .unknown }
}

/// spec: WalletOut
public struct WalletOut: Codable, Sendable, Hashable {
    public let bonuses: [BonusOut]
    public let commissionAgorot: Int
    public let commissionBps: Int?
    public let end: LocalDate
    /// Always an estimate (hours × rate + commission + bonuses); payroll decides.
    public let estimate: Bool?
    public let history: [WalletPeriodOut]
    public let hourlyAgorot: Int
    public let hourlyRateAgorot: Int?
    public let minutes: Int
    public let period: StallPeriod
    public let salesAgorot: Int
    public let start: LocalDate
    /// What I took today, by method, and its sum.
    public var takingsToday: [WalletTakingOut]? = nil
    public var takingsTodayAgorot: Int? = nil
    public let totalAgorot: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case bonuses
        case commissionAgorot = "commission_agorot"
        case commissionBps = "commission_bps"
        case end, estimate, history
        case hourlyAgorot = "hourly_agorot"
        case hourlyRateAgorot = "hourly_rate_agorot"
        case minutes, period
        case salesAgorot = "sales_agorot"
        case start
        case takingsToday = "takings_today"
        case takingsTodayAgorot = "takings_today_agorot"
        case totalAgorot = "total_agorot"
    }
}

/// spec: WalletTakingOut
public struct WalletTakingOut: Codable, Sendable, Hashable, Identifiable {
    public let amountAgorot: Int
    public let count: Int
    public let method: String

    public var id: String { method }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case amountAgorot = "amount_agorot"
        case count, method
    }
}

/// spec: PendingReportOut
public struct PendingReportOut: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    /// `waste`, `returned` or `short`.
    public let kind: String
    public let nameEn: String
    public let nameHe: String
    public let quantity: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, kind
        case nameEn = "name_en"
        case nameHe = "name_he"
        case quantity
    }

    public func name(locale: String) -> String { locale == "en" && !nameEn.isEmpty ? nameEn : nameHe }
}

/// spec: BonusOut
public struct BonusOut: Codable, Sendable, Hashable {
    public let amountAgorot: Int
    public let earned: Bool
    public let kind: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case amountAgorot = "amount_agorot"
        case earned, kind
    }
}

/// spec: WalletPeriodOut
public struct WalletPeriodOut: Codable, Sendable, Hashable {
    public let end: LocalDate
    public let start: LocalDate
    public let totalAgorot: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case end, start
        case totalAgorot = "total_agorot"
    }
}

/// spec: StallLeaderboardOut
public struct StallLeaderboardOut: Codable, Sendable, Hashable {
    public let end: LocalDate
    public let meRank: Int?
    public let mode: String
    public let period: StallPeriod
    public let rows: [StallLeaderRow]
    public let start: LocalDate

    enum CodingKeys: String, CodingKey, CaseIterable {
        case end
        case meRank = "me_rank"
        case mode, period, rows, start
    }
}

/// spec: StallLeaderRow
public struct StallLeaderRow: Codable, Sendable, Hashable, Identifiable {
    public let branchName: String?
    public let count: Int
    public let me: Bool
    public let name: String
    public let rank: Int
    public let salesAgorot: Int
    public let streak: Int
    public let units: Int
    public let workerId: UUID?

    public var id: Int { rank }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchName = "branch_name"
        case count, me, name, rank
        case salesAgorot = "sales_agorot"
        case streak, units
        case workerId = "worker_id"
    }
}

// MARK: discounts

/// spec: DiscountReasonsOut
public struct DiscountReasonsOut: Codable, Sendable, Hashable {
    /// The signed-in seller's maximum percent (owners 100).
    public let maxPct: Int
    public let reasons: [DiscountReason]

    public init(maxPct: Int, reasons: [DiscountReason]) {
        self.maxPct = maxPct
        self.reasons = reasons
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case maxPct = "max_pct"
        case reasons
    }
}

/// spec: DiscountReason
public struct DiscountReason: Codable, Sendable, Hashable, Identifiable {
    public let en: String?
    public let he: String
    public let key: String
    public let noteRequired: Bool?
    /// May go above the seller's maximum percent (a damaged item).
    public let noLimit: Bool?

    public var id: String { key }

    public init(key: String, he: String, en: String? = nil, noteRequired: Bool = false, noLimit: Bool? = nil) {
        self.key = key
        self.he = he
        self.en = en
        self.noteRequired = noteRequired
        self.noLimit = noLimit
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case en, he, key
        case noteRequired = "note_required"
        case noLimit = "no_limit"
    }

    public func label(locale: String) -> String {
        locale == "en" ? (en.flatMap { $0.isEmpty ? nil : $0 } ?? he) : he
    }
}

// MARK: the managers' live board

/// spec: BoardOut
public struct BoardOut: Codable, Sendable, Hashable {
    public let day: LocalDate
    public let generatedAt: Date
    public let header: BoardHeader
    public let rows: [BoardRow]

    enum CodingKeys: String, CodingKey, CaseIterable {
        case day
        case generatedAt = "generated_at"
        case header, rows
    }
}

/// spec: BoardHeader
public struct BoardHeader: Codable, Sendable, Hashable {
    public let byMethod: [String: Int]
    public let cashInFieldAgorot: Int
    public let closedStations: Int
    public let missingUnits: Int
    public let onShift: Int
    public let onlineAgorot: Int
    public let pendingRequests: Int
    public let salesCount: Int
    public let totalAgorot: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case byMethod = "by_method"
        case cashInFieldAgorot = "cash_in_field_agorot"
        case closedStations = "closed_stations"
        case missingUnits = "missing_units"
        case onShift = "on_shift"
        case onlineAgorot = "online_agorot"
        case pendingRequests = "pending_requests"
        case salesCount = "sales_count"
        case totalAgorot = "total_agorot"
    }
}

/// spec: BoardRow
public struct BoardRow: Codable, Sendable, Hashable, Identifiable {
    public let branchId: UUID
    public let branchName: String
    public let byMethod: [String: Int]
    public let cashExpectedAgorot: Int
    public let discountsAgorot: Int
    public let discountsCount: Int
    public let kinds: [CountRow]
    public let lastSaleAt: Date?
    public let leftExpected: Int
    public let missing: Int?
    public let onShiftSince: Date?
    public let products: [CountRow]
    public let salesAgorot: Int
    public let salesCount: Int
    public let stationId: UUID?
    public let status: String
    public let supplied: Int
    public let workerId: UUID
    public let workerName: String

    public var id: String { "\(workerId.uuidString)-\(branchId.uuidString)" }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case branchName = "branch_name"
        case byMethod = "by_method"
        case cashExpectedAgorot = "cash_expected_agorot"
        case discountsAgorot = "discounts_agorot"
        case discountsCount = "discounts_count"
        case kinds
        case lastSaleAt = "last_sale_at"
        case leftExpected = "left_expected"
        case missing
        case onShiftSince = "on_shift_since"
        case products
        case salesAgorot = "sales_agorot"
        case salesCount = "sales_count"
        case stationId = "station_id"
        case status, supplied
        case workerId = "worker_id"
        case workerName = "worker_name"
    }
}

/// spec: CountRow
public struct CountRow: Codable, Sendable, Hashable {
    public let name: String
    public let quantity: Int

    enum CodingKeys: String, CodingKey, CaseIterable { case name, quantity }
}

// MARK: files (photos of waste, the till, the Z report, receipts)

/// spec: FileOut
public struct FileOut: Codable, Sendable, Hashable, Identifiable {
    public let contentType: String
    public let id: UUID
    public let purpose: String
    public let size: Int
    public let status: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case contentType = "content_type"
        case id, purpose, size, status
    }
}

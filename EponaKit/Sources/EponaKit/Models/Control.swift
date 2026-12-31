import Foundation

// The stand control center (`app/modules/stall_ops/control_router.py`,
// `docs/runbooks/stall-control-center.md`): the home (`GET /v1/stall-ops/control`), the
// employees and one employee, stand transfers confirmed by the receiving stand, the day opening
// (`POST /v1/stall-ops/stations/issue`) and the employee's receipt (`/v1/station/receipt`).
// Money is integer agorot; counts are units ("זרים").

/// A stand's or a worker's stock status (`stall_ops/logic.py::stock_status`): green / orange /
/// red, or nothing handed out yet today.
public enum StockStatus: String, OpenEnum, CaseIterable {
    case good, low, urgent
    /// Nothing handed out yet today (`"none"` on the wire; never shown as "0 of 0").
    case notHanded = "none"
    case unknown
    public static var unknownValue: StockStatus { .unknown }

    /// Red first, then orange, green, nothing handed out (`logic.STATUS_RANK`).
    public var rank: Int {
        switch self {
        case .urgent: 0
        case .low: 1
        case .good: 2
        case .notHanded: 3
        case .unknown: 4
        }
    }
}

/// What "דורש טיפול עכשיו" asks for (`ControlActionOut.kind`).
public enum ControlActionKind: String, OpenEnum, CaseIterable {
    case proof, transfer, restock, cash, unopened, discount
    case transferWaiting = "transfer_waiting"
    /// "לבדוק עם …": a worker has been away from their stand past the break allowance (stand
    /// presence). `away` is read the same way.
    case presence, away
    /// A product runs out within 90 minutes and no stand can spare it.
    case stockoutSoon = "stockout_soon"
    /// A stand selling well above / below a usual same weekday at this hour.
    case rush, slowdown
    case unknown
    public static var unknownValue: ControlActionKind { .unknown }
}

/// How sure an ETA is (`logic.outlook`): `low` reads "צפי חלקי".
public enum EtaConfidence: String, OpenEnum, CaseIterable {
    case high, medium, low
    case unknown
    public static var unknownValue: EtaConfidence { .unknown }
}

/// spec: StockoutProductOut
public struct StockoutProductOut: Codable, Sendable, Hashable, Identifiable {
    public let confidence: EtaConfidence
    /// Minutes until it runs out; nil when it lasts to closing.
    public let etaMin: Int?
    public let etaAt: Date?
    public let left: Int
    public let nameEn: String
    public let nameHe: String
    public let normalPacePerHour: Double?
    public let pacePerHour: Double
    public let photoUrl: String?
    public let priceAgorot: Int?
    public let productId: UUID
    public let sold: Int
    public let status: StockStatus
    public let supplied: Int

    public var id: UUID { productId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case confidence
        case etaMin = "eta_min"
        case etaAt = "eta_at"
        case left
        case nameEn = "name_en"
        case nameHe = "name_he"
        case normalPacePerHour = "normal_pace_per_hour"
        case pacePerHour = "pace_per_hour"
        case photoUrl = "photo_url"
        case priceAgorot = "price_agorot"
        case productId = "product_id"
        case sold, status, supplied
    }

    public func name(locale: String) -> String {
        locale == "en" && !nameEn.isEmpty ? nameEn : nameHe
    }
}

/// spec: TransferLineOut
public struct TransferLineOut: Codable, Sendable, Hashable, Identifiable {
    /// The most the sending stand can spare without running out before its closing + 30 min.
    public let maxQuantity: Int
    public let nameEn: String
    public let nameHe: String
    public let photoUrl: String?
    public let priceAgorot: Int?
    public let productId: UUID
    public let quantity: Int
    public let receiverEtaAfterMin: Int?
    public let receiverEtaMin: Int?
    public let receiverLeft: Int
    public let sourceEtaAfterMin: Int?
    public let sourceEtaMin: Int?
    public let sourceLeft: Int

    public var id: UUID { productId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case maxQuantity = "max_quantity"
        case nameEn = "name_en"
        case nameHe = "name_he"
        case photoUrl = "photo_url"
        case priceAgorot = "price_agorot"
        case productId = "product_id"
        case quantity
        case receiverEtaAfterMin = "receiver_eta_after_min"
        case receiverEtaMin = "receiver_eta_min"
        case receiverLeft = "receiver_left"
        case sourceEtaAfterMin = "source_eta_after_min"
        case sourceEtaMin = "source_eta_min"
        case sourceLeft = "source_left"
    }

    public func name(locale: String) -> String {
        locale == "en" && !nameEn.isEmpty ? nameEn : nameHe
    }
}

public enum StandTransferStatus: String, OpenEnum, CaseIterable {
    case pending, accepted, declined, cancelled, expired, ignored
    /// A manual transfer that was undone (`POST /transfers/manual/{batch}/undo`).
    case undone
    case unknown
    public static var unknownValue: StandTransferStatus { .unknown }
}

/// spec: StockThresholdsOut
public struct StockThresholdsOut: Codable, Sendable, Hashable {
    public let greenPct: Int
    public let redPct: Int
    public let redUnits: Int
    public let unitEn: String?
    public let unitHe: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case greenPct = "green_pct"
        case redPct = "red_pct"
        case redUnits = "red_units"
        case unitEn = "unit_en"
        case unitHe = "unit_he"
    }

    public var levels: StockThresholds { StockThresholds(greenPct: greenPct, redPct: redPct, redUnits: redUnits) }

    /// The business's word for a unit in this language ("זרים" / "bunches").
    public func unit(locale: String) -> String { StockUnit.word(he: unitHe, en: unitEn, locale: locale) }
}

/// spec: ControlTillOut
public struct ControlTillOut: Codable, Sendable, Hashable {
    public let bitAgorot: Int
    public let cardAgorot: Int
    public let cashAgorot: Int
    public let cashExpectedAgorot: Int
    public let heldAgorot: Int
    public let heldCount: Int
    public let otherAgorot: Int?
    public let payboxAgorot: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case bitAgorot = "bit_agorot"
        case cardAgorot = "card_agorot"
        case cashAgorot = "cash_agorot"
        case cashExpectedAgorot = "cash_expected_agorot"
        case heldAgorot = "held_agorot"
        case heldCount = "held_count"
        case otherAgorot = "other_agorot"
        case payboxAgorot = "paybox_agorot"
    }
}

/// spec: ControlStandOut
public struct ControlStandOut: Codable, Sendable, Hashable, Identifiable {
    /// Completed sales today (held Bit/PayBox left out).
    public let actualAgorot: Int?
    /// Units added or moved in after the opening.
    public var added: Int? = nil
    public let branchId: UUID
    /// The stand's units apart per counting word, the business's word first.
    public let byUnit: [UnitTotalsOut]?
    /// Today's stock at list prices (allocated × price), never mixed with sales.
    public let expectedAgorot: Int?
    public let expectedLines: [ExpectedLineOut]?
    public let left: Int
    public let name: String
    public let openNow: Bool
    /// Units the stand opened the day with, and what it sold.
    public var opening: Int? = nil
    public let ratePct: Int?
    public let remainingValueAgorot: Int?
    public let salesAgorot: Int
    public var sold: Int? = nil
    /// The product that runs out first before closing (nil when everything lasts).
    public let soonest: StockoutProductOut?
    public let status: StockStatus
    public let supplied: Int
    public let workers: [String]

    public var id: UUID { branchId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case actualAgorot = "actual_agorot"
        case added
        case branchId = "branch_id"
        case byUnit = "by_unit"
        case expectedAgorot = "expected_agorot"
        case expectedLines = "expected_lines"
        case left, name
        case openNow = "open_now"
        case opening
        case ratePct = "rate_pct"
        case remainingValueAgorot = "remaining_value_agorot"
        case salesAgorot = "sales_agorot"
        case sold, soonest, status, supplied, workers
    }
}

/// Today was closed with End of Day: the control center shows a fresh day until it is reopened.
/// spec: DayClosedOut
public struct DayClosedOut: Codable, Sendable, Hashable {
    public let closedAt: Date
    public let closedByName: String
    public let closingId: UUID
    public let day: LocalDate

    enum CodingKeys: String, CodingKey, CaseIterable {
        case closedAt = "closed_at"
        case closedByName = "closed_by_name"
        case closingId = "closing_id"
        case day
    }
}

/// spec: TopStandOut
public struct TopStandOut: Codable, Sendable, Hashable {
    public let branchId: UUID
    public let name: String
    public let salesAgorot: Int
    public var unitsSold: Int? = nil

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case name
        case salesAgorot = "sales_agorot"
        case unitsSold = "units_sold"
    }
}

/// spec: StandTransferSuggestionOut
public struct StandTransferSuggestionOut: Codable, Sendable, Hashable, Identifiable {
    /// "העברה של 6 ורדים מחדרה לנתניה עכשיו = עוד כ־₪180" (owner insights, templates only).
    public let earnSentenceEn: String?
    public let earnSentenceHe: String?
    /// The revenue the move adds today (conservative; the server's `logic.extra_revenue`).
    public let extraRevenueAgorot: Int?
    /// The same, rounded down for the screen ("עוד כ־₪180").
    public let extraShekels: Int?
    public let extraUnits: Int?
    public let fromBranchId: UUID
    public let fromLeft: Int
    public let fromName: String
    public let km: Double?
    /// Every product this sender gives this stand; the single-product fields are the first.
    public let lines: [TransferLineOut]?
    /// Revenue the receiving stand would miss without it (shortfall × price).
    public let lostAgorot: Int?
    public let photoUrl: String?
    public let productEn: String
    public let productHe: String
    public let productId: UUID
    public let quantity: Int
    /// `red` (the stand is in the red) or `pace` (at today's pace it runs out soon). Pending in
    /// the contract, like the three below (`check-models.py` → `PENDING_KEYS`).
    public let reason: TransferReason?
    /// At today's pace, minutes until the receiving stand runs out (`reason == pace`).
    public let runsOutInMin: Int?
    public let sentenceEn: String
    public let sentenceHe: String
    /// What the sending stand has left and sold today.
    /// Hours the sender's stock of these products lasts after the transfer (nil: past closing).
    public let sourceHoursOfStock: Double?
    public let sourceLeft: Int?
    public let sourceSold: Int?
    public let toBranchId: UUID
    public let toLeft: Int
    public let toName: String

    /// The products to move: the lines, or the single product for an older server.
    public var items: [TransferLineOut] {
        if let lines, !lines.isEmpty { return lines }
        return [
            TransferLineOut(
                maxQuantity: quantity, nameEn: productEn, nameHe: productHe, photoUrl: photoUrl,
                priceAgorot: nil, productId: productId, quantity: quantity,
                receiverEtaAfterMin: nil, receiverEtaMin: runsOutInMin, receiverLeft: toLeft,
                sourceEtaAfterMin: nil, sourceEtaMin: nil, sourceLeft: sourceLeft ?? fromLeft
            ),
        ]
    }

    /// One suggestion per receiving stand and product.
    public var id: String { "\(toBranchId.uuidString)-\(productId.uuidString)" }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case earnSentenceEn = "earn_sentence_en"
        case earnSentenceHe = "earn_sentence_he"
        case extraRevenueAgorot = "extra_revenue_agorot"
        case extraShekels = "extra_shekels"
        case extraUnits = "extra_units"
        case fromBranchId = "from_branch_id"
        case fromLeft = "from_left"
        case fromName = "from_name"
        case km, lines
        case lostAgorot = "lost_agorot"
        case photoUrl = "photo_url"
        case productEn = "product_en"
        case productHe = "product_he"
        case productId = "product_id"
        case quantity, reason
        case runsOutInMin = "runs_out_in_min"
        case sentenceEn = "sentence_en"
        case sentenceHe = "sentence_he"
        case sourceHoursOfStock = "source_hours_of_stock"
        case sourceLeft = "source_left"
        case sourceSold = "source_sold"
        case toBranchId = "to_branch_id"
        case toLeft = "to_left"
        case toName = "to_name"
    }

    /// The pace line ("ייגמר בעוד כ־40 דק׳") applies: a pace suggestion with its minutes.
    public var paceMinutes: Int? {
        guard reason == .pace, let m = runsOutInMin, m >= 0 else { return nil }
        return m
    }

    /// The server's sentence in this language ("ב-BIG נשארה יחידה אחת בלבד של גרברות…").
    public func sentence(locale: String) -> String {
        locale == "en" && !sentenceEn.isEmpty ? sentenceEn : sentenceHe
    }

    public func product(locale: String) -> String {
        locale == "en" && !productEn.isEmpty ? productEn : productHe
    }
}

/// spec: ControlActionOut
public struct ControlActionOut: Codable, Sendable, Hashable, Identifiable {
    public let facts: [String: JSONValue]
    public let key: String
    public let kind: ControlActionKind
    /// The line worded on the server from the facts only (templates, never a model); nil for
    /// kinds the screen words itself.
    public let sentenceEn: String?
    public let sentenceHe: String?

    /// The server's sentence in this language, when it sent one.
    public func sentence(locale: String) -> String? {
        let text = locale == "en" ? sentenceEn : sentenceHe
        return (text?.isEmpty ?? true) ? nil : text
    }

    public var id: String { key }

    /// A text fact ("branch", "worker"); numbers come back as their digits.
    public func text(_ name: String) -> String {
        switch facts[name] {
        case .string(let s): return s
        case .number(let n): return n == n.rounded() ? String(Int(n)) : String(n)
        default: return ""
        }
    }

    /// A number fact ("quantity", "left", "amount_agorot", "gap_agorot", "pct").
    public func int(_ name: String) -> Int {
        switch facts[name] {
        case .number(let n): return Int(n.rounded())
        case .string(let s): return Int(s) ?? 0
        default: return 0
        }
    }

    /// An id fact ("branch_id", "worker_id", "discount_id", …).
    public func uuid(_ name: String) -> UUID? {
        facts[name]?.string.flatMap(UUID.init(uuidString:))
    }

    // Last: the model checker reads every `case` after this line as a key.
    enum CodingKeys: String, CodingKey, CaseIterable {
        case facts, key, kind
        case sentenceEn = "sentence_en"
        case sentenceHe = "sentence_he"
    }
}

/// spec: StandTransferOut
public struct StandTransferOut: Codable, Sendable, Hashable, Identifiable {
    /// A manual transfer's batch (`source == "manual"`), the undo's id.
    public let batch: String?
    public let createdAt: Date
    public let day: LocalDate
    public let decidedAt: Date?
    public let expiresAt: Date?
    public let fromBranchId: UUID
    public let fromName: String
    public let id: UUID
    public let photoUrl: String?
    public let productEn: String
    public let productHe: String
    public let productId: UUID
    public let quantity: Int
    public let sentenceEn: String?
    public let sentenceHe: String?
    public let source: String
    public let status: StandTransferStatus
    public let toBranchId: UUID
    public let toName: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case batch
        case createdAt = "created_at"
        case day
        case decidedAt = "decided_at"
        case expiresAt = "expires_at"
        case fromBranchId = "from_branch_id"
        case fromName = "from_name"
        case id
        case photoUrl = "photo_url"
        case productEn = "product_en"
        case productHe = "product_he"
        case productId = "product_id"
        case quantity
        case sentenceEn = "sentence_en"
        case sentenceHe = "sentence_he"
        case source, status
        case toBranchId = "to_branch_id"
        case toName = "to_name"
    }

    public func product(locale: String) -> String {
        locale == "en" && !productEn.isEmpty ? productEn : productHe
    }
}

/// spec: ControlOut
public struct ControlOut: Codable, Sendable, Hashable {
    public let actions: [ControlActionOut]
    /// Actual revenue: completed sales (= recorded).
    public let actualAgorot: Int?
    /// The units the expected revenue counts ("34 זרים × מחיר").
    public let allocatedUnits: Int?
    public let asOf: Date
    public let bunchesLeft: Int
    public let bunchesSupplied: Int
    /// Today's money by method: confirmed adds up to `actualAgorot`, held to `heldAgorot`.
    public var confirmedByMethod: [String: Int]? = nil
    public let day: LocalDate
    /// Set once today is closed with End of Day: every figure is a fresh day's (zero, empty).
    public let dayClosed: DayClosedOut?
    /// The demo chain is loaded (owners get the "נתוני דוגמה" chip).
    public var demoLoaded: Bool? = nil
    public let discountsAgorot: Int
    public let discountsCount: Int
    /// "כמה עוד אפשר להרוויח היום": the transfer suggestions' extra revenue, summed.
    public let earnMoreAgorot: Int?
    /// The same, rounded down for the screen.
    public let earnMoreShekels: Int?
    /// Expected revenue from today's stock at list prices, never mixed with sales.
    public let expectedAgorot: Int?
    /// The same per product, summed over the stands ("10 × ₪10 = ₪100").
    public let expectedLines: [ExpectedLineOut]?
    public let forecastAgorot: Int
    /// What the forecast rests on: "history", "stock" (no same-weekday history yet: today's
    /// stock at list prices) or "none".
    public let forecastBasis: String?
    public let heldAgorot: Int
    public var heldByMethod: [String: Int]? = nil
    /// Today's units reconciled, `byUnit` apart per counting word (bunches, strawberry boxes).
    public let inventory: InventoryOut?
    public let pendingTransfers: [StandTransferOut]
    public let recordedAgorot: Int
    public let remainingValueAgorot: Int?
    /// "What's left" per product: units left now × list price.
    public let remainingLines: [ExpectedLineOut]?
    public let revenueProgressPct: Int?
    public let salesCount: Int
    public let scoped: Bool
    /// "מה נמכר היום" per product: units sold today × list price (the sold tile's sheet).
    public let soldLines: [ExpectedLineOut]?
    public let stands: [ControlStandOut]
    /// Stands with an employee at work now, of all of them.
    public var standsActive: Int? = nil
    public var standsTotal: Int? = nil
    public let suggestions: [StandTransferSuggestionOut]
    public let thresholds: StockThresholdsOut
    public let till: ControlTillOut
    public let topStand: TopStandOut?
    public let workersActive: Int
    public let workersTotal: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case actions
        case actualAgorot = "actual_agorot"
        case allocatedUnits = "allocated_units"
        case asOf = "as_of"
        case bunchesLeft = "bunches_left"
        case bunchesSupplied = "bunches_supplied"
        case confirmedByMethod = "confirmed_by_method"
        case day
        case dayClosed = "day_closed"
        case demoLoaded = "demo_loaded"
        case discountsAgorot = "discounts_agorot"
        case discountsCount = "discounts_count"
        case earnMoreAgorot = "earn_more_agorot"
        case earnMoreShekels = "earn_more_shekels"
        case expectedAgorot = "expected_agorot"
        case expectedLines = "expected_lines"
        case forecastAgorot = "forecast_agorot"
        case forecastBasis = "forecast_basis"
        case heldAgorot = "held_agorot"
        case heldByMethod = "held_by_method"
        case inventory
        case pendingTransfers = "pending_transfers"
        case recordedAgorot = "recorded_agorot"
        case remainingValueAgorot = "remaining_value_agorot"
        case remainingLines = "remaining_lines"
        case revenueProgressPct = "revenue_progress_pct"
        case salesCount = "sales_count"
        case scoped
        case soldLines = "sold_lines"
        case stands, suggestions, thresholds, till
        case standsActive = "stands_active"
        case standsTotal = "stands_total"
        case topStand = "top_stand"
        case workersActive = "workers_active"
        case workersTotal = "workers_total"
    }

    /// Nothing handed out anywhere today: the stands card becomes "open the day".
    public var nothingHandedOut: Bool { bunchesSupplied <= 0 }

    /// The suggestion a "transfer" action points at (same receiving stand and product).
    public func suggestion(for action: ControlActionOut) -> StandTransferSuggestionOut? {
        guard action.kind == .transfer else { return nil }
        let branch = action.uuid("branch_id")
        let product = action.uuid("product_id")
        return suggestions.first {
            $0.toBranchId == branch
                && ($0.productId == product || $0.items.contains { $0.productId == product })
        }
    }
}

// MARK: employees

/// spec: EmployeeRowOut
public struct EmployeeRowOut: Codable, Sendable, Hashable, Identifiable {
    /// Their completed sales today (held Bit/PayBox left out).
    public let actualAgorot: Int?
    public let branchId: UUID
    public let branchName: String
    /// Their role (`stall_employee`, `shift_manager`, …); nil without a sign-in.
    public var bundle: String? = nil
    public let closed: Bool
    public let confirmed: Bool
    /// Their stock today at list prices.
    public let expectedAgorot: Int?
    public let left: Int
    /// What they still hold, by product, each in its own word.
    public var leftLines: [ExpectedLineOut]? = nil
    public let name: String
    public let number: Int?
    public let onShift: Bool
    public let photoUrl: String?
    public let remainingValueAgorot: Int?
    /// Stand presence (pending in the contract); nil when the business doesn't use it.
    public let presence: EmployeePresenceOut?
    public let stationId: UUID
    public let status: StockStatus
    public let supplied: Int
    public let workerId: UUID

    public var id: UUID { stationId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case actualAgorot = "actual_agorot"
        case branchId = "branch_id"
        case branchName = "branch_name"
        case bundle, closed, confirmed
        case expectedAgorot = "expected_agorot"
        case left
        case leftLines = "left_lines"
        case name, number
        case onShift = "on_shift"
        case photoUrl = "photo_url"
        case presence
        case remainingValueAgorot = "remaining_value_agorot"
        case stationId = "station_id"
        case status, supplied
        case workerId = "worker_id"
    }
}

/// spec: EmployeeIdleOut
public struct EmployeeIdleOut: Codable, Sendable, Hashable, Identifiable {
    public let branchIds: [UUID]
    public var bundle: String? = nil
    public let name: String
    public let number: Int?
    public let photoUrl: String?
    public let workerId: UUID

    public var id: UUID { workerId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchIds = "branch_ids"
        case bundle, name, number
        case photoUrl = "photo_url"
        case workerId = "worker_id"
    }
}

/// spec: EmployeesOut
public struct EmployeesOut: Codable, Sendable, Hashable {
    /// Requests to join through open team links waiting for this viewer's approval.
    public var awaitingCount: Int?
    public let day: LocalDate
    /// Today was closed with End of Day: the list shows a fresh day.
    public var dayClosed: DayClosedOut? = nil
    public let idle: [EmployeeIdleOut]
    public let rows: [EmployeeRowOut]
    public let thresholds: StockThresholdsOut
    /// The stands' own totals: a handover between two workers counts once.
    public var totalLeft: Int? = nil
    public var totalSupplied: Int? = nil

    enum CodingKeys: String, CodingKey, CaseIterable {
        case awaitingCount = "awaiting_count"
        case day
        case dayClosed = "day_closed"
        case idle, rows, thresholds
        case totalLeft = "total_left"
        case totalSupplied = "total_supplied"
    }
}

/// spec: EmployeeProductOut
public struct EmployeeProductOut: Codable, Sendable, Hashable, Identifiable {
    /// Given to them today and still theirs to sell.
    public let allocated: Int?
    public let etaAt: Date?
    public let etaConfidence: EtaConfidence?
    /// Minutes until their stock of it runs out (nil: lasts to closing).
    public let etaMin: Int?
    public let kind: String?
    public let left: Int
    public let nameEn: String
    public let nameHe: String
    /// Units in one bucket/carton (`PackLogic`).
    public let packSize: Int?
    public let packUnit: String?
    public let photoUrl: String?
    public let productId: UUID
    public let sold: Int
    /// Of `left`, what they hold at the detail's `branchId` (their main station, where "+"
    /// writes). The − steppers take back from every station (`stations/take-back`), up to `left`.
    public let stationLeft: Int?
    public let status: StockStatus
    public let supplied: Int
    /// The product's own counting word ("קופסאות"); nil = the business's.
    public let unitEn: String?
    public let unitHe: String?

    public var id: UUID { productId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case allocated
        case etaAt = "eta_at"
        case etaConfidence = "eta_confidence"
        case etaMin = "eta_min"
        case kind, left
        case nameEn = "name_en"
        case nameHe = "name_he"
        case packSize = "pack_size"
        case packUnit = "pack_unit"
        case photoUrl = "photo_url"
        case productId = "product_id"
        case sold
        case stationLeft = "station_left"
        case status, supplied
        case unitEn = "unit_en"
        case unitHe = "unit_he"
    }

    public func name(locale: String) -> String {
        locale == "en" && !nameEn.isEmpty ? nameEn : nameHe
    }
}

/// spec: StockHistoryRowOut
public struct StockHistoryRowOut: Codable, Sendable, Hashable, Identifiable {
    public let at: Date
    public let by: String?
    public let id: UUID
    public let kind: String
    public let note: String?
    public let productEn: String
    public let productHe: String
    public let productId: UUID
    public let quantity: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case at, by, id, kind, note
        case productEn = "product_en"
        case productHe = "product_he"
        case productId = "product_id"
        case quantity
    }

    public func product(locale: String) -> String {
        locale == "en" && !productEn.isEmpty ? productEn : productHe
    }
}

/// spec: EmployeeDiscountOut
public struct EmployeeDiscountOut: Codable, Sendable, Hashable, Identifiable {
    public let amountAgorot: Int
    public let at: Date
    public let id: UUID
    public let note: String?
    public let pct: Int
    public let reason: String
    public let reviewed: Bool

    enum CodingKeys: String, CodingKey, CaseIterable {
        case amountAgorot = "amount_agorot"
        case at, id, note, pct, reason, reviewed
    }
}

/// spec: EmployeeDetailOut
public struct EmployeeDetailOut: Codable, Sendable, Hashable {
    /// Today's times away from the stand (stand presence, pending in the contract).
    public let absences: [PresenceAbsenceOut]?
    /// Their completed sales today (held Bit/PayBox left out).
    public let actualAgorot: Int?
    public let branchId: UUID?
    /// The stands the worker is assigned to ("החלף דוכן" changes them).
    public let branchIds: [UUID]?
    public let branchName: String?
    /// Their role: a bundle key (`stall_employee`, `shift_manager`, …) or `custom`; nil without
    /// a sign-in ("תפקיד" changes it).
    public let bundle: String?
    public let canManage: Bool
    /// The viewer may change the role (`staff:manage`).
    public let canSetRole: Bool?
    public let closed: Bool
    public let day: LocalDate
    /// Their stock today at list prices (allocated × price).
    public let expectedAgorot: Int?
    public let expectedLines: [ExpectedLineOut]?
    /// Their Gmail for "Continue with Google".
    public let googleEmail: String?
    public let discounts: [EmployeeDiscountOut]
    public let history: [StockHistoryRowOut]
    public let left: Int
    public let name: String
    public let number: Int?
    public let onShift: Bool
    public let openedAt: Date?
    /// Their phone, masked; set: choosing a role also gives them the SMS sign-in.
    public let phoneHint: String?
    public let photoUrl: String?
    public let presence: EmployeePresenceOut?
    public let products: [EmployeeProductOut]
    public let receivedConfirmedAt: Date?
    /// What is left now at list prices.
    public let remainingValueAgorot: Int?
    public let salesAgorot: Int
    public let salesCount: Int
    public let sold: Int
    public let stationId: UUID?
    public let status: StockStatus
    public let supplied: Int
    public let till: ControlTillOut
    public let transfers: [StandTransferOut]
    public let workerId: UUID

    enum CodingKeys: String, CodingKey, CaseIterable {
        case absences
        case actualAgorot = "actual_agorot"
        case branchId = "branch_id"
        case branchIds = "branch_ids"
        case branchName = "branch_name"
        case bundle
        case canManage = "can_manage"
        case canSetRole = "can_set_role"
        case closed, day, discounts
        case expectedAgorot = "expected_agorot"
        case expectedLines = "expected_lines"
        case googleEmail = "google_email"
        case history, left, name, number
        case onShift = "on_shift"
        case openedAt = "opened_at"
        case phoneHint = "phone_hint"
        case photoUrl = "photo_url"
        case presence, products
        case receivedConfirmedAt = "received_confirmed_at"
        case remainingValueAgorot = "remaining_value_agorot"
        case salesAgorot = "sales_agorot"
        case salesCount = "sales_count"
        case sold
        case stationId = "station_id"
        case status, supplied, till, transfers
        case workerId = "worker_id"
    }
}

/// spec: ProductCardOut
public struct ProductCardOut: Codable, Sendable, Hashable, Identifiable {
    public let category: String?
    public let kind: String?
    public let nameEn: String
    public let nameHe: String
    /// Units in one bucket/carton (`PackLogic`): "+ דלי (7)" adds them in one tap.
    public let packSize: Int?
    /// "bucket" | "carton".
    public let packUnit: String?
    public let photoUrl: String?
    public let priceAgorot: Int
    public let productId: UUID
    /// The product's own counting word ("קופסאות"); nil = the business's.
    public let unitEn: String?
    public let unitHe: String?

    public var id: UUID { productId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case category, kind
        case nameEn = "name_en"
        case nameHe = "name_he"
        case packSize = "pack_size"
        case packUnit = "pack_unit"
        case photoUrl = "photo_url"
        case priceAgorot = "price_agorot"
        case productId = "product_id"
        case unitEn = "unit_en"
        case unitHe = "unit_he"
    }

    /// The product's pack, nil when it comes as single units.
    public var pack: PackLogic.Pack? { PackLogic.pack(size: packSize, unit: packUnit) }

    public func name(locale: String) -> String {
        locale == "en" && !nameEn.isEmpty ? nameEn : nameHe
    }
}

// MARK: requests

/// spec: StandTransferIn
public struct StandTransferIn: Codable, Sendable, Hashable {
    public let clientUuid: String
    /// "בוצע – כבר הועבר": the stock already moved, so it is recorded as arrived at once (needs
    /// `supply:manage` over the receiving stand). False: the receiving stand confirms it. Always
    /// sent (the API's default is false).
    public let done: Bool?
    public let fromBranchId: UUID
    public let note: String?
    public let productId: UUID
    public let quantity: Int
    public let toBranchId: UUID

    public init(
        clientUuid: String, productId: UUID, fromBranchId: UUID, toBranchId: UUID, quantity: Int,
        note: String? = nil, done: Bool = false
    ) {
        self.clientUuid = clientUuid
        self.productId = productId
        self.fromBranchId = fromBranchId
        self.toBranchId = toBranchId
        self.quantity = quantity
        self.note = note
        self.done = done
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case clientUuid = "client_uuid"
        case done
        case fromBranchId = "from_branch_id"
        case note
        case productId = "product_id"
        case quantity
        case toBranchId = "to_branch_id"
    }
}

/// spec: StandTransferBatchLineIn
public struct StandTransferBatchLineIn: Codable, Sendable, Hashable {
    public let clientUuid: String
    public let productId: UUID
    public let quantity: Int

    public init(clientUuid: String, productId: UUID, quantity: Int) {
        self.clientUuid = clientUuid
        self.productId = productId
        self.quantity = quantity
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case clientUuid = "client_uuid"
        case productId = "product_id"
        case quantity
    }
}

/// "אשר העברה" on a bundled suggestion: one pending transfer per line (`POST
/// /v1/stall-ops/transfers/batch`), each idempotent by its client uuid.
/// spec: StandTransferBatchIn
public struct StandTransferBatchIn: Codable, Sendable, Hashable {
    /// "בוצע": every line is recorded as arrived at once (see `StandTransferIn.done`); always sent.
    public let done: Bool?
    public let fromBranchId: UUID
    public let lines: [StandTransferBatchLineIn]
    public let note: String?
    public let toBranchId: UUID

    public init(
        fromBranchId: UUID, toBranchId: UUID, lines: [StandTransferBatchLineIn], note: String? = nil,
        done: Bool = false
    ) {
        self.fromBranchId = fromBranchId
        self.toBranchId = toBranchId
        self.lines = lines
        self.note = note
        self.done = done
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case done
        case fromBranchId = "from_branch_id"
        case lines, note
        case toBranchId = "to_branch_id"
    }
}

/// spec: StandTransferIgnoreIn
public struct StandTransferIgnoreIn: Codable, Sendable, Hashable {
    public let minutes: Int?
    public let productId: UUID
    public let toBranchId: UUID

    public init(productId: UUID, toBranchId: UUID, minutes: Int? = nil) {
        self.productId = productId
        self.toBranchId = toBranchId
        self.minutes = minutes
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case minutes
        case productId = "product_id"
        case toBranchId = "to_branch_id"
    }
}

/// spec: WorkerPhotoIn
public struct WorkerPhotoIn: Codable, Sendable, Hashable {
    /// The uploaded file (purpose `worker_photo`), or nil to remove the photo (sent as null).
    public let fileId: UUID?

    public init(fileId: UUID?) { self.fileId = fileId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case fileId = "file_id"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        fileId = try c.decodeIfPresent(UUID.self, forKey: .fileId)
    }

    /// `file_id` is required (nullable) on the API, so nil goes out as an explicit null.
    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if let fileId {
            try c.encode(fileId, forKey: .fileId)
        } else {
            try c.encodeNil(forKey: .fileId)
        }
    }
}

/// spec: WorkerPhotoOut
public struct WorkerPhotoOut: Codable, Sendable, Hashable {
    public let photoUrl: String?
    public let workerId: UUID

    enum CodingKeys: String, CodingKey, CaseIterable {
        case photoUrl = "photo_url"
        case workerId = "worker_id"
    }
}

/// spec: WorkerStandIn
public struct WorkerStandIn: Codable, Sendable, Hashable {
    public let branchIds: [UUID]

    public init(branchIds: [UUID]) { self.branchIds = branchIds }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchIds = "branch_ids"
    }
}

/// spec: WorkerGoogleIn
public struct WorkerGoogleIn: Codable, Sendable, Hashable {
    /// The Gmail, or nil to remove it (sent as null).
    public let email: String?

    public init(email: String?) { self.email = email }

    enum CodingKeys: String, CodingKey, CaseIterable { case email }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if let email { try c.encode(email, forKey: .email) } else { try c.encodeNil(forKey: .email) }
    }
}

/// spec: WorkerGoogleOut
public struct WorkerGoogleOut: Codable, Sendable, Hashable {
    public let googleEmail: String?
    public let workerId: UUID

    enum CodingKeys: String, CodingKey, CaseIterable {
        case googleEmail = "google_email"
        case workerId = "worker_id"
    }
}

/// spec: WorkerStandOut
public struct WorkerStandOut: Codable, Sendable, Hashable {
    public let branchIds: [UUID]
    public let workerId: UUID

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchIds = "branch_ids"
        case workerId = "worker_id"
    }
}

/// "תפקיד": the role bundle to give a signed-in worker (`PUT /v1/stall-ops/workers/{id}/role`).
/// spec: WorkerRoleIn
public struct WorkerRoleIn: Codable, Sendable, Hashable {
    public let bundle: String

    public init(bundle: InviteBundle) { self.bundle = bundle.rawValue }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case bundle
    }
}

/// spec: WorkerRoleOut
public struct WorkerRoleOut: Codable, Sendable, Hashable {
    public let branchIds: [UUID]
    public let bundle: String
    /// The role before (`custom` for a custom role).
    public let previous: String?
    /// `own` (their station), `stands` (`branch_ids`) or `business` (every stand).
    public let scope: String
    public let userId: UUID
    public let workerId: UUID

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchIds = "branch_ids"
        case bundle, previous, scope
        case userId = "user_id"
        case workerId = "worker_id"
    }
}

/// "מחיקת עובד/ת" (`DELETE /v1/stall-ops/workers/{id}`): archived when they have history (sales,
/// shifts, stock), deleted outright when never used. Either way the sign-in and till PIN go.
/// spec: WorkerDeleteOut
public struct WorkerDeleteOut: Codable, Sendable, Hashable {
    /// True: kept under "עובדים שנמחקו" and restorable.
    public let archived: Bool
    public let workerId: UUID

    enum CodingKeys: String, CodingKey, CaseIterable {
        case archived
        case workerId = "worker_id"
    }
}

/// "שחזור" (`POST /v1/stall-ops/workers/{id}/restore`): back on the list without a till PIN.
/// spec: WorkerRestoreOut
public struct WorkerRestoreOut: Codable, Sendable, Hashable {
    public let active: Bool
    public let workerId: UUID

    enum CodingKeys: String, CodingKey, CaseIterable {
        case active
        case workerId = "worker_id"
    }
}

/// "הפיכה לבעלים" (`POST /v1/stall-ops/workers/{id}/owner`, owner only, fresh second factor):
/// the mobile the partner link is texted to when the worker signs in by SMS only (nil: the
/// number they sign in with, else the worker's phone).
/// spec: MakeOwnerIn
public struct MakeOwnerIn: Codable, Sendable, Hashable {
    public let phone: String?
    /// "he" (default) or "en": the text and the join page's language.
    public let locale: String?

    public init(phone: String?, locale: String? = "he") {
        self.phone = phone
        self.locale = locale
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case phone, locale }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if let phone { try c.encode(phone, forKey: .phone) } else { try c.encodeNil(forKey: .phone) }
        try c.encodeIfPresent(locale, forKey: .locale)
    }
}

/// How "הפיכה לבעלים" went: a full account is `promoted` at once; an SMS-only employee is
/// `invited` by SMS (a partner link: they confirm the phone and pick a password).
public enum MakeOwnerMode: String, OpenEnum, CaseIterable {
    case promoted, invited
    case unknown
    public static var unknownValue: MakeOwnerMode { .unknown }
}

/// spec: MakeOwnerOut
public struct MakeOwnerOut: Codable, Sendable, Hashable {
    /// `promoted`: the account's email (nil without one).
    public let email: String?
    /// The partner link, to copy or share too (`invited`).
    public let link: String?
    public let mode: MakeOwnerMode
    /// Last two digits of the number the link was texted to (`invited`).
    public let phoneHint: String?
    /// Whether the text went out (`invited`); otherwise the owner sends the link himself.
    public let smsSent: Bool?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case email, link, mode
        case phoneHint = "phone_hint"
        case smsSent = "sms_sent"
    }
}

/// The ledger kinds a manager can hand out (`IssueIn.kind`): `issued` opens the day,
/// `received` is "+ הוסף מלאי".
public enum IssueKind: String, Sendable, Hashable, Codable, CaseIterable {
    case issued, received
}

/// Stock leaving a station that a manager records (`IssueIn.kind`).
public enum StockAdjustKind: String, Sendable, Hashable, Codable, CaseIterable {
    case waste, returned

    /// The waste reasons the station offers (`stallOps.station.waste.*` on the web).
    public static let wasteReasons = ["wilted", "broken", "damaged", "stolen", "other"]
}

/// spec: IssueIn
public struct IssueIn: Codable, Sendable, Hashable {
    public let branchId: UUID?
    public let clientUuid: String
    public let kind: String?
    public let lines: [CloseCountIn]
    public let note: String?
    public let reason: String?
    public let workerId: UUID
    public let startNewDay: Bool?

    public init(clientUuid: String, workerId: UUID, branchId: UUID?, kind: IssueKind, lines: [CloseCountIn], note: String? = nil, startNewDay: Bool? = nil) {
        self.clientUuid = clientUuid
        self.workerId = workerId
        self.branchId = branchId
        self.kind = kind.rawValue
        self.lines = lines
        self.note = note
        self.reason = nil
        self.startNewDay = startNewDay
    }

    /// Waste or a return a manager records on a worker's station (the stand supply screen).
    public init(clientUuid: String, workerId: UUID, branchId: UUID?, adjust: StockAdjustKind, lines: [CloseCountIn],
                reason: String?) {
        self.clientUuid = clientUuid
        self.workerId = workerId
        self.branchId = branchId
        self.kind = adjust.rawValue
        self.lines = lines
        self.note = nil
        self.reason = adjust == .waste ? reason : nil
        self.startNewDay = nil
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case clientUuid = "client_uuid"
        case kind, lines, note, reason
        case workerId = "worker_id"
        case startNewDay = "start_new_day"
    }
}

// MARK: the employee's receipt

/// spec: StationReceiptLineOut
public struct StationReceiptLineOut: Codable, Sendable, Hashable, Identifiable {
    public let nameEn: String
    public let nameHe: String
    public let photoUrl: String?
    public let productId: UUID
    public let quantity: Int

    public var id: UUID { productId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case nameEn = "name_en"
        case nameHe = "name_he"
        case photoUrl = "photo_url"
        case productId = "product_id"
        case quantity
    }

    public func name(locale: String) -> String {
        locale == "en" && !nameEn.isEmpty ? nameEn : nameHe
    }
}

/// spec: StationReceiptOut
public struct StationReceiptOut: Codable, Sendable, Hashable {
    public let branchId: UUID
    public let branchName: String
    public let confirmedAt: Date?
    public let incoming: [StandTransferOut]
    public let lines: [StationReceiptLineOut]
    public let openedAt: Date?
    public let stationId: UUID?
    public let total: Int
    public let unconfirmed: [StationReceiptLineOut]
    public let unconfirmedTotal: Int
    public let unitEn: String?
    public let unitHe: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case branchName = "branch_name"
        case confirmedAt = "confirmed_at"
        case incoming, lines
        case openedAt = "opened_at"
        case stationId = "station_id"
        case total, unconfirmed
        case unconfirmedTotal = "unconfirmed_total"
        case unitEn = "unit_en"
        case unitHe = "unit_he"
    }

    public func unit(locale: String) -> String { StockUnit.word(he: unitHe, en: unitEn, locale: locale) }

    /// Stock a manager handed over that waits for the employee's "קיבלתי".
    public var awaitingConfirmation: Bool { unconfirmedTotal > 0 }
}

// MARK: automatic stand reset (`/v1/stall-ops/stand-reset`)

/// How often stand employees' stand assignments are cleared (`StandResetOut.mode`).
public enum StandResetMode: String, OpenEnum, CaseIterable {
    case off, daily, weekly
    case unknown
    public static var unknownValue: StandResetMode { .unknown }
}

/// spec: StandResetOut
public struct StandResetOut: Codable, Sendable, Hashable {
    /// Local hour (0–23); the server's default 5 when absent.
    public let hour: Int?
    public let lastAt: Date?
    public let mode: StandResetMode?
    /// 0 = Sunday … 6 = Saturday.
    public let weekday: Int?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case hour
        case lastAt = "last_at"
        case mode, weekday
    }

    /// The settings the screen edits, with the server's defaults filled in.
    public var settings: StandResetIO {
        StandResetIO(mode: mode == .unknown ? .off : (mode ?? .off), weekday: weekday ?? 0, hour: hour ?? 5)
    }
}

/// spec: StandResetIO
public struct StandResetIO: Codable, Sendable, Hashable {
    public var hour: Int?
    public var mode: StandResetMode?
    public var weekday: Int?

    public init(mode: StandResetMode, weekday: Int, hour: Int) {
        self.mode = mode
        self.weekday = min(max(weekday, 0), 6)
        self.hour = min(max(hour, 0), 23)
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case hour, mode, weekday
    }
}

/// spec: StandResetRunOut
public struct StandResetRunOut: Codable, Sendable, Hashable {
    public let reset: Int
    /// Workers on an open shift keep their stand.
    public let skippedOnShift: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case reset
        case skippedOnShift = "skipped_on_shift"
    }
}

import Foundation

// MARK: one stand's supply screen (`GET /v1/stall-ops/stands/{branch_id}/supply`)

/// spec: StandSupplyProductOut
public struct StandSupplyProductOut: Codable, Sendable, Hashable, Identifiable {
    /// Supplied today that can be sold (`logic.allocated_units` over the stand's stations).
    public let allocated: Int
    public let etaAt: Date?
    public let etaConfidence: EtaConfidence?
    /// Minutes until it runs out at the stand (nil: lasts to closing, or no pace yet).
    public let etaMin: Int?
    public let handoverGap: Int?
    public let issued: Int
    public let kind: String?
    public let left: Int
    public let nameEn: String
    public let nameHe: String
    public let pacePerHour: Double?
    /// Units in one bucket/carton (`PackLogic`): totals read as packs + units.
    public let packSize: Int?
    public let packUnit: String?
    public let photoUrl: String?
    public let priceAgorot: Int?
    public let productId: UUID
    public let received: Int
    public let returned: Int
    public let sold: Int
    public let status: StockStatus
    /// The stock status's base (what the stations holding stock now were given).
    public let supplied: Int
    public let transferIn: Int
    public let transferOut: Int
    /// The product's own counting word ("קופסאות"); nil = the business's.
    public let unitEn: String?
    public let unitHe: String?
    public let waste: Int

    public var id: UUID { productId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case allocated
        case etaAt = "eta_at"
        case etaConfidence = "eta_confidence"
        case etaMin = "eta_min"
        case handoverGap = "handover_gap"
        case issued, kind, left
        case nameEn = "name_en"
        case nameHe = "name_he"
        case pacePerHour = "pace_per_hour"
        case packSize = "pack_size"
        case packUnit = "pack_unit"
        case photoUrl = "photo_url"
        case priceAgorot = "price_agorot"
        case productId = "product_id"
        case received, returned, sold, status, supplied
        case transferIn = "transfer_in"
        case transferOut = "transfer_out"
        case unitEn = "unit_en"
        case unitHe = "unit_he"
        case waste
    }

    public func name(locale: String) -> String {
        locale == "en" && !nameEn.isEmpty ? nameEn : nameHe
    }

    /// The day's non-zero parts in a fixed order (mirrors `stand-supply-logic.ts::breakdown`).
    public var parts: [(kind: String, quantity: Int)] {
        StandSupplyLogic.breakdown([
            ("issued", issued), ("received", received), ("transfer_in", transferIn),
            ("transfer_out", transferOut), ("sold", sold), ("returned", returned), ("waste", waste),
        ])
    }
}

/// spec: StandSupplyHoldingOut
public struct StandSupplyHoldingOut: Codable, Sendable, Hashable, Identifiable {
    public let allocated: Int
    public let left: Int
    public let nameEn: String
    public let nameHe: String
    public let productId: UUID

    public var id: UUID { productId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case allocated, left
        case nameEn = "name_en"
        case nameHe = "name_he"
        case productId = "product_id"
    }

    public func name(locale: String) -> String {
        locale == "en" && !nameEn.isEmpty ? nameEn : nameHe
    }
}

/// spec: StandSupplyStationOut
public struct StandSupplyStationOut: Codable, Sendable, Hashable, Identifiable {
    public let allocated: Int
    public let closed: Bool
    /// Handed the stand to the next worker (their stock is counted there).
    public let handed: Bool
    public let holdings: [StandSupplyHoldingOut]
    public let left: Int
    public let onShift: Bool
    public let openedAt: Date?
    public let photoUrl: String?
    public let receivedConfirmedAt: Date?
    public let sold: Int
    public let stationId: UUID
    public let status: StockStatus
    public let workerId: UUID
    public let workerName: String
    public let workerNumber: Int?

    public var id: UUID { stationId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case allocated, closed, handed, holdings, left
        case onShift = "on_shift"
        case openedAt = "opened_at"
        case photoUrl = "photo_url"
        case receivedConfirmedAt = "received_confirmed_at"
        case sold
        case stationId = "station_id"
        case status
        case workerId = "worker_id"
        case workerName = "worker_name"
        case workerNumber = "worker_number"
    }
}

/// spec: StandSupplyWorkerOut
public struct StandSupplyWorkerOut: Codable, Sendable, Hashable, Identifiable {
    public let hasStation: Bool
    public let name: String
    public let number: Int?
    public let onShift: Bool
    public let photoUrl: String?
    public let workerId: UUID

    public var id: UUID { workerId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case hasStation = "has_station"
        case name, number
        case onShift = "on_shift"
        case photoUrl = "photo_url"
        case workerId = "worker_id"
    }
}

/// spec: StandMovementOut
public struct StandMovementOut: Codable, Sendable, Hashable, Identifiable {
    public let at: Date
    /// Who recorded it (the manager's name, or the worker's).
    public let by: String?
    public let id: UUID
    public let kind: String
    public let note: String?
    public let productEn: String
    public let productHe: String
    public let productId: UUID
    public let quantity: Int
    public let reason: String?
    public let workerId: UUID
    /// Whose station it is on.
    public let workerName: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case at, by, id, kind, note
        case productEn = "product_en"
        case productHe = "product_he"
        case productId = "product_id"
        case quantity, reason
        case workerId = "worker_id"
        case workerName = "worker_name"
    }

    public func product(locale: String) -> String {
        locale == "en" && !productEn.isEmpty ? productEn : productHe
    }

    /// The quantity with its direction (+ in, − out).
    public var signedQuantity: Int { StandSupplyLogic.signed(kind: kind, quantity: quantity) }
}

/// spec: StandSupplyOut
public struct StandSupplyOut: Codable, Sendable, Hashable {
    /// Completed sales at the stand that day (held Bit/PayBox and voids left out).
    public let actualAgorot: Int
    public let allocated: Int
    public let asOf: Date
    public let branchId: UUID
    /// `supply:manage`: add stock, waste / returns, transfers, supply requests.
    public let canManage: Bool
    /// The stand's day is closed: new stock lands on the next business day.
    public let closed: Bool
    public let day: LocalDate
    /// Who "+ הוסף מלאי" gives to by default (the station holding the stock now).
    public let defaultWorkerId: UUID?
    /// Allocated × list price, never mixed with `actualAgorot`.
    public let expectedAgorot: Int
    public let expectedLines: [ExpectedLineOut]?
    public let heldAgorot: Int
    public let isToday: Bool
    public let left: Int
    /// Newest first (at most 100), sales left out.
    public let movements: [StandMovementOut]
    public let name: String
    public let openNow: Bool
    public let products: [StandSupplyProductOut]
    public let received: Int
    public let remainingLines: [ExpectedLineOut]?
    public let remainingValueAgorot: Int
    public let requests: [SupplyRequestOut]
    public let returned: Int
    public let sold: Int
    public let stations: [StandSupplyStationOut]
    public let status: StockStatus
    public let suggestions: [StandTransferSuggestionOut]
    public let supplied: Int
    public let thresholds: StockThresholdsOut
    public let transferIn: Int
    public let transferOut: Int
    /// Today's transfers in and out (pending first).
    public let transfers: [StandTransferOut]
    public let waste: Int
    public let workers: [StandSupplyWorkerOut]

    enum CodingKeys: String, CodingKey, CaseIterable {
        case actualAgorot = "actual_agorot"
        case allocated
        case asOf = "as_of"
        case branchId = "branch_id"
        case canManage = "can_manage"
        case closed, day
        case defaultWorkerId = "default_worker_id"
        case expectedAgorot = "expected_agorot"
        case expectedLines = "expected_lines"
        case heldAgorot = "held_agorot"
        case isToday = "is_today"
        case left, movements, name
        case openNow = "open_now"
        case products, received
        case remainingLines = "remaining_lines"
        case remainingValueAgorot = "remaining_value_agorot"
        case requests, returned, sold, stations, status, suggestions, supplied, thresholds
        case transferIn = "transfer_in"
        case transferOut = "transfer_out"
        case transfers, waste, workers
    }

    public var incoming: [StandTransferOut] { transfers.filter { $0.toBranchId == branchId } }
    public var outgoing: [StandTransferOut] { transfers.filter { $0.fromBranchId == branchId } }
}

/// Pure helpers of the stand supply screen (mirrors the web's `stand-supply-logic.ts`).
public enum StandSupplyLogic {
    private static let into: Set<String> = ["issued", "received", "transfer_in", "handover_in"]
    private static let out: Set<String> = [
        "transfer_out", "returned", "waste", "sold", "handover_out", "handover_gap",
    ]

    /// +1 for stock that came in, −1 for stock that left, 0 for a count.
    public static func sign(_ kind: String) -> Int {
        if into.contains(kind) { return 1 }
        if out.contains(kind) { return -1 }
        return 0
    }

    public static func signed(kind: String, quantity: Int) -> Int {
        let s = sign(kind)
        return s == 0 ? quantity : s * quantity
    }

    public static func breakdown(_ parts: [(String, Int)]) -> [(kind: String, quantity: Int)] {
        parts.filter { $0.1 != 0 }.map { (kind: $0.0, quantity: $0.1) }
    }

    /// Whom "+ הוסף מלאי" gives to first: the server's holder, else the first on shift, else
    /// the first with a station, else the first.
    public static func pickWorker(_ workers: [StandSupplyWorkerOut], preferred: UUID?) -> StandSupplyWorkerOut? {
        workers.first { $0.workerId == preferred }
            ?? workers.first { $0.onShift }
            ?? workers.first { $0.hasStation }
            ?? workers.first
    }

    /// The most a manager can record as waste / returned or send away: what is left, at least 1.
    public static func maxOut(_ left: Int) -> Int { max(left, 1) }
}

// MARK: "תיקון כמות" (`POST /v1/stall-ops/stations/correct`, `supply:manage`)

/// spec: CorrectLineIn
public struct CorrectLineIn: Codable, Sendable, Hashable {
    /// How many the worker really holds now (0–100,000).
    public let left: Int
    public let productId: UUID

    public init(productId: UUID, left: Int) {
        self.productId = productId
        self.left = left
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case left
        case productId = "product_id"
    }
}

/// spec: StockCorrectIn
public struct StockCorrectIn: Codable, Sendable, Hashable {
    public let branchId: UUID?
    public let clientUuid: String
    /// Only the products whose count changed (1–100).
    public let lines: [CorrectLineIn]
    public let note: String?
    public let workerId: UUID

    public init(clientUuid: String, workerId: UUID, branchId: UUID?, lines: [CorrectLineIn], note: String?) {
        self.clientUuid = clientUuid
        self.workerId = workerId
        self.branchId = branchId
        self.lines = lines
        self.note = note
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case clientUuid = "client_uuid"
        case lines, note
        case workerId = "worker_id"
    }
}

// MARK: "להוריד מלאי" (`POST /v1/stall-ops/stations/take-back`, `supply:manage`)

/// spec: TakeBackLineIn
public struct TakeBackLineIn: Codable, Sendable, Hashable {
    public let productId: UUID
    /// How many to take off the employee (1–100,000; more than they hold takes what is there).
    public let remove: Int

    public init(productId: UUID, remove: Int) {
        self.productId = productId
        self.remove = remove
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case productId = "product_id"
        case remove
    }
}

/// spec: TakeBackIn
public struct TakeBackIn: Codable, Sendable, Hashable {
    /// Only that stand's station (nil: every station of theirs at the caller's stands).
    public let branchId: UUID?
    public let clientUuid: String
    /// 1–100 products.
    public let lines: [TakeBackLineIn]
    public let note: String?
    public let workerId: UUID

    public init(clientUuid: String, workerId: UUID, branchId: UUID? = nil, lines: [TakeBackLineIn], note: String?) {
        self.clientUuid = clientUuid
        self.workerId = workerId
        self.branchId = branchId
        self.lines = lines
        self.note = note
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case clientUuid = "client_uuid"
        case lines, note
        case workerId = "worker_id"
    }
}

/// spec: TakeBackLineOut
public struct TakeBackLineOut: Codable, Sendable, Hashable {
    /// What they still hold of it at the caller's stands.
    public let left: Int
    public let productId: UUID
    /// What was really taken (capped at what they held).
    public let removed: Int
    public let requested: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case left
        case productId = "product_id"
        case removed, requested
    }
}

/// spec: TakeBackOut
public struct TakeBackOut: Codable, Sendable, Hashable {
    public let lines: [TakeBackLineOut]
    public let removedTotal: Int
    public let workerId: UUID

    enum CodingKeys: String, CodingKey, CaseIterable {
        case lines
        case removedTotal = "removed_total"
        case workerId = "worker_id"
    }
}

extension StandSupplyLogic {
    /// The lines a correction sends: only the products whose count changed (mirrors
    /// `StockCorrect.tsx::correctionLines`).
    public static func correctionLines(_ holdings: [StandSupplyHoldingOut], counts: [UUID: Int]) -> [CorrectLineIn] {
        holdings.compactMap { h in
            guard let n = counts[h.productId], n != h.left else { return nil }
            return CorrectLineIn(productId: h.productId, left: max(0, n))
        }
    }
}

/// "עובדים בדוכן" on a stand's supply screen (`ops:manage`, mirrors the web's
/// `StandWorkers.tsx`): who is assigned here (`branch_ids` of `GET /v1/shop/workers`), whom
/// "שיוך עובד" can add, and the stand list `PUT /v1/stall-ops/workers/{id}/stand` takes.
public enum StandWorkers {
    /// A worker's stands with this one added or removed (their other stands stay).
    public static func standsWith(_ current: [UUID], branch: UUID, on: Bool) -> [UUID] {
        let rest = current.filter { $0 != branch }
        return on ? rest + [branch] : rest
    }

    /// Assigned to this stand (an inactive one too, so they can be taken off).
    public static func assigned(_ workers: [ShopWorkerOut], branch: UUID) -> [ShopWorkerOut] {
        workers.filter { $0.branchIds.contains(branch) && $0.archived != true }
    }

    /// Active workers not assigned here yet ("משובץ/ת גם בדוכן אחר" / "בלי דוכן").
    public static func assignable(_ workers: [ShopWorkerOut], branch: UUID) -> [ShopWorkerOut] {
        workers.filter { $0.active && $0.archived != true && !$0.branchIds.contains(branch) }
    }
}

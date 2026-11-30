import Foundation

// MARK: "החלף עובד" (`POST /v1/stall-ops/stands/{branch_id}/replace-worker`)

/// spec: ReplaceWorkerIn
public struct ReplaceWorkerIn: Codable, Sendable, Hashable {
    /// One per sheet, so a retry after a dropped connection returns the same replacement.
    public let clientUuid: String
    /// The leaving worker is still on shift there: close it as part of the replacement.
    public let closeShift: Bool?
    public let fromWorkerId: UUID
    public let toWorkerId: UUID

    public init(fromWorkerId: UUID, toWorkerId: UUID, clientUuid: String, closeShift: Bool) {
        self.fromWorkerId = fromWorkerId
        self.toWorkerId = toWorkerId
        self.clientUuid = clientUuid
        self.closeShift = closeShift
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case clientUuid = "client_uuid"
        case closeShift = "close_shift"
        case fromWorkerId = "from_worker_id"
        case toWorkerId = "to_worker_id"
    }
}

/// spec: ReplacedLineOut
public struct ReplacedLineOut: Codable, Sendable, Hashable {
    public let productId: UUID
    public let quantity: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case productId = "product_id"
        case quantity
    }
}

/// The stand's stock stays exactly as it was (`stand_left_before == stand_left_after`); what
/// the leaving worker held moved to the new one.
/// spec: ReplaceWorkerOut
public struct ReplaceWorkerOut: Codable, Sendable, Hashable {
    public let branchId: UUID
    public let fromWorkerId: UUID
    public let moved: [ReplacedLineOut]
    /// The stand's units left by product id.
    public let standByProduct: [String: Int]
    public let standLeftAfter: Int
    public let standLeftBefore: Int
    public let toWorkerId: UUID

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case fromWorkerId = "from_worker_id"
        case moved
        case standByProduct = "stand_by_product"
        case standLeftAfter = "stand_left_after"
        case standLeftBefore = "stand_left_before"
        case toWorkerId = "to_worker_id"
    }
}

// MARK: the till PIN (`PUT /v1/shop/workers/{id}/pin`) and the worker's own sign-in
// (`POST|DELETE /v1/stall-ops/workers/{id}/login`)

/// spec: WorkerPinIn
public struct WorkerPinIn: Codable, Sendable, Hashable {
    /// 4–6 digits, not all the same (422 `pin-weak`).
    public let pin: String

    public init(pin: String) { self.pin = pin }

    enum CodingKeys: String, CodingKey, CaseIterable { case pin }
}

/// spec: EmployeeLoginIn
public struct EmployeeLoginIn: Codable, Sendable, Hashable {
    /// A role bundle (`stall_employee` by default).
    public let bundle: String?
    /// nil: the worker's own number.
    public let phone: String?

    public init(bundle: String, phone: String? = nil) {
        self.bundle = bundle
        self.phone = phone
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case bundle, phone }
}

/// spec: EmployeeLoginOut
public struct EmployeeLoginOut: Codable, Sendable, Hashable {
    public let bundle: String
    /// The last digits of the phone the sign-in is on.
    public let phoneHint: String
    public let userId: UUID
    public let workerId: UUID

    enum CodingKeys: String, CodingKey, CaseIterable {
        case bundle
        case phoneHint = "phone_hint"
        case userId = "user_id"
        case workerId = "worker_id"
    }
}

/// The role bundles a worker's own sign-in can carry (the web's `EmployeeLogin.tsx`).
public enum EmployeeLoginBundles {
    public static let all = ["stall_employee", "shift_manager", "branch_manager", "finance", "supply", "manager"]
}

// MARK: best sellers (`GET /v1/stall-ops/best-sellers`, `GET /v1/station/best-sellers`)

public enum BestSellersGroup: String, OpenEnum, CaseIterable {
    case product, kind, category
    case unknown
    public static var unknownValue: BestSellersGroup { .unknown }

    /// What the rankings screen offers.
    public static let choices: [BestSellersGroup] = [.product, .kind, .category]
}

/// spec: BestSellerRow
public struct BestSellerRow: Codable, Sendable, Hashable, Identifiable {
    public let key: String
    public let name: String
    public let quantity: Int
    public let revenueAgorot: Int

    public var id: String { key }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case key, name, quantity
        case revenueAgorot = "revenue_agorot"
    }
}

/// spec: BestSellersOut
public struct BestSellersOut: Codable, Sendable, Hashable {
    public let end: LocalDate
    public let groupBy: BestSellersGroup
    public let period: StallPeriod
    /// Most sold first.
    public let rows: [BestSellerRow]
    public let start: LocalDate

    enum CodingKeys: String, CodingKey, CaseIterable {
        case end
        case groupBy = "group_by"
        case period, rows, start
    }
}

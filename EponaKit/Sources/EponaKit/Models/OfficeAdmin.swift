import Foundation

// Three office screens the web has had: the payments ledger (`/payments`, `payments/router.py`),
// the stands comparison (`/chain/compare`, `chain/router.py::get_chain_comparison`) and the
// office team (`/settings/staff`, `auth/router.py` staff routes + `auth/login_codes.py`).
// The ledger is the business's record of money it received; nothing here sells anything.

/// spec: PaymentOut
public struct PaymentOut: Codable, Sendable, Hashable, Identifiable {
    public let amountAgorot: Int
    public let clientId: UUID?
    public let description: String
    public let discountAgorot: Int?
    public let id: UUID
    /// `online` (a gateway), or how the business recorded it: `cash`, `transfer`, `bit`,
    /// `card_terminal`, `other`.
    public let method: String
    public let paidAt: Date?
    public let platformFeeAgorot: Int
    public let productId: UUID?
    public let status: String

    public init(id: UUID, clientId: UUID? = nil, productId: UUID? = nil, description: String, amountAgorot: Int,
                platformFeeAgorot: Int = 0, status: String, method: String, paidAt: Date? = nil,
                discountAgorot: Int? = 0) {
        self.id = id
        self.clientId = clientId
        self.productId = productId
        self.description = description
        self.amountAgorot = amountAgorot
        self.platformFeeAgorot = platformFeeAgorot
        self.status = status
        self.method = method
        self.paidAt = paidAt
        self.discountAgorot = discountAgorot
    }

    public var state: PaymentStatus { PaymentStatus(rawValue: status) ?? .unknown }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case amountAgorot = "amount_agorot"
        case clientId = "client_id"
        case description
        case discountAgorot = "discount_agorot"
        case id, method
        case paidAt = "paid_at"
        case platformFeeAgorot = "platform_fee_agorot"
        case productId = "product_id"
        case status
    }
}

/// `payments/states.py::PAYMENT`.
public enum PaymentStatus: String, OpenEnum, CaseIterable {
    case pending, succeeded, failed, refunded
    case unknown
    public static var unknownValue: PaymentStatus { .unknown }
}

/// `GET /v1/payments/summary`: a flat map of totals in agorot (and the count).
public struct RevenueSummary: Codable, Sendable, Hashable {
    public let values: [String: Int]

    public init(_ values: [String: Int]) { self.values = values }

    public init(from decoder: any Decoder) throws {
        values = try decoder.singleValueContainer().decode([String: Int].self)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(values)
    }

    public var grossAgorot: Int { values["gross_agorot"] ?? 0 }
    public var feesAgorot: Int { values["platform_fees_agorot"] ?? 0 }
    public var netAgorot: Int { values["net_agorot"] ?? 0 }
    public var payments: Int { values["payments"] ?? 0 }
}

/// spec: ComparisonOut
public struct ComparisonOut: Codable, Sendable, Hashable {
    public let channels: ChannelsOut?
    public let daily: [DayPointOut]
    public let end: LocalDate
    public let hourly: [HourAvgOut]
    public let onlineAgorot: Int
    public let previousAgorot: Int
    public let previousEnd: LocalDate
    public let previousStart: LocalDate
    public let rows: [BranchStatsOut]
    public let salesAgorot: Int
    public let start: LocalDate
    public let transactions: Int

    /// Online figures only when the business sells online (absent: on, the API's default).
    public var showsOnline: Bool { channels?.online ?? true }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case channels, daily, end, hourly
        case onlineAgorot = "online_agorot"
        case previousAgorot = "previous_agorot"
        case previousEnd = "previous_end"
        case previousStart = "previous_start"
        case rows
        case salesAgorot = "sales_agorot"
        case start, transactions
    }
}

/// spec: StaffOut
public struct StaffOut: Codable, Sendable, Hashable, Identifiable {
    public let branchIds: [UUID]?
    /// A stand role bundle (`stall_employee`, `manager`, …) when the role is one.
    public let bundle: String?
    public let email: String
    public let membershipId: UUID
    public let name: String
    /// `owner` or `staff`.
    public let role: String
    public let roleId: UUID?
    /// The last digits of the member's verified sign-in number ("שליחת קוד כניסה" shows only with it).
    public let signinPhoneHint: String?
    /// `active` or `disabled`.
    public let status: String
    public let userId: UUID
    public let workerId: UUID?

    public var id: UUID { membershipId }
    public var isOwner: Bool { role == "owner" }
    public var isActive: Bool { status == "active" }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchIds = "branch_ids"
        case bundle, email
        case membershipId = "membership_id"
        case name, role
        case roleId = "role_id"
        case signinPhoneHint = "signin_phone_hint"
        case status
        case userId = "user_id"
        case workerId = "worker_id"
    }
}

/// spec: InviteOut
public struct StaffInviteOut: Codable, Sendable, Hashable, Identifiable {
    public let accepted: Bool
    public let email: String
    public let expiresAt: String
    public let id: UUID
    /// The join link, only when email isn't set up (dev/demo) so it can be shared by hand.
    public let link: String?
    public let role: String
    public let roleId: UUID?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case accepted, email
        case expiresAt = "expires_at"
        case id, link, role
        case roleId = "role_id"
    }
}

/// spec: app__modules__auth__schemas__InviteIn
public struct StaffInviteIn: Codable, Sendable, Hashable {
    public let email: String
    public let role: String?
    public let roleId: UUID?

    public init(email: String, role: String = "staff", roleId: UUID? = nil) {
        self.email = email
        self.role = role
        self.roleId = roleId
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case email, role
        case roleId = "role_id"
    }
}

/// spec: StaffUpdateIn
public struct StaffUpdateIn: Codable, Sendable, Hashable {
    public let role: String?
    public let roleId: UUID?
    public let status: String?

    public init(role: String? = nil, roleId: UUID? = nil, status: String? = nil) {
        self.role = role
        self.roleId = roleId
        self.status = status
    }

    /// Sends only what is set, plus `role_id: null` when going back to the default permissions
    /// (the web's role picker sends `role` and `role_id` together).
    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(status, forKey: .status)
        if let role {
            try c.encode(role, forKey: .role)
            try c.encode(roleId, forKey: .roleId)
        }
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case role
        case roleId = "role_id"
        case status
    }
}

/// spec: RoleOut
public struct StaffRoleOut: Codable, Sendable, Hashable, Identifiable {
    public let bundle: String?
    public let id: UUID
    public let name: String
    public let permissions: [String]

    enum CodingKeys: String, CodingKey, CaseIterable { case bundle, id, name, permissions }
}

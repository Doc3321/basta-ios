import Foundation

// The team invite link (`/v1/stall-ops/invites/batch`, `staff:manage`): the owner lists up to 50
// people (name, phone, stands, role), the server checks the list, and one link goes to a
// WhatsApp group. Each person on the list joins on the web join page with their own phone and an
// SMS code; the app never joins anyone. An open link has no list: people sign up themselves on
// the web join page and wait for approval, which the app gives or refuses
// (`/v1/stall-ops/invites/batch/requests`).

/// The role bundles a team invite may give (`permissions.ROLE_BUNDLES` without `manager`).
public enum TeamInviteBundle: String, CaseIterable, Codable, Sendable, Hashable {
    case stallEmployee = "stall_employee"
    case shiftManager = "shift_manager"
    case branchManager = "branch_manager"
    case finance, supply
}

/// One person on the list.
/// spec: BatchPersonIn
public struct BatchInvitePersonIn: Codable, Sendable, Hashable {
    public let branchIds: [UUID]?
    public let bundle: TeamInviteBundle?
    public let name: String
    public let phone: String

    public init(name: String, phone: String, branchIds: [UUID], bundle: TeamInviteBundle) {
        self.name = name
        self.phone = phone
        self.branchIds = branchIds
        self.bundle = bundle
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchIds = "branch_ids"
        case bundle, name, phone
    }
}

/// How people join through a team link: `list` (only the people listed) or `open` (anyone
/// with the link asks to join, and a manager approves each request).
public enum TeamInviteMode: String, Codable, Sendable, Hashable, CaseIterable {
    case list, open
}

/// The list, how many may join through the link (null: the list's size) and for how long; the
/// locale writes the share text. An open link (`mode: open`) sends no people: how many may ask
/// (`maxUses`, required), the stands they may pick (`branchIds`, empty = every stand) and the
/// role approved people get (`bundle`: stand employee or stand manager only).
/// spec: BatchInviteIn
public struct BatchInviteIn: Codable, Sendable, Hashable {
    public let branchIds: [UUID]?
    public let bundle: TeamInviteBundle?
    public let expiresInDays: Int?
    public let locale: String?
    public let maxUses: Int?
    public let mode: TeamInviteMode?
    public let people: [BatchInvitePersonIn]?

    public init(people: [BatchInvitePersonIn], maxUses: Int?, expiresInDays: Int, locale: String) {
        self.mode = .list
        self.people = people
        self.maxUses = maxUses
        self.expiresInDays = expiresInDays
        self.locale = locale
        self.branchIds = nil
        self.bundle = nil
    }

    /// An open link: people sign up themselves and wait for approval.
    public init(openFor maxUses: Int, branchIds: [UUID], bundle: TeamInviteBundle, expiresInDays: Int, locale: String) {
        self.mode = .open
        self.people = []
        self.maxUses = maxUses
        self.branchIds = branchIds
        self.bundle = bundle
        self.expiresInDays = expiresInDays
        self.locale = locale
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchIds = "branch_ids"
        case bundle
        case expiresInDays = "expires_in_days"
        case locale
        case maxUses = "max_uses"
        case mode, people
    }
}

public enum BatchCheckRowStatus: String, OpenEnum {
    /// A new worker will be created when they join.
    case new
    /// Already a worker of the business: the link signs them in to the same worker.
    case existing
    case error
    case unknown
    public static var unknownValue: BatchCheckRowStatus { .unknown }
}

/// The server's verdict on one row (`index` into the list sent).
/// spec: BatchCheckRow
public struct BatchCheckRowOut: Codable, Sendable, Hashable {
    public let index: Int
    public let name: String
    public let phoneHint: String?
    /// A slug: `phone-invalid`, `phone-duplicate`, `phone-owner`, `login-linked`,
    /// `name-required`, `branch-not-allowed`, `plan-limit`.
    public let problem: String?
    public let status: BatchCheckRowStatus

    public init(index: Int, name: String, phoneHint: String?, status: BatchCheckRowStatus, problem: String?) {
        self.index = index
        self.name = name
        self.phoneHint = phoneHint
        self.status = status
        self.problem = problem
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case index, name
        case phoneHint = "phone_hint"
        case problem, status
    }
}

/// spec: BatchCheckOut
public struct BatchCheckOut: Codable, Sendable, Hashable {
    public let ok: Bool
    public let rows: [BatchCheckRowOut]

    public init(ok: Bool, rows: [BatchCheckRowOut]) {
        self.ok = ok
        self.rows = rows
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case ok, rows
    }
}

public enum BatchInviteStatus: String, OpenEnum {
    case active, expired, revoked, full
    case unknown
    public static var unknownValue: BatchInviteStatus { .unknown }
}

public enum BatchPersonStatus: String, OpenEnum {
    case pending, joined
    case unknown
    public static var unknownValue: BatchPersonStatus { .unknown }
}

/// One person of a team invite: their worker (created up front), number, whether they joined.
/// spec: BatchPersonOut
public struct BatchInvitePersonOut: Codable, Sendable, Hashable, Identifiable {
    public let name: String
    public let number: Int?
    public let phoneHint: String?
    public let status: BatchPersonStatus
    public let workerId: UUID

    public var id: UUID { workerId }

    public init(workerId: UUID, name: String, number: Int?, phoneHint: String?, status: BatchPersonStatus) {
        self.workerId = workerId
        self.name = name
        self.number = number
        self.phoneHint = phoneHint
        self.status = status
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case name, number
        case phoneHint = "phone_hint"
        case status
        case workerId = "worker_id"
    }
}

/// A team invite. `url` and `share_text` come only when the link is made (create, "קישור חדש");
/// the list answers them as null (only the token's hash is stored). An open link lists the
/// approved people and counts the requests waiting (`awaiting`).
/// spec: BatchInviteOut
public struct BatchInviteOut: Codable, Sendable, Hashable, Identifiable {
    public let awaiting: Int?
    public let branchIds: [UUID]?
    public let bundle: String?
    public let expiresAt: Date
    public let id: UUID
    public let maxUses: Int
    public let mode: String?
    public let people: [BatchInvitePersonOut]
    public let shareText: String?
    public let status: BatchInviteStatus
    public let url: String?
    public let used: Int

    public init(
        id: UUID, url: String?, shareText: String?, expiresAt: Date, maxUses: Int, used: Int,
        status: BatchInviteStatus, people: [BatchInvitePersonOut], mode: String? = nil,
        branchIds: [UUID]? = nil, bundle: String? = nil, awaiting: Int? = nil
    ) {
        self.id = id
        self.url = url
        self.shareText = shareText
        self.expiresAt = expiresAt
        self.maxUses = maxUses
        self.used = used
        self.status = status
        self.people = people
        self.mode = mode
        self.branchIds = branchIds
        self.bundle = bundle
        self.awaiting = awaiting
    }

    /// People sign up themselves through it (and wait for approval).
    public var isOpen: Bool { mode == TeamInviteMode.open.rawValue }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case awaiting
        case branchIds = "branch_ids"
        case bundle
        case expiresAt = "expires_at"
        case id
        case maxUses = "max_uses"
        case mode, people
        case shareText = "share_text"
        case status, url, used
    }
}

// MARK: join requests (open links)

public enum JoinRequestStatus: String, OpenEnum {
    /// Waiting for a manager's approval (nothing is granted yet).
    case awaiting
    case approved, rejected
    case unknown
    public static var unknownValue: JoinRequestStatus { .unknown }
}

/// Someone who asked to join through an open team link: their name, phone (E.164), the stands
/// they chose, a signed photo once it passed the scan, the Google address they verified.
/// spec: JoinRequestOut
public struct JoinRequestOut: Codable, Sendable, Hashable, Identifiable {
    public let batchId: UUID
    public let branchIds: [UUID]
    public let branchNames: [String]
    public let bundle: String
    public let createdAt: Date
    public let decidedAt: Date?
    public let googleEmail: String?
    public let id: UUID
    public let name: String
    public let phone: String
    public let photoUrl: String?
    public let status: JoinRequestStatus
    public let workerId: UUID?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case batchId = "batch_id"
        case branchIds = "branch_ids"
        case branchNames = "branch_names"
        case bundle
        case createdAt = "created_at"
        case decidedAt = "decided_at"
        case googleEmail = "google_email"
        case id, name, phone
        case photoUrl = "photo_url"
        case status
        case workerId = "worker_id"
    }
}

/// Approving a request: other stands than the person chose, or another role (stand employee
/// or stand manager); nil keeps theirs / the link's.
/// spec: JoinApproveIn
public struct JoinApproveIn: Codable, Sendable, Hashable {
    public let branchIds: [UUID]?
    public let bundle: TeamInviteBundle?

    public init(branchIds: [UUID]? = nil, bundle: TeamInviteBundle? = nil) {
        self.branchIds = branchIds
        self.bundle = bundle
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchIds = "branch_ids"
        case bundle
    }
}

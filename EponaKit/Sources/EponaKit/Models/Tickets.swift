import Foundation

// Requests ("בקשות", `app/modules/tickets`, the web's `components/tickets`): a stand employee
// opens a request to their managers (a sale or stock to correct, more stock, a shift, anything
// else) and talks it through; managers (`ops:manage` / `staff:manage`, their stands) answer,
// approve or reject (linked kinds through the existing decision), set בטיפול / סגור, the
// priority and who handles it. Bodies are plain text, shown as text.

public enum TicketKind: String, Codable, Sendable, CaseIterable, Hashable {
    case saleEdit = "sale_edit"
    case stockEdit = "stock_edit"
    case restock
    case shift
    case other
}

public enum TicketStatus: String, Codable, Sendable, CaseIterable, Hashable {
    case open
    case inProgress = "in_progress"
    case approved
    case rejected
    case closed
}

public enum TicketPriority: String, Codable, Sendable, CaseIterable, Hashable {
    case low, normal, high, urgent
}

/// One request.
/// spec: TicketOut
public struct TicketOut: Codable, Sendable, Hashable, Identifiable {
    public let assigneeName: String?
    public let assigneeUserId: UUID?
    public let body: String
    public let branchId: UUID?
    public let branchName: String
    public let canClose: Bool
    /// The viewer may approve / reject it here.
    public let canDecide: Bool
    /// A stock count: what the employee says they hold…
    public let counted: Int?
    public let createdAt: Date
    public let decidedAt: Date?
    public let decidedByName: String?
    public let decisionNote: String?
    /// …and what the system expected when they asked.
    public let expected: Int?
    public let id: UUID
    public let kind: TicketKind
    public let lastActivityAt: Date
    /// The linked row's own status (`pending` until a manager decides it).
    public let linkStatus: String?
    /// `sale_request` | `stock_report` | `supply_request` (nil: decided on the request itself).
    public let linkType: String?
    public let messageCount: Int
    public let openerName: String
    public let openerWorkerId: UUID?
    public let photoUrl: String?
    public let priority: TicketPriority
    public let productEn: String?
    public let productHe: String?
    public let productId: UUID?
    /// Waste / return / restock: how many.
    public let quantity: Int?
    public let saleId: UUID?
    public let status: TicketStatus
    /// `count` | `waste` | `returned` on a stock request.
    public let stockMode: String?
    public let title: String
    public let unread: Bool

    enum CodingKeys: String, CodingKey, CaseIterable {
        case body, counted, expected, id, kind, priority, quantity, status, title, unread
        case assigneeName = "assignee_name"
        case assigneeUserId = "assignee_user_id"
        case branchId = "branch_id"
        case branchName = "branch_name"
        case canClose = "can_close"
        case canDecide = "can_decide"
        case createdAt = "created_at"
        case decidedAt = "decided_at"
        case decidedByName = "decided_by_name"
        case decisionNote = "decision_note"
        case lastActivityAt = "last_activity_at"
        case linkStatus = "link_status"
        case linkType = "link_type"
        case messageCount = "message_count"
        case openerName = "opener_name"
        case openerWorkerId = "opener_worker_id"
        case photoUrl = "photo_url"
        case productEn = "product_en"
        case productHe = "product_he"
        case productId = "product_id"
        case saleId = "sale_id"
        case stockMode = "stock_mode"
    }
}

/// One message in a request's thread.
/// spec: TicketMessageOut
public struct TicketMessageOut: Codable, Sendable, Hashable, Identifiable {
    /// `employee` | `manager` | `system`.
    public let authorKind: String
    public let authorName: String
    public let body: String
    public let createdAt: Date
    public let id: UUID
    public let mine: Bool
    public let photoUrl: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case body, id, mine
        case authorKind = "author_kind"
        case authorName = "author_name"
        case createdAt = "created_at"
        case photoUrl = "photo_url"
    }
}

/// A request in full (the linked supply request when there is one).
/// spec: TicketDetailOut
public struct TicketDetailOut: Codable, Sendable, Hashable {
    public let messages: [TicketMessageOut]
    public let supplyRequest: SupplyRequestOut?
    public let ticket: TicketOut

    enum CodingKeys: String, CodingKey, CaseIterable {
        case messages, ticket
        case supplyRequest = "supply_request"
    }
}

/// spec: TicketPersonOut
public struct TicketPersonOut: Codable, Sendable, Hashable, Identifiable {
    public let name: String
    public let userId: UUID

    public var id: UUID { userId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case name
        case userId = "user_id"
    }
}

/// spec: TicketBranchOut
public struct TicketBranchOut: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public let name: String

    enum CodingKeys: String, CodingKey, CaseIterable { case id, name }
}

/// spec: TicketCountsOut
public struct TicketCountsOut: Codable, Sendable, Hashable {
    public let active: Int
    /// Active and assigned to me (managers) / mine (employees).
    public let mine: Int
    public let unread: Int

    enum CodingKeys: String, CodingKey, CaseIterable { case active, mine, unread }
}

/// `GET /v1/tickets` (managers) or `GET /v1/station/tickets` (the employee's own).
/// spec: TicketsOut
public struct TicketsOut: Codable, Sendable, Hashable {
    public let assignees: [TicketPersonOut]
    public let branches: [TicketBranchOut]
    public let counts: TicketCountsOut
    public let tickets: [TicketOut]

    enum CodingKeys: String, CodingKey, CaseIterable { case assignees, branches, counts, tickets }
}

/// The badge: requests with news the person hasn't opened.
/// spec: TicketUnreadOut
public struct TicketUnreadOut: Codable, Sendable, Hashable {
    public let active: Int
    public let unread: Int

    enum CodingKeys: String, CodingKey, CaseIterable { case active, unread }
}

/// spec: TicketStockIn
public struct TicketStockIn: Codable, Sendable, Hashable {
    /// `count` | `waste` | `returned`.
    public let mode: String
    public let productId: UUID
    public let quantity: Int
    /// Waste: `wilted` | `broken` | `damaged` | `stolen` | `other`.
    public let reason: String?

    public init(productId: UUID, mode: String, quantity: Int, reason: String?) {
        self.productId = productId
        self.mode = mode
        self.quantity = quantity
        self.reason = reason
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case mode, quantity, reason
        case productId = "product_id"
    }
}

/// spec: TicketRestockIn
public struct TicketRestockIn: Codable, Sendable, Hashable {
    public let productId: UUID
    public let quantity: Int

    public init(productId: UUID, quantity: Int) {
        self.productId = productId
        self.quantity = quantity
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case quantity
        case productId = "product_id"
    }
}

/// "פתח בקשה" (a sale correction is opened from the employee's sales on the web; the app opens
/// stock, restock, shift and other requests).
/// spec: TicketIn
public struct TicketIn: Codable, Sendable, Hashable {
    public let body: String?
    public let clientUuid: String
    public let kind: TicketKind
    public let photoId: UUID?
    public let priority: TicketPriority?
    public let restock: TicketRestockIn?
    /// A sale to correct (kind `sale_edit`: "דווח על טעות" from the employee's sales).
    public let sale: TicketSaleIn?
    public let stock: TicketStockIn?
    public let title: String?

    public init(clientUuid: String, kind: TicketKind, title: String?, body: String?, priority: TicketPriority?,
                photoId: UUID? = nil, stock: TicketStockIn? = nil, restock: TicketRestockIn? = nil,
                sale: TicketSaleIn? = nil) {
        self.clientUuid = clientUuid
        self.kind = kind
        self.title = title
        self.body = body
        self.priority = priority
        self.photoId = photoId
        self.stock = stock
        self.restock = restock
        self.sale = sale
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case body, kind, priority, restock, sale, stock, title
        case clientUuid = "client_uuid"
        case photoId = "photo_id"
    }
}

/// spec: TicketMessageIn
public struct TicketMessageIn: Codable, Sendable, Hashable {
    public let body: String
    public let clientUuid: String
    public let photoId: UUID?

    public init(clientUuid: String, body: String, photoId: UUID? = nil) {
        self.clientUuid = clientUuid
        self.body = body
        self.photoId = photoId
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case body
        case clientUuid = "client_uuid"
        case photoId = "photo_id"
    }
}

/// spec: TicketDecisionIn
public struct TicketDecisionIn: Codable, Sendable, Hashable {
    public let approve: Bool
    public let note: String?

    public init(approve: Bool, note: String?) {
        self.approve = approve
        self.note = note
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case approve, note }
}

/// בטיפול / סגור / פתיחה מחדש, the priority and who handles it.
/// spec: TicketUpdateIn
public struct TicketUpdateIn: Codable, Sendable, Hashable {
    public let assigneeUserId: UUID?
    public let priority: TicketPriority?
    /// `open` | `in_progress` | `closed`.
    public let status: String?
    public let unassign: Bool?

    public init(status: String? = nil, priority: TicketPriority? = nil, assigneeUserId: UUID? = nil,
                unassign: Bool? = nil) {
        self.status = status
        self.priority = priority
        self.assigneeUserId = assigneeUserId
        self.unassign = unassign
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case priority, status, unassign
        case assigneeUserId = "assignee_user_id"
    }
}

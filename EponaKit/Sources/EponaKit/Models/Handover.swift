import Foundation

// Shift handover (`app/modules/stall_ops/handover_router.py`, `handover.py`,
// `docs/runbooks/stall-ops.md`): the outgoing worker counts what's left and the cash, the
// incoming worker accepts (or records their own count: a dispute), managers see who held each
// stand when and settle disputes. Each side is the session's own worker, or on a shared till the
// worker named with their PIN.

public enum HandoverStatus: String, OpenEnum, CaseIterable {
    case pending, accepted, disputed, resolved, cancelled
    case unknown
    public static var unknownValue: HandoverStatus { .unknown }
}

public enum HandoverSegmentEnd: String, OpenEnum, CaseIterable {
    case handover, close
    case clockOut = "clock_out"
    case open
    case unknown
    public static var unknownValue: HandoverSegmentEnd { .unknown }
}

public enum HandoverAttribution: String, Codable, Sendable, CaseIterable, Hashable {
    case outgoing, incoming, none
}

/// spec: HandoverCountIn
public struct HandoverCountIn: Codable, Sendable, Hashable {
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

/// spec: HandoverStartIn
public struct HandoverStartIn: Codable, Sendable, Hashable {
    public let branchId: UUID?
    public let cashCountedAgorot: Int
    public let clientUuid: String
    public let counts: [HandoverCountIn]?
    public let note: String?
    /// The outgoing worker's PIN on a shared till; never stored (a PIN step needs the network).
    public let pin: String?
    public let toWorkerId: UUID?
    public let workerId: UUID?

    public init(
        clientUuid: String, branchId: UUID?, counts: [HandoverCountIn], cashCountedAgorot: Int,
        note: String?, toWorkerId: UUID?, workerId: UUID? = nil, pin: String? = nil
    ) {
        self.clientUuid = clientUuid
        self.branchId = branchId
        self.counts = counts
        self.cashCountedAgorot = cashCountedAgorot
        self.note = note
        self.toWorkerId = toWorkerId
        self.workerId = workerId
        self.pin = pin
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case cashCountedAgorot = "cash_counted_agorot"
        case clientUuid = "client_uuid"
        case counts, note, pin
        case toWorkerId = "to_worker_id"
        case workerId = "worker_id"
    }
}

/// spec: HandoverLineOut
public struct HandoverLineOut: Codable, Sendable, Hashable, Identifiable {
    public let accepted: Int?
    public let counted: Int
    public let disputed: Int?
    public let expected: Int
    public let gap: Int
    public let nameEn: String
    public let nameHe: String
    public let productId: UUID

    public var id: UUID { productId }

    public init(productId: UUID, nameHe: String, expected: Int, counted: Int, accepted: Int? = nil) {
        self.productId = productId
        self.nameHe = nameHe
        self.nameEn = ""
        self.expected = expected
        self.counted = counted
        self.gap = expected - counted
        self.accepted = accepted
        self.disputed = accepted.map { counted - $0 } ?? 0
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case accepted, counted, disputed, expected, gap
        case nameEn = "name_en"
        case nameHe = "name_he"
        case productId = "product_id"
    }

    public func name(locale: String) -> String {
        locale == "en" && !nameEn.isEmpty ? nameEn : nameHe
    }
}

/// spec: HandoverOut
public struct HandoverOut: Codable, Sendable, Hashable, Identifiable {
    public let acceptedAt: Date?
    public let branchId: UUID
    public let branchName: String
    public let cashAcceptedAgorot: Int?
    public let cashCountedAgorot: Int
    public let cashExpectedAgorot: Int
    public let cashGapAgorot: Int
    public let clientUuid: String
    public let closeId: UUID?
    public let day: LocalDate
    public let disputeNote: String?
    public let disputedUnits: Int
    public let fromName: String
    public let fromWorkerId: UUID
    public let id: UUID
    public let lines: [HandoverLineOut]
    public let missingUnits: Int
    public let note: String?
    public let resolution: String?
    public let resolveNote: String?
    public let resolvedAt: Date?
    public let startedAt: Date
    public let status: HandoverStatus
    public let toName: String?
    public let toWorkerId: UUID?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case acceptedAt = "accepted_at"
        case branchId = "branch_id"
        case branchName = "branch_name"
        case cashAcceptedAgorot = "cash_accepted_agorot"
        case cashCountedAgorot = "cash_counted_agorot"
        case cashExpectedAgorot = "cash_expected_agorot"
        case cashGapAgorot = "cash_gap_agorot"
        case clientUuid = "client_uuid"
        case closeId = "close_id"
        case day
        case disputeNote = "dispute_note"
        case disputedUnits = "disputed_units"
        case fromName = "from_name"
        case fromWorkerId = "from_worker_id"
        case id, lines
        case missingUnits = "missing_units"
        case note, resolution
        case resolveNote = "resolve_note"
        case resolvedAt = "resolved_at"
        case startedAt = "started_at"
        case status
        case toName = "to_name"
        case toWorkerId = "to_worker_id"
    }

    /// Units the outgoing worker counted (what's handed on).
    public var countedUnits: Int { lines.reduce(0) { $0 + $1.counted } }
}

/// spec: HandoverPrefillOut
public struct HandoverPrefillOut: Codable, Sendable, Hashable {
    public let branchId: UUID
    public let cashExpectedAgorot: Int
    public let day: LocalDate
    public let lines: [HandoverLineOut]
    public let workerId: UUID
    public let workerName: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case cashExpectedAgorot = "cash_expected_agorot"
        case day, lines
        case workerId = "worker_id"
        case workerName = "worker_name"
    }
}

/// spec: HandoverAcceptIn
public struct HandoverAcceptIn: Codable, Sendable, Hashable {
    public let acceptUuid: String
    /// Only when it differs from the outgoing worker's count (a dispute).
    public let cashCountedAgorot: Int?
    /// Only the lines that differ.
    public let counts: [HandoverCountIn]?
    public let note: String?
    public let pin: String?
    public let workerId: UUID?

    public init(
        acceptUuid: String, counts: [HandoverCountIn], cashCountedAgorot: Int?, note: String?,
        workerId: UUID? = nil, pin: String? = nil
    ) {
        self.acceptUuid = acceptUuid
        self.counts = counts
        self.cashCountedAgorot = cashCountedAgorot
        self.note = note
        self.workerId = workerId
        self.pin = pin
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case acceptUuid = "accept_uuid"
        case cashCountedAgorot = "cash_counted_agorot"
        case counts, note, pin
        case workerId = "worker_id"
    }
}

/// spec: HandoverAcceptOut
public struct HandoverAcceptOut: Codable, Sendable, Hashable {
    public let acceptedAt: Date?
    public let branchId: UUID
    public let branchName: String
    public let cashAcceptedAgorot: Int?
    public let cashCountedAgorot: Int
    public let cashExpectedAgorot: Int
    public let cashGapAgorot: Int
    public let clientUuid: String
    public let closeId: UUID?
    public let day: LocalDate
    public let disputeNote: String?
    public let disputedUnits: Int
    public let fromName: String
    public let fromWorkerId: UUID
    public let id: UUID
    public let lines: [HandoverLineOut]
    public let missingUnits: Int
    public let note: String?
    public let resolution: String?
    public let resolveNote: String?
    public let resolvedAt: Date?
    public let startedAt: Date
    public let status: HandoverStatus
    public let toName: String?
    public let toWorkerId: UUID?
    /// On a shared till accepted by PIN: the incoming worker now sells (`x-epona-pos-worker`).
    public let tokenExpiresIn: Int?
    public let workerToken: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case acceptedAt = "accepted_at"
        case branchId = "branch_id"
        case branchName = "branch_name"
        case cashAcceptedAgorot = "cash_accepted_agorot"
        case cashCountedAgorot = "cash_counted_agorot"
        case cashExpectedAgorot = "cash_expected_agorot"
        case cashGapAgorot = "cash_gap_agorot"
        case clientUuid = "client_uuid"
        case closeId = "close_id"
        case day
        case disputeNote = "dispute_note"
        case disputedUnits = "disputed_units"
        case fromName = "from_name"
        case fromWorkerId = "from_worker_id"
        case id, lines
        case missingUnits = "missing_units"
        case note, resolution
        case resolveNote = "resolve_note"
        case resolvedAt = "resolved_at"
        case startedAt = "started_at"
        case status
        case toName = "to_name"
        case toWorkerId = "to_worker_id"
        case tokenExpiresIn = "token_expires_in"
        case workerToken = "worker_token"
    }
}

/// spec: HandoverCancelIn
public struct HandoverCancelIn: Codable, Sendable, Hashable {
    public let pin: String?
    public let workerId: UUID?

    public init(workerId: UUID? = nil, pin: String? = nil) {
        self.workerId = workerId
        self.pin = pin
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case pin
        case workerId = "worker_id"
    }
}

/// spec: HandoverResolveIn
public struct HandoverResolveIn: Codable, Sendable, Hashable {
    public let attributeTo: HandoverAttribution
    public let note: String?

    public init(attributeTo: HandoverAttribution, note: String?) {
        self.attributeTo = attributeTo
        self.note = note
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case attributeTo = "attribute_to"
        case note
    }
}

/// spec: HandoverTimelineOut
public struct HandoverTimelineOut: Codable, Sendable, Hashable {
    public let branchId: UUID
    public let branchName: String
    public let day: LocalDate
    public let handovers: [HandoverOut]
    public let people: [TimelinePerson]
    public let segments: [TimelineSegment]

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case branchName = "branch_name"
        case day, handovers, people, segments
    }
}

/// spec: TimelinePerson
public struct TimelinePerson: Codable, Sendable, Hashable, Identifiable {
    /// nil until the person's drawer was counted (a handover or a close).
    public let cashGapAgorot: Int?
    public let holding: Bool
    public let missingUnits: Int
    public let name: String
    public let sales: Int
    public let salesAgorot: Int
    public let workerId: UUID

    public var id: UUID { workerId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case cashGapAgorot = "cash_gap_agorot"
        case holding
        case missingUnits = "missing_units"
        case name, sales
        case salesAgorot = "sales_agorot"
        case workerId = "worker_id"
    }
}

/// spec: TimelineSegment
public struct TimelineSegment: Codable, Sendable, Hashable {
    public let end: Date?
    public let endedBy: HandoverSegmentEnd
    public let handoverId: UUID?
    public let name: String
    public let start: Date
    public let workerId: UUID?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case end
        case endedBy = "ended_by"
        case handoverId = "handover_id"
        case name, start
        case workerId = "worker_id"
    }
}

/// spec: HolderOut
public struct HolderOut: Codable, Sendable, Hashable, Identifiable {
    public let branchId: UUID
    public let branchName: String
    public let name: String?
    public let pendingHandoverId: UUID?
    public let since: Date?
    public let viaHandover: Bool
    public let workerId: UUID?

    public var id: UUID { branchId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case branchName = "branch_name"
        case name
        case pendingHandoverId = "pending_handover_id"
        case since
        case viaHandover = "via_handover"
        case workerId = "worker_id"
    }
}

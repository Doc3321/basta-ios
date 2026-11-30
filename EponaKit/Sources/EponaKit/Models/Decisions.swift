import Foundation

// What each decision was worth (`app/modules/decisions/router.py`): transfers, end-of-day deals,
// supply splits, discounts and combos, an estimate first and the next morning what happened.
// The explanations are templates over the decision's own facts, never a model.

public enum DecisionKind: String, OpenEnum, CaseIterable {
    case transfer, markdown, supply, discount, combo
    case unknown
    public static var unknownValue: DecisionKind { .unknown }

    /// The kinds a filter can pick, in the web's order.
    public static let listed: [DecisionKind] = [.transfer, .markdown, .supply, .discount, .combo]
}

public enum DecisionStatus: String, OpenEnum, CaseIterable {
    case estimated, measured
    case unknown
    public static var unknownValue: DecisionStatus { .unknown }
}

/// spec: DecisionSummaryOut
public struct DecisionSummaryOut: Codable, Sendable, Hashable {
    public let byKind: [DecisionKindTotal]
    public let count: Int
    public let end: LocalDate
    public let measuredAgorot: Int
    public let pendingAgorot: Int
    public let start: LocalDate
    public let totalAgorot: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case byKind = "by_kind"
        case count, end
        case measuredAgorot = "measured_agorot"
        case pendingAgorot = "pending_agorot"
        case start
        case totalAgorot = "total_agorot"
    }
}

/// spec: DecisionKindTotal
public struct DecisionKindTotal: Codable, Sendable, Hashable {
    public let count: Int
    public let kind: DecisionKind
    public let totalAgorot: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case count, kind
        case totalAgorot = "total_agorot"
    }
}

/// spec: DecisionOut
public struct DecisionOut: Codable, Sendable, Hashable, Identifiable {
    public let branchId: UUID?
    public let branchName: String?
    public let day: LocalDate
    public let decidedAt: Date?
    public let estimatedAgorot: Int
    /// `labels` (names), `estimate` and `measured` (numbers): read by `DecisionFacts`.
    public let facts: [String: JSONValue]
    public let id: UUID
    public let kind: DecisionKind
    public let measuredAgorot: Int?
    public let status: DecisionStatus

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case branchName = "branch_name"
        case day
        case decidedAt = "decided_at"
        case estimatedAgorot = "estimated_agorot"
        case facts, id, kind
        case measuredAgorot = "measured_agorot"
        case status
    }
}

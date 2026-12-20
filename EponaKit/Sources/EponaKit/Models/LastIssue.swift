import Foundation

// "כמו פעם שעברה" on the day opening (`GET /v1/stall-ops/opening/last`): the last day's stock
// handed to this employee at this stand (else the stand's, else the employee's elsewhere).

/// spec: LastIssueLineOut
public struct LastIssueLineOut: Codable, Sendable, Hashable {
    public let productId: UUID
    public let quantity: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case productId = "product_id"
        case quantity
    }
}

/// spec: LastIssueOut
public struct LastIssueOut: Codable, Sendable, Hashable {
    /// The day it repeats (nil: nothing handed out before).
    public let day: LocalDate?
    public let lines: [LastIssueLineOut]
    /// `worker_stand` | `stand` | `worker`.
    public let source: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case day, lines, source
    }
}

extension API {
    /// The last order to start the day opening from (`supply:manage` or `ops:manage`).
    public static func getLastIssue(worker: UUID, branch: UUID) -> Endpoint<LastIssueOut> {
        .init(.get, "/v1/stall-ops/opening/last",
              query: [q("worker_id", id(worker)), q("branch_id", id(branch))].compactMap { $0 })
    }
}

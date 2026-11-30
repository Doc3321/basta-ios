import Foundation

// Why today is closed for a worker at a stand (`GET /v1/stall-ops/day-lock`,
// `stall_ops/day_lock.py`): the day opening asks before sending, so a closed day shows who
// closed it and "פתח את היום מחדש ושלח" (or who can) instead of a 409 `stand-day-closed` dead
// end. Reopening goes through the existing audited endpoints (`/day-end/{id}/reopen`,
// `/closes/{id}/reopen`).

/// What closed the day: End of Day for the whole business, the stand's close, the worker's own.
public enum DayLockKind: String, Codable, Sendable, Hashable, CaseIterable {
    case dayEnd = "day_end"
    case stand
    case station
}

/// spec: DayLockOut
public struct DayLockOut: Codable, Sendable, Hashable, Identifiable {
    /// The viewer may reopen this close (`ops:manage`; End of Day also `finance:read` and every stand).
    public let canReopen: Bool
    public let closedAt: Date
    public let closedBy: DayLockKind
    /// Who closed it (empty when unknown).
    public let closerName: String
    /// A `stall_day_closings` id for `day_end`, else a `stall_closes` id.
    public let id: UUID
    public let needs: [String]
    /// When the viewer can't reopen it: who can (owners first, at most five).
    public let whoCanReopen: [String]

    public init(canReopen: Bool, closedAt: Date, closedBy: DayLockKind, closerName: String, id: UUID,
                needs: [String] = [], whoCanReopen: [String] = []) {
        self.canReopen = canReopen
        self.closedAt = closedAt
        self.closedBy = closedBy
        self.closerName = closerName
        self.id = id
        self.needs = needs
        self.whoCanReopen = whoCanReopen
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case canReopen = "can_reopen"
        case closedAt = "closed_at"
        case closedBy = "closed_by"
        case closerName = "closer_name"
        case id, needs
        case whoCanReopen = "who_can_reopen"
    }
}

/// spec: DayLockStatusOut
public struct DayLockStatusOut: Codable, Sendable, Hashable {
    public let branchId: UUID
    public let canReopenAll: Bool
    /// Adding stock is refused until each lock is reopened.
    public let closed: Bool
    public let day: LocalDate
    /// In reopening order: End of Day, the stand, the worker's own close.
    public let locks: [DayLockOut]
    public let workerId: UUID

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case canReopenAll = "can_reopen_all"
        case closed, day, locks
        case workerId = "worker_id"
    }
}

// `DayReopenIn` (the reopen body) is declared once, in DayEnd.swift.

extension API {
    /// Today's locks for a worker at a stand (`supply:manage` or `ops:manage`, branch scope).
    public static func getDayLock(worker: UUID, branch: UUID?) -> Endpoint<DayLockStatusOut> {
        .init(.get, "/v1/stall-ops/day-lock",
              query: [q("worker_id", id(worker)), q("branch_id", branch.map(id))].compactMap { $0 })
    }
    // Reopening an End of Day close is `API.reopenDayEnd` (ControlEndpoints.swift).
}

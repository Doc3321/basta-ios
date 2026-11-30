import Foundation

// Shifts ("משמרות", `app/modules/shifts`, the web's `components/shifts`): managers plan the
// week by stand (a shift without a worker is an open shift, straight on the market), see who
// confirmed and approve taken shifts; an employee confirms their shifts ("אישור משמרת"), hands
// one to the market with an optional note, takes a colleague's or an open one, and withdraws.
// The rules (who may take what, overlaps, approval) live in the API.

/// A hand-over's state on the market.
public enum ShiftSwapStatus: String, OpenEnum, CaseIterable {
    case open, claimed, approved, rejected, withdrawn, cancelled
    case unknown
    public static var unknownValue: ShiftSwapStatus { .unknown }
}

/// `scheduled`, or `cancelled` (kept in the history).
public enum StaffShiftStatus: String, OpenEnum, CaseIterable {
    case scheduled, cancelled
    case unknown
    public static var unknownValue: StaffShiftStatus { .unknown }
}

/// The live hand-over of a shift, on the shift itself.
/// spec: ShiftSwapBrief
public struct ShiftSwapBrief: Codable, Sendable, Hashable, Identifiable {
    public let fromWorkerName: String?
    public let id: UUID
    public let note: String?
    public let status: ShiftSwapStatus
    public let toWorkerName: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, note, status
        case fromWorkerName = "from_worker_name"
        case toWorkerName = "to_worker_name"
    }
}

/// One shift (minutes after local midnight; `end_minute` may be 1440).
/// spec: StaffShiftOut
public struct StaffShiftOut: Codable, Sendable, Hashable, Identifiable {
    public let branchId: UUID
    public let branchName: String
    public let confirmedAt: Date?
    public let day: LocalDate
    public let endMinute: Int
    public let id: UUID
    public let note: String?
    public let startMinute: Int
    public let status: StaffShiftStatus
    public let swap: ShiftSwapBrief?
    /// Nil: an open shift.
    public let workerId: UUID?
    public let workerName: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case day, id, note, status, swap
        case branchId = "branch_id"
        case branchName = "branch_name"
        case confirmedAt = "confirmed_at"
        case endMinute = "end_minute"
        case startMinute = "start_minute"
        case workerId = "worker_id"
        case workerName = "worker_name"
    }
}

/// A hand-over with its shift (the market, taken shifts waiting for a manager, my swaps).
/// spec: ShiftSwapOut
public struct ShiftSwapOut: Codable, Sendable, Hashable, Identifiable {
    public let claimedAt: Date?
    public let createdAt: Date
    /// Nil: an open shift nobody handed over.
    public let fromWorkerName: String?
    public let id: UUID
    public let note: String?
    public let shift: StaffShiftOut
    public let status: ShiftSwapStatus
    public let toWorkerName: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, note, shift, status
        case claimedAt = "claimed_at"
        case createdAt = "created_at"
        case fromWorkerName = "from_worker_name"
        case toWorkerName = "to_worker_name"
    }
}

/// A worker to plan with and the stands they work at (none: any stand).
/// spec: ShiftWorkerOut
public struct ShiftWorkerOut: Codable, Sendable, Hashable, Identifiable {
    public let branchIds: [UUID]
    public let id: UUID
    public let name: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, name
        case branchIds = "branch_ids"
    }
}

/// spec: ShiftBranchOut
public struct ShiftBranchOut: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public let name: String

    enum CodingKeys: String, CodingKey, CaseIterable { case id, name }
}

/// spec: ShiftSettingsOut
public struct ShiftSettingsOut: Codable, Sendable, Hashable {
    public let swapNeedsApproval: Bool

    enum CodingKeys: String, CodingKey, CaseIterable {
        case swapNeedsApproval = "swap_needs_approval"
    }
}

/// `GET /v1/stall-ops/shifts`: the week, taken shifts waiting for approval, the workers and
/// stands to plan with, the approval setting.
/// spec: ShiftsOut
public struct ShiftsOut: Codable, Sendable, Hashable {
    public let branches: [ShiftBranchOut]
    /// `ops:manage`: add, edit, cancel, approve, the setting.
    public let canManage: Bool
    public let pending: [ShiftSwapOut]
    public let settings: ShiftSettingsOut
    public let shifts: [StaffShiftOut]
    public let workers: [ShiftWorkerOut]

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branches, pending, settings, shifts, workers
        case canManage = "can_manage"
    }
}

/// `GET /v1/station/shifts`: my shifts from today on, the market I can take from, my live (or
/// just decided) hand-overs.
/// spec: StationShiftsOut
public struct StationShiftsOut: Codable, Sendable, Hashable {
    public let market: [ShiftSwapOut]
    public let mine: [StaffShiftOut]
    public let mySwaps: [ShiftSwapOut]
    public let swapNeedsApproval: Bool

    enum CodingKeys: String, CodingKey, CaseIterable {
        case market, mine
        case mySwaps = "my_swaps"
        case swapNeedsApproval = "swap_needs_approval"
    }
}

/// A new or changed shift (no worker: an open shift). New shifts are idempotent by `client_uuid`.
/// spec: StaffShiftIn
public struct StaffShiftIn: Codable, Sendable, Hashable {
    public let branchId: UUID
    public let clientUuid: String?
    public let day: LocalDate
    public let endMinute: Int
    public let note: String?
    public let startMinute: Int
    public let workerId: UUID?

    public init(clientUuid: String?, branchId: UUID, workerId: UUID?, day: LocalDate, startMinute: Int,
                endMinute: Int, note: String?) {
        self.clientUuid = clientUuid
        self.branchId = branchId
        self.workerId = workerId
        self.day = day
        self.startMinute = startMinute
        self.endMinute = endMinute
        self.note = note
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case day, note
        case branchId = "branch_id"
        case clientUuid = "client_uuid"
        case endMinute = "end_minute"
        case startMinute = "start_minute"
        case workerId = "worker_id"
    }
}

/// spec: ShiftSettingsIn
public struct ShiftSettingsIn: Codable, Sendable, Hashable {
    public let swapNeedsApproval: Bool

    public init(swapNeedsApproval: Bool) { self.swapNeedsApproval = swapNeedsApproval }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case swapNeedsApproval = "swap_needs_approval"
    }
}

/// "מסירה לשוק" with an optional note shown on the market.
/// spec: ShiftOfferIn
public struct ShiftOfferIn: Codable, Sendable, Hashable {
    public let note: String?

    public init(note: String?) { self.note = note }

    enum CodingKeys: String, CodingKey, CaseIterable { case note }
}

/// spec: ShiftSwapDecideIn
public struct ShiftSwapDecideIn: Codable, Sendable, Hashable {
    public let approve: Bool

    public init(approve: Bool) { self.approve = approve }

    enum CodingKeys: String, CodingKey, CaseIterable { case approve }
}

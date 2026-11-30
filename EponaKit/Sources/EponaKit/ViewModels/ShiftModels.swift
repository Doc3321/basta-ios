import Foundation
import Observation

// Shifts ("משמרות", `app/modules/shifts`, the web's `ShiftBoard.tsx` and `MyShifts.tsx`): the
// managers' week board with approvals and the approval setting, the add / edit sheet, the
// employee's shifts and the market, and handing a shift to the market.

/// The managers' week (`/v1/stall-ops/shifts`): shifts by day, taken shifts waiting for
/// approval, the approval setting.
@MainActor
@Observable
public final class ShiftBoardModel {
    public private(set) var data: ShiftsOut?
    public var problem: APIError?
    /// The swap being decided (its id) or `"approval"`: one tap at a time.
    public private(set) var busy: String?
    /// The Sunday of the week on screen.
    public private(set) var weekStart: LocalDate
    /// One stand, or all of mine.
    public var branch: UUID?
    public var notice: Notice?

    public enum Notice: Sendable, Hashable { case approved, rejected }

    public let today: LocalDate
    private let api: APIClient

    public init(api: APIClient, today: LocalDate = JerusalemTime.today()) {
        self.api = api
        self.today = today
        self.weekStart = ShiftLogic.weekStart(today)
    }

    public var weekEnd: LocalDate { JerusalemTime.adding(days: 6, to: weekStart) }

    /// The week's scheduled shifts by day.
    public var days: [ShiftDay] { ShiftLogic.byDay(ShiftLogic.live(data?.shifts ?? [])) }

    /// The day a new shift starts on.
    public var newShiftDay: LocalDate { ShiftLogic.defaultDay(weekStart: weekStart, today: today) }

    public func load() async {
        let week = weekStart
        do {
            let out = try await api.send(API.listShifts(start: week, end: weekEnd, branch: branch))
            // A late answer for a week the person already left is dropped.
            guard week == weekStart else { return }
            data = out
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    /// The previous (-1) or next (+1) week.
    public func moveWeek(_ step: Int) async {
        weekStart = JerusalemTime.adding(days: 7 * step, to: weekStart)
        await load()
    }

    /// "אישור" / "לא מאשר/ת" on a taken shift.
    public func decide(_ swap: ShiftSwapOut, approve: Bool) async {
        guard busy == nil else { return }
        busy = swap.id.uuidString
        defer { busy = nil }
        var failed: APIError?
        do {
            _ = try await api.send(API.decideShiftSwap(swap.id, ShiftSwapDecideIn(approve: approve)))
            notice = approve ? .approved : .rejected
        } catch {
            failed = APIError.from(error)
        }
        // Fresh either way (someone else may have decided it); the error stays on screen.
        await load()
        if let failed { problem = failed }
    }

    public func isDeciding(_ swap: ShiftSwapOut) -> Bool { busy == swap.id.uuidString }

    /// "החלפת משמרת דורשת אישור מנהל" (owners and whole-business managers; 403 otherwise).
    public func setApproval(_ on: Bool) async {
        guard busy == nil else { return }
        busy = "approval"
        defer { busy = nil }
        var failed: APIError?
        do {
            _ = try await api.send(API.updateShiftSettings(ShiftSettingsIn(swapNeedsApproval: on)))
        } catch {
            failed = APIError.from(error)
        }
        await load()
        if let failed { problem = failed }
    }
}

/// "משמרת חדשה" / "עריכת משמרת": stand, worker (none = an open shift on the market), day,
/// times, note; cancelling an existing shift asks once more. A new shift keeps one
/// `client_uuid` across retries, so a repeated tap never adds it twice.
@MainActor
@Observable
public final class ShiftEditorModel {
    public let shift: StaffShiftOut?
    public let branches: [ShiftBranchOut]
    public var branch: UUID?
    public var worker: UUID?
    public var day: LocalDate
    public var start: Int
    public var end: Int
    public var note: String
    public private(set) var busy: Busy?
    /// "לבטל את המשמרת?": the second tap cancels.
    public private(set) var sure = false
    public var problem: APIError?

    public enum Busy: Sendable, Hashable { case save, cancel }

    private let allWorkers: [ShiftWorkerOut]
    private let api: APIClient
    private let clientUUID = ClientUUID.make("sf")

    public init(api: APIClient, board: ShiftsOut, shift: StaffShiftOut?, defaultDay: LocalDate) {
        self.api = api
        self.shift = shift
        self.branches = board.branches
        self.allWorkers = board.workers
        self.branch = shift?.branchId ?? board.branches.first?.id
        self.worker = shift?.workerId
        self.day = shift?.day ?? defaultDay
        self.start = shift?.startMinute ?? 480
        self.end = shift?.endMinute ?? 840
        self.note = shift?.note ?? ""
    }

    /// The workers of the chosen stand (and those without a stand).
    public var workers: [ShiftWorkerOut] { ShiftLogic.workers(allWorkers, at: branch) }

    public var valid: Bool { branch != nil && ShiftLogic.isValid(start: start, end: end) }

    /// A stand change drops a worker who doesn't work there.
    public func branchChanged() {
        if let w = worker, !workers.contains(where: { $0.id == w }) { worker = nil }
    }

    /// Saves; true once done.
    public func save() async -> Bool {
        guard valid, let branch, busy == nil else { return false }
        busy = .save
        defer { busy = nil }
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = StaffShiftIn(clientUuid: shift == nil ? clientUUID : nil, branchId: branch, workerId: worker,
                                day: day, startMinute: start, endMinute: end, note: text.isEmpty ? nil : text)
        do {
            if let shift {
                _ = try await api.send(API.updateShift(shift.id, body))
            } else {
                _ = try await api.send(API.createShift(body))
            }
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// "ביטול המשמרת": the first tap asks, the second cancels; true once cancelled.
    public func cancel() async -> Bool {
        guard let shift, busy == nil else { return false }
        guard sure else {
            sure = true
            return false
        }
        busy = .cancel
        defer { busy = nil }
        do {
            _ = try await api.send(API.cancelShift(shift.id))
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}

/// The employee's "המשמרות שלי" (`/v1/station/shifts`): confirm, withdraw, take from the market.
@MainActor
@Observable
public final class MyShiftsModel {
    public private(set) var data: StationShiftsOut?
    public var problem: APIError?
    /// The shift or swap being sent.
    public private(set) var busy: UUID?
    public var notice: Notice?

    public enum Notice: Sendable, Hashable { case confirmed, withdrawn, taken, takenPending, offered }

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        do {
            data = try await api.send(API.listMyShifts())
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    /// "ההחלפות שלי": hand-overs someone took that are no longer open.
    public var decidedSwaps: [ShiftSwapOut] { ShiftLogic.decidedSwaps(data?.mySwaps ?? []) }

    /// "אישור משמרת".
    public func confirm(_ shift: StaffShiftOut) async {
        await run(shift.id, done: .confirmed) { try await self.api.send(API.confirmMyShift(shift.id)) }
    }

    /// "ביטול המסירה" (my offer) or letting go of a shift I asked to take.
    public func withdraw(_ swap: UUID) async {
        await run(swap, done: .withdrawn) { try await self.api.send(API.withdrawShiftSwap(swap)) }
    }

    /// "אני לוקח/ת".
    public func claim(_ swap: ShiftSwapOut) async {
        let pending = data?.swapNeedsApproval ?? true
        await run(swap.id, done: pending ? .takenPending : .taken) {
            try await self.api.send(API.claimShiftSwap(swap.id))
        }
    }

    /// After the offer sheet: the banner and a fresh list.
    public func offered() async {
        notice = .offered
        await load()
    }

    private func run<T>(_ id: UUID, done: Notice, _ call: () async throws -> T) async {
        guard busy == nil else { return }
        busy = id
        defer { busy = nil }
        do {
            _ = try await call()
            problem = nil
            notice = done
            await load()
        } catch {
            problem = APIError.from(error)
        }
    }
}

/// "מסירת משמרת לשוק": an optional note shown on the market.
@MainActor
@Observable
public final class ShiftOfferModel {
    public let shift: StaffShiftOut
    public var note = ""
    public private(set) var busy = false
    public var problem: APIError?

    private let api: APIClient

    public init(api: APIClient, shift: StaffShiftOut) {
        self.api = api
        self.shift = shift
    }

    /// True once the shift is on the market.
    public func offer() async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            _ = try await api.send(API.offerMyShift(shift.id, ShiftOfferIn(note: text.isEmpty ? nil : text)))
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}

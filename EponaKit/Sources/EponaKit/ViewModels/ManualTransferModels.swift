import Foundation
import Observation

/// "העברת זרים" (`ManualTransferView`, the web's `/ops/transfers/new`): pick the sending stand,
/// the receiving stand (and who receives there), how many of each product with both stands'
/// before → after live, then one confirmation that moves the stock at once
/// (`POST /v1/stall-ops/transfers/manual`). A closed day reopens exactly its locks first; the
/// result can be undone while nothing of it was sold.
@MainActor
@Observable
public final class ManualTransferModel {
    public enum Step: Int, Sendable, CaseIterable { case from = 1, to = 2, what = 3 }

    public private(set) var setup: ManualTransferSetupOut?
    public private(set) var workers: [ShopWorkerOut] = []
    public private(set) var busy = false
    public private(set) var loading = false
    public var problem: APIError?
    public var from: UUID?
    public var to: UUID?
    /// Who receives, when the manager picked someone other than the stand's default.
    public var receiverID: UUID?
    public private(set) var asked: [UUID: Int] = [:]
    public var note = ""
    public var step: Step
    /// The last move (or its undo), for the success screen.
    public private(set) var result: ManualTransferOut?

    private let api: APIClient
    private var clientUUID = KeptUUID("mtx")

    public init(api: APIClient, from: UUID? = nil, to: UUID? = nil) {
        self.api = api
        self.from = from
        self.to = to
        self.step = from == nil ? .from : (to == nil ? .to : .what)
    }

    public func load() async {
        loading = setup == nil
        defer { loading = false }
        do {
            async let s = api.send(API.getManualTransferSetup())
            async let w = api.send(API.listShopWorkers())
            setup = try await s
            workers = ((try? await w) ?? []).filter(\.active)
        } catch {
            problem = APIError.from(error)
        }
    }

    // MARK: the choice

    public var stands: [ManualStandOut] { setup?.stands ?? [] }
    public var source: ManualStandOut? { stands.first { $0.branchId == from } }
    public var destination: ManualStandOut? { stands.first { $0.branchId == to } }
    public var destinations: [ManualStandOut] { stands.filter { $0.branchId != from } }
    public var products: [ManualProductOut] { ManualTransferLogic.movable(setup, from: source) }
    /// The choice within what the sending stand holds now (the numbers move under the screen).
    public var quantities: [UUID: Int] { ManualTransferLogic.clampAll(asked, from: source) }
    public var shrank: Bool { ManualTransferLogic.total(quantities) < ManualTransferLogic.total(asked) }
    public var total: Int { ManualTransferLogic.total(quantities) }
    public var lines: [ManualTransferLogic.After] {
        ManualTransferLogic.after(from: source, to: destination, quantities: quantities,
                                  order: products.map(\.productId))
    }

    /// The stand's default receiver or the one picked; anyone in the business when nobody works
    /// at that stand today (they are put on it with the stock).
    public var receiver: ManualReceiverOut? {
        if let r = ManualTransferLogic.receiver(destination, picked: receiverID) { return r }
        guard let receiverID, let w = workers.first(where: { $0.id == receiverID }) else { return nil }
        return ManualReceiverOut(workerId: w.id, name: w.name, number: w.number)
    }

    public var blocker: ManualTransferLogic.Blocker? {
        ManualTransferLogic.blocker(from: source, to: destination, receiver: receiver, quantities: quantities)
    }
    public var locks: [DayLockOut] {
        ManualTransferLogic.locksToReopen(from: source, to: destination, receiver: receiver)
    }
    public var closedOnly: Bool { blocker == .fromClosed || blocker == .toClosed }
    public var canSend: Bool { blocker == nil && !busy }
    public var canReopenAndSend: Bool {
        closedOnly && !locks.isEmpty && DayLockPlan.canReopenAll(locks) && total > 0 && !busy
    }

    public func pickFrom(_ id: UUID) {
        from = id
        if to == id { to = nil }
        asked = [:]
        problem = nil
        step = to == nil ? .to : .what
    }

    public func pickTo(_ id: UUID) {
        to = id
        receiverID = nil
        problem = nil
        step = .what
    }

    public func back() {
        step = Step(rawValue: max(step.rawValue - 1, 1)) ?? .from
    }

    public func quantity(_ product: UUID) -> Int { quantities[product] ?? 0 }
    public func held(_ product: UUID) -> Int { ManualTransferLogic.left(source, product) }

    public func set(_ product: UUID, _ value: Int) {
        let n = ManualTransferLogic.clamp(value, max: held(product))
        asked[product] = n > 0 ? n : nil
    }

    /// "הכל": everything the sending stand holds of it (a second tap clears it).
    public func toggleAll(_ product: UUID) {
        let have = held(product)
        set(product, quantity(product) == have ? 0 : have)
    }

    // MARK: sending

    /// Moves the stock now; true when it went through.
    @discardableResult
    public func send() async -> Bool {
        guard !busy else { return false }
        guard let source, let destination, let receiver, canSend else { return false }
        busy = true
        defer { busy = false }
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let what = [source.branchId.uuidString, destination.branchId.uuidString, receiver.workerId.uuidString]
        let body = ManualTransferIn(
            clientUuid: clientUUID.uuid(for: what), fromBranchId: source.branchId, toBranchId: destination.branchId,
            toWorkerId: receiver.workerId,
            lines: ManualTransferLogic.lines(quantities, order: products.map(\.productId)),
            note: trimmed.isEmpty ? nil : trimmed)
        do {
            result = try await api.send(API.createManualTransfer(body))
            asked = [:]
            note = ""
            clientUUID.renew()
            problem = nil
            await load()
            return true
        } catch {
            problem = APIError.from(error)
            // A closed day or fewer left: read the stands again (locks, real numbers).
            await load()
            return false
        }
    }

    /// Reopens exactly the closes listed (audited, with `reason`), then reads the stands again;
    /// the screen then confirms and sends. Stops at the first refusal.
    @discardableResult
    public func reopen(reason: String) async -> Bool {
        guard !busy else { return false }
        guard canReopenAndSend else { return false }
        busy = true
        defer { busy = false }
        do {
            for step in DayLockPlan.steps(locks) {
                switch step.closedBy {
                case .dayEnd: _ = try await api.send(API.reopenDayEnd(step.id, DayReopenIn(reason: reason)))
                case .stand, .station: _ = try await api.send(API.reopenClose(step.id, ReopenIn(reason: reason)))
                }
            }
        } catch {
            problem = APIError.from(error)
            await load()
            return false
        }
        await load()
        return true
    }

    /// "ביטול": the move backwards while the receiving stand still holds it.
    @discardableResult
    public func undo() async -> Bool {
        guard let result, !result.undone, !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            self.result = try await api.send(API.undoManualTransfer(result.batch))
            problem = nil
            await load()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// "העברה נוספת": the same sending stand, a new destination.
    public func another() {
        result = nil
        to = nil
        receiverID = nil
        step = from == nil ? .from : .to
    }
}

import Foundation
import Observation

/// ניהול מלאי לדוכן (`GET /v1/stall-ops/stands/{id}/supply`, polled every 20 s like the web's
/// `StandSupply.tsx`): one stand's stock, who holds what, the day's movements, transfers in and
/// out, open supply requests and the suggestions touching it. Every action goes through the
/// existing endpoints: `stations/issue` (waste / returned on a worker's station; adding stock
/// uses `StockIssueModel`), `transfers`, `supply-requests/{id}/decide`.
@MainActor
@Observable
public final class StandSupplyModel {
    public let branchID: UUID
    public let day: LocalDate?
    public private(set) var supply: StandSupplyOut?
    /// The other stands, for "העברה לדוכן אחר".
    public private(set) var branches: [BranchOut] = []
    /// The business's workers, for "עובדים בדוכן" (`ops:manage`; loaded by that section).
    public private(set) var workers: [ShopWorkerOut] = []
    /// The worker being assigned or removed right now.
    public private(set) var assigning: UUID?
    public private(set) var busy = false
    public var problem: APIError?
    public var notice: Notice?

    public enum Notice: Sendable, Hashable {
        case wasteSaved, returnedSaved, transferSent, transferCancelled, decided
        /// "הסחורה נרשמה בדוכן {to}" after "אישור שהגיע".
        case transferArrived(String)
        /// "המלאי של {name} עודכן".
        case corrected(String)
        /// "{name} שובץ/ה לדוכן" / "{name} הוסר/ה מהדוכן".
        case workerAdded(String), workerRemoved(String)
    }

    private let api: APIClient
    private var adjustUUID = KeptUUID("adj")
    private var moveUUID = KeptUUID("stx")
    private var correctUUID = KeptUUID("fix")

    public init(api: APIClient, branchID: UUID, day: LocalDate? = nil) {
        self.api = api
        self.branchID = branchID
        self.day = day
    }

    public func load() async {
        let asked = day
        do {
            let out = try await api.send(API.getStandSupply(branchID, day: day))
            guard asked == day else { return }
            supply = out
            problem = nil
        } catch {
            guard asked == day else { return }
            // Keep the last numbers on screen; the banner says they're stale.
            problem = APIError.from(error)
        }
    }

    public func live(every interval: Duration = .seconds(20)) async {
        while !Task.isCancelled {
            await load()
            try? await Task.sleep(for: interval)
        }
    }

    public func loadBranches() async {
        if branches.isEmpty, let list = try? await api.send(API.listShopBranches()) { branches = list }
    }

    public func loadWorkers() async {
        do {
            workers = try await api.send(API.listShopWorkers())
        } catch {
            problem = APIError.from(error)
        }
    }

    /// Workers assigned to this stand.
    public var standWorkers: [ShopWorkerOut] { StandWorkers.assigned(workers, branch: branchID) }
    /// Active workers "שיוך עובד" can add.
    public var otherWorkers: [ShopWorkerOut] { StandWorkers.assignable(workers, branch: branchID) }

    /// "שיוך עובד" (`on`) or "הסרה מהדוכן": the worker's stands plus or minus this one
    /// (`PUT /v1/stall-ops/workers/{id}/stand`); their other stands stay.
    @discardableResult
    public func assign(_ worker: ShopWorkerOut, on: Bool) async -> Bool {
        assigning = worker.id
        defer { assigning = nil }
        let ids = StandWorkers.standsWith(worker.branchIds, branch: branchID, on: on)
        do {
            _ = try await api.send(API.setStallWorkerStand(worker.id, WorkerStandIn(branchIds: ids)))
            notice = on ? .workerAdded(worker.name) : .workerRemoved(worker.name)
            problem = nil
            await loadWorkers()
            await load()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// Stands stock can go to: active, not archived, not this one.
    public var otherStands: [BranchOut] {
        branches.filter { $0.id != branchID && ($0.active ?? true) && $0.archivedAt == nil }
    }

    /// Whom "+ הוסף מלאי" gives to by default.
    public var defaultWorker: StandSupplyWorkerOut? {
        guard let s = supply else { return nil }
        return StandSupplyLogic.pickWorker(s.workers, preferred: s.defaultWorkerId)
    }

    /// The stations holding some of a product now (waste / a return is recorded on one).
    public func holders(of product: UUID) -> [StandSupplyStationOut] {
        (supply?.stations ?? []).filter { st in st.holdings.contains { $0.productId == product && $0.left > 0 } }
    }

    public func left(of product: UUID, worker: UUID) -> Int {
        supply?.stations.first { $0.workerId == worker }?.holdings.first { $0.productId == product }?.left ?? 0
    }

    /// Waste or a return recorded by the manager on a worker's station (idempotent per tap).
    @discardableResult
    public func adjust(_ kind: StockAdjustKind, product: UUID, worker: UUID, quantity: Int, reason: String?) async -> Bool {
        guard !busy else { return false }
        guard quantity > 0 else { return false }
        busy = true
        defer { busy = false }
        let body = IssueIn(clientUuid: adjustUUID.uuid(for: ["\(kind)", product.uuidString, worker.uuidString]), workerId: worker, branchId: branchID, adjust: kind,
                           lines: [CloseCountIn(productId: product, counted: quantity)], reason: reason)
        do {
            _ = try await api.send(API.issueStationStock(body))
            adjustUUID.renew()
            notice = kind == .waste ? .wasteSaved : .returnedSaved
            await load()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// "תיקון כמות": how many of each product a worker really holds (only changed lines are sent;
    /// the server writes the difference with the note).
    @discardableResult
    public func correct(_ station: StandSupplyStationOut, counts: [UUID: Int], note: String) async -> Bool {
        guard !busy else { return false }
        let lines = StandSupplyLogic.correctionLines(station.holdings, counts: counts)
        guard !lines.isEmpty else { return false }
        busy = true
        defer { busy = false }
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        // A count is the final number, so other counts are simply another correction.
        let what = [station.workerId.uuidString] + lines.map { "\($0)" }
        let body = StockCorrectIn(clientUuid: correctUUID.uuid(for: what), workerId: station.workerId, branchId: branchID, lines: lines,
                                  note: trimmed.isEmpty ? nil : String(trimmed.prefix(300)))
        do {
            _ = try await api.send(API.correctStationStock(body))
            correctUUID.renew()
            notice = .corrected(station.workerName)
            problem = nil
            await load()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// "העברה לדוכן אחר": pending until the receiving stand confirms.
    @discardableResult
    public func move(product: UUID, to: UUID, quantity: Int) async -> Bool {
        guard !busy else { return false }
        guard quantity > 0 else { return false }
        busy = true
        defer { busy = false }
        let body = StandTransferIn(clientUuid: moveUUID.uuid(for: [product.uuidString, to.uuidString]), productId: product, fromBranchId: branchID, toBranchId: to,
                                   quantity: quantity)
        do {
            _ = try await api.send(API.createStallTransfer(body))
            moveUUID.renew()
            notice = .transferSent
            await load()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    public func cancel(_ transfer: StandTransferOut) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            _ = try await api.send(API.cancelStallTransfer(transfer.id))
            notice = .transferCancelled
            await load()
        } catch {
            problem = APIError.from(error)
        }
    }

    /// "אישור שהגיע" on a transfer coming into this stand: the stock moves at once
    /// (`POST /transfers/{id}/complete`, `supply:manage`).
    public func complete(_ transfer: StandTransferOut) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let out = try await api.send(API.completeStallTransfer(transfer.id))
            notice = .transferArrived(out.toName)
            await load()
        } catch {
            problem = APIError.from(error)
        }
    }

    /// Approve all (`quantity` = asked), part, or decline (0).
    @discardableResult
    public func decide(_ request: SupplyRequestOut, quantity: Int) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            _ = try await api.send(API.decideSupplyRequest(
                request.id, SupplyDecisionIn(approvedQuantity: max(0, min(quantity, request.quantity)))))
            notice = .decided
            await load()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}

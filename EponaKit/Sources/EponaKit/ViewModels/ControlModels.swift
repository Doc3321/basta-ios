import Foundation
import Observation

/// The stand control center's home (`GET /v1/stall-ops/control`, polled every 20 s like the
/// web's `ControlCenter.tsx`): today's forecast, recorded revenue, bunches left everywhere, who
/// is on shift, the top stand, the stands red first, "דורש טיפול עכשיו" (the server's ranked
/// actions), transfer suggestions and the ones waiting for a stand, the tills. Branch managers
/// see their stands only; the API scopes every call.
@MainActor
@Observable
public final class ControlCenterModel {
    public private(set) var control: ControlOut?
    /// Optional fields the web may add (forecast vs the same weekday, stock value); empty today.
    public private(set) var extras = ControlExtras()
    public private(set) var transfers: [StandTransferOut] = []
    public private(set) var loading = false
    public private(set) var busy = false
    public var problem: APIError?
    /// What the last tap did, for a short confirmation on screen.
    public var notice: Notice?

    public enum Notice: Sendable, Hashable {
        case transferSent, transferIgnored, transferCancelled, discountReviewed, stockAdded, standChanged
        case gmailSaved, gmailRemoved, roleChanged, ownerPromoted
        /// "הסחורה נרשמה בדוכן {to}" after "אישור שהגיע".
        case transferArrived(String)
        /// "המלאי עודכן בשני הדוכנים ({to})" after "בוצע – כבר הועבר".
        case transferDone(String)
        /// "המלאי של {name} עודכן" after "אישור והורדה" (stock taken off a worker).
        case stockRemoved(String)
        /// "ההעברה בוטלה – הזרים חזרו לדוכן {from}" after undoing a manual transfer.
        case manualUndone(String)
    }

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        loading = control == nil
        defer { loading = false }
        do {
            let out = try await api.send(API.getStallControlLive())
            control = out.base
            extras = out.extra
            problem = nil
        } catch {
            // Keep the last numbers on screen; the banner says they're stale.
            problem = APIError.from(error)
        }
    }

    /// Runs until the screen's task is cancelled.
    public func live(every interval: Duration = .seconds(20)) async {
        while !Task.isCancelled {
            await load()
            try? await Task.sleep(for: interval)
        }
    }

    /// Red first, then the fewest left (the server sends them that way; kept stable here).
    public var stands: [ControlStandOut] { StockLevel.stands(control?.stands ?? []) }

    /// Expected revenue from today's stock (allocated × list price) beside the actual sales;
    /// never added together.
    public var expectedAgorot: Int { control?.expectedAgorot ?? 0 }
    public var actualAgorot: Int { control.map { $0.actualAgorot ?? $0.recordedAgorot } ?? 0 }

    /// Today's forecast against the same weekday, in percent, when the server says.
    public var forecastChangePct: Int? {
        guard let c = control else { return nil }
        return ForecastCompare.pct(forecast: c.forecastAgorot, extras: extras)
    }

    public func unit(locale: String) -> String {
        control?.thresholds.unit(locale: locale) ?? StockUnit.word(he: nil, en: nil, locale: locale)
    }

    // MARK: transfers between stands

    public func loadTransfers() async {
        do {
            transfers = try await api.send(API.listStallTransfers())
        } catch {
            problem = APIError.from(error)
        }
    }

    public var pendingTransfers: [StandTransferOut] { transfers.filter { $0.status == .pending } }
    /// After a "בוצע" that didn't record every line: a new uuid for each line whose transfer was
    /// closed meanwhile, so the next tap really moves it (the others keep theirs).
    public private(set) var renewedUUIDs: [UUID: String] = [:]

    /// "בוצע" succeeded only when every product came back as arrived.
    private func settle(_ made: [StandTransferOut], products: [UUID]) -> Bool {
        renewedUUIDs = TransferAlert.renewed(made)
        guard TransferAlert.allArrived(made, products: products) else {
            problem = TransferAlert.incomplete
            return false
        }
        return true
    }

    /// "הגיעו היום": today's transfers the receiving stand (or a manager) confirmed.
    /// Today's arrivals, and manual transfers undone today (shown struck through).
    public var arrivedTransfers: [StandTransferOut] {
        transfers.filter { $0.status == .accepted || $0.status == .undone }
    }

    /// "אשר העברה": a pending transfer the receiving stand confirms on its phone; nothing moves
    /// until then. A bundled suggestion (`lines`) goes as one batch, one transfer per product
    /// (each quantity from `quantities`, else the server's, kept within what the sender can
    /// spare). Idempotent by `client_uuid` (per product for a batch: pass the same uuids on a
    /// retry). `done` ("בוצע – כבר הועבר"): the stock already moved, so both stands are updated
    /// at once instead of waiting for the receiving stand.
    @discardableResult
    public func approve(
        _ suggestion: StandTransferSuggestionOut, quantity: Int? = nil,
        clientUUID: String = ClientUUID.make("stx"),
        quantities: [UUID: Int] = [:], clientUUIDs: [UUID: String] = [:],
        done: Bool = false
    ) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            var made: [StandTransferOut] = []
            if let lines = suggestion.lines, !lines.isEmpty {
                let body = StandTransferBatchIn(
                    fromBranchId: suggestion.fromBranchId, toBranchId: suggestion.toBranchId,
                    lines: lines.map { l in
                        StandTransferBatchLineIn(
                            clientUuid: clientUUIDs[l.productId] ?? "\(clientUUID)-\(l.productId.uuidString.prefix(8))",
                            productId: l.productId,
                            quantity: TransferQuantity.clamp(quantities[l.productId] ?? l.quantity, max: l.maxQuantity))
                    },
                    done: done)
                made = try await api.send(API.createStallTransferBatch(body))
            } else {
                let body = StandTransferIn(
                    clientUuid: clientUUID, productId: suggestion.productId, fromBranchId: suggestion.fromBranchId,
                    toBranchId: suggestion.toBranchId, quantity: max(1, quantity ?? suggestion.quantity),
                    done: done)
                made = [try await api.send(API.createStallTransfer(body))]
            }
            for out in made {
                transfers.removeAll { $0.id == out.id }
                transfers.insert(out, at: 0)
            }
            problem = nil
            await load()
            if done, !settle(made, products: suggestion.items.map(\.productId)) { return false }
            notice = done ? .transferDone(suggestion.toName) : .transferSent
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// The transfer alert card's "בוצע" (`TransferAlert.batch`): every product at its suggested
    /// quantity, recorded as already moved, through `POST /v1/stall-ops/transfers/batch`. The
    /// caller keeps `clientUUIDs`, so a retry after a failure returns the same transfers.
    @discardableResult
    public func markDone(_ suggestion: StandTransferSuggestionOut, clientUUIDs: [UUID: String]) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            let body = TransferAlert.batch(suggestion, clientUUIDs: clientUUIDs)
            let made = try await api.send(API.createStallTransferBatch(body))
            for out in made {
                transfers.removeAll { $0.id == out.id }
                transfers.insert(out, at: 0)
            }
            problem = nil
            await load()
            return settle(made, products: body.lines.map(\.productId))
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// "התעלם": no suggestion for that stand and product for two hours.
    @discardableResult
    public func ignore(_ suggestion: StandTransferSuggestionOut) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            _ = try await api.send(API.ignoreStallTransfer(
                StandTransferIgnoreIn(productId: suggestion.productId, toBranchId: suggestion.toBranchId)))
            notice = .transferIgnored
            problem = nil
            await load()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// "ביטול ההעברה" on a manual transfer (every line of its batch), while the receiving stand
    /// still holds it (409 `manual-transfer-sold` otherwise).
    @discardableResult
    public func undoManual(_ transfer: StandTransferOut) async -> Bool {
        guard !busy else { return false }
        guard let batch = transfer.batch else { return false }
        busy = true
        defer { busy = false }
        do {
            _ = try await api.send(API.undoManualTransfer(batch))
            notice = .manualUndone(transfer.fromName)
            problem = nil
            await loadTransfers()
            await load()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    public func cancel(_ transfer: StandTransferOut) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            let out = try await api.send(API.cancelStallTransfer(transfer.id))
            if let i = transfers.firstIndex(where: { $0.id == out.id }) { transfers[i] = out }
            notice = .transferCancelled
            problem = nil
            await load()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// "אישור שהגיע": the owner or a manager confirms the stock arrived; it moves at once, like
    /// the receiving stand's employee accepting it (`POST /transfers/{id}/complete`).
    @discardableResult
    public func complete(_ transfer: StandTransferOut) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            let out = try await api.send(API.completeStallTransfer(transfer.id))
            if let i = transfers.firstIndex(where: { $0.id == out.id }) { transfers[i] = out }
            notice = .transferArrived(out.toName)
            problem = nil
            await load()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    // MARK: discounts

    /// "אשר הנחה חריגה" (`ops:manage`, audited); the action leaves the list on the next load.
    @discardableResult
    public func reviewDiscount(_ discount: UUID) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            _ = try await api.send(API.reviewStallDiscount(discount))
            notice = .discountReviewed
            problem = nil
            await load()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}

/// עובדים (`GET /v1/stall-ops/employees`): every worker with stock today, red first then the
/// fewest left, and the active workers who haven't been given stock yet.
@MainActor
@Observable
public final class EmployeesModel {
    public private(set) var employees: EmployeesOut?
    public private(set) var loading = false
    public var problem: APIError?
    /// The list's chip, search and order.
    public var filter: EmployeeFilter = .all
    public var query = ""
    public var sort: EmployeeSort = .urgency
    /// Workers with their sign-in state (`shop:manage` only), by id.
    public private(set) var workers: [UUID: Extended<ShopWorkerOut, WorkerInviteExtras>] = [:]
    /// Invites made on this phone, by worker (the link and its expiry).
    public private(set) var invites: [UUID: EmployeeInviteOut] = [:]
    public private(set) var busy = false
    /// A worker just deleted from their screen, for the list's banner.
    public var removed: RemovedWorker?

    public struct RemovedWorker: Sendable, Hashable {
        public let name: String
        /// Kept under "עובדים שנמחקו" (they had history).
        public let archived: Bool

        public init(name: String, archived: Bool) {
            self.name = name
            self.archived = archived
        }
    }

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        loading = employees == nil
        defer { loading = false }
        do {
            employees = try await api.send(API.listStallEmployees())
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
        await loadPresence()
    }

    /// Today's presence board by worker (absences today, the longest), only when the business
    /// uses stand presence (the rows carry `presence`); quietly empty otherwise.
    public private(set) var presenceRows: [UUID: PresenceRowOut] = [:]

    public func loadPresence() async {
        guard (employees?.rows ?? []).contains(where: { $0.presence != nil }) else {
            presenceRows = [:]
            return
        }
        if let rows = try? await api.send(API.listStallPresence()) {
            presenceRows = Dictionary(rows.map { ($0.workerId, $0) }, uniquingKeysWith: { first, _ in first })
        }
    }

    public func live(every interval: Duration = .seconds(20)) async {
        while !Task.isCancelled {
            await load()
            try? await Task.sleep(for: interval)
        }
    }

    public var rows: [EmployeeRowOut] { StockLevel.employees(employees?.rows ?? []) }
    public var idle: [EmployeeIdleOut] { employees?.idle ?? [] }

    /// The rows for the chip, the search and the order.
    public var visible: [EmployeeRowOut] {
        EmployeeBoard.rows(employees?.rows ?? [], filter: filter, query: query, sort: sort)
    }

    /// Idle workers matching the search (shown under "all" only).
    public var visibleIdle: [EmployeeIdleOut] {
        guard filter == .all else { return [] }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().replacingOccurrences(of: "#", with: "")
        guard !q.isEmpty else { return idle }
        return idle.filter { $0.name.lowercased().contains(q) || ($0.number.map { String($0).hasPrefix(q) } ?? false) }
    }

    public var counts: [EmployeeFilter: Int] { EmployeeFilter.counts(employees?.rows ?? []) }

    // MARK: workers and invites (`shop:manage`)

    public func loadWorkers() async {
        if let list = try? await api.send(API.listShopWorkersLive()) {
            workers = Dictionary(list.map { ($0.base.id, $0) }, uniquingKeysWith: { first, _ in first })
        }
    }

    public func inviteState(_ worker: UUID, now: Date = Date()) -> InviteState {
        let w = workers[worker]
        return WorkerInvites.state(
            hasLogin: w?.base.hasLogin, serverPending: w?.extra.invitePending, local: invites[worker], now: now)
    }

    public func phone(of worker: UUID) -> String? { workers[worker]?.base.phone }

    /// A new worker (`POST /v1/shop/workers`) with their till PIN; the photo follows when given.
    /// "+ דוכן חדש" from the new-worker sheet (`POST /v1/shop/branches`).
    public func createStand(name: String) async -> BranchOut? {
        guard !busy else { return nil }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count >= 2 else { return nil }
        busy = true
        defer { busy = false }
        do {
            let stand = try await api.send(API.createShopBranch(BranchIn(name: clean)))
            problem = nil
            return stand
        } catch {
            problem = APIError.from(error)
            return nil
        }
    }

    public func createWorker(
        name: String, phone: String?, branches: [UUID], pin: String, photo: Data?, googleEmail: String? = nil
    ) async -> ShopWorkerOut? {
        guard !busy else { return nil }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, PinCode.isValid(pin) else {
            problem = .invalidInput
            return nil
        }
        busy = true
        defer { busy = false }
        do {
            let worker = try await api.send(API.createShopWorker(
                WorkerCreateIn(name: clean, pin: pin, phone: phone, branchIds: branches, googleEmail: googleEmail)))
            if let photo {
                // The worker exists either way; a failed photo is set again from their screen.
                if let file = try? await api.send(API.uploadFile(photo, purpose: "worker_photo")) {
                    _ = try? await api.send(API.setStallWorkerPhoto(worker.id, WorkerPhotoIn(fileId: file.id)))
                }
            }
            problem = nil
            await loadWorkers()
            await load()
            return worker
        } catch {
            problem = APIError.from(error)
            return nil
        }
    }

    /// The employee app invite: a link to share, and an SMS when asked.
    public func invite(_ worker: UUID, phone: String?, bundle: InviteBundle, sendSms: Bool) async -> EmployeeInviteOut? {
        guard !busy else { return nil }
        busy = true
        defer { busy = false }
        do {
            let out = try await api.send(API.inviteStallWorker(
                worker, EmployeeInviteIn(bundle: bundle.rawValue, phone: phone, sendSms: sendSms)))
            invites[worker] = out
            problem = nil
            return out
        } catch {
            problem = APIError.from(error)
            return nil
        }
    }

    @discardableResult
    public func revokeInvite(_ worker: UUID) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            _ = try await api.send(API.revokeStallWorkerInvite(worker))
            invites[worker] = nil
            problem = nil
            await loadWorkers()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    public func unit(locale: String) -> String {
        employees?.thresholds.unit(locale: locale) ?? StockUnit.word(he: nil, en: nil, locale: locale)
    }
}

/// One worker today (`GET /v1/stall-ops/employees/{id}`): left of what they got, each kind with
/// its photo, the live till, today's stock history, discounts and transfers; set their photo.
@MainActor
@Observable
public final class EmployeeDetailModel {
    public let workerID: UUID
    public private(set) var detail: EmployeeDetailOut?
    public private(set) var extras = EmployeeDetailExtras()
    /// The catalog's product cards (prices, photos), for the stock tab and its value.
    public private(set) var cards: [ProductCardOut] = []
    /// Stock changes typed on the stock tab's steppers (+ adds, − below what they hold takes it
    /// off; `WorkerStockChange`); sent after a confirmation.
    public private(set) var adding: [UUID: Int] = [:]
    private var addUUID = ClientUUID.make("open")
    /// The take-back's own uuid: once it went through, a later removal is a new one (reusing it
    /// would be taken as a replay and nothing would come back).
    private var takeBackUUID = ClientUUID.make("tb")
    public private(set) var photo: PhotoSlot = PhotoSlot()
    public private(set) var busy = false
    public var problem: APIError?
    /// A refused delete, shown in "ניהול העובד/ת" (the polling load doesn't clear it).
    public var adminProblem: APIError?
    /// Why the last role change was refused (shown in the role sheet).
    public var roleProblem: APIError?
    public var notice: ControlCenterModel.Notice?

    private let api: APIClient

    public init(api: APIClient, workerID: UUID) {
        self.api = api
        self.workerID = workerID
    }

    public func load() async {
        do {
            let out = try await api.send(API.getStallEmployeeLive(workerID))
            detail = out.base
            extras = out.extra
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    public func live(every interval: Duration = .seconds(20)) async {
        while !Task.isCancelled {
            await load()
            try? await Task.sleep(for: interval)
        }
    }

    public func loadCards() async {
        if let out = try? await api.send(API.listStallControlProducts()) { cards = out }
    }

    /// Their kinds red first, then the rest of the catalog (a new product shows at once).
    public func stockRows(locale: String) -> [WorkerStockRow] {
        WorkerStock.rows(cards: cards, stock: detail?.products ?? [], locale: locale)
    }

    /// The value of what they hold: the server's when sent, else at catalog prices; nil when a
    /// held product has no known price.
    public var stockValueAgorot: Int? {
        if let v = extras.stockValueAgorot { return v }
        guard let d = detail else { return nil }
        let prices = StockValue.prices(cards)
        guard !cards.isEmpty, StockValue.priced(d.products, prices: prices) else { return nil }
        return StockValue.of(d.products, prices: prices)
    }

    /// This product's change on the stepper: positive adds, negative takes off.
    public func addingCount(_ product: UUID) -> Int { adding[product] ?? 0 }
    /// Units being added (the + side).
    public var addingTotal: Int { WorkerStockChange.additionTotal(adding) }
    /// Units being taken off (the − side), as a positive number.
    public var removingTotal: Int { WorkerStockChange.removalTotal(adding) }
    public var hasStockChanges: Bool { addingTotal > 0 || removingTotal > 0 }

    /// How many of a product the worker holds now.
    public func held(_ product: UUID) -> Int {
        detail?.products.first { $0.productId == product }?.left ?? 0
    }

    /// How many of a product the steppers can take off: everything they hold today (the total
    /// over every station; `stations/take-back` draws from each, largest holder first).
    public func removable(_ product: UUID) -> Int { held(product) }

    public func bump(_ product: UUID, by delta: Int) {
        adding = WorkerStockChange.set(adding, product: product, to: (adding[product] ?? 0) + delta, held: removable(product))
    }

    public func clearAdding() { adding = [:] }

    /// "+ הוסף מלאי" / "אישור והורדה" from the steppers. What goes down is sent first and on its
    /// own (`stations/take-back` with the quantity and `removedNote`; never fails for a closed
    /// day), then what goes up as `received` (pushed to the employee, who confirms; refused on a
    /// closed day with `stand-day-closed`, the removals stay done). Both idempotent by client uuid.
    @discardableResult
    public func sendAdding(removedNote: String? = nil) async -> Bool {
        guard !busy else { return false }
        guard let d = detail, hasStockChanges else { return false }
        busy = true
        defer { busy = false }
        let order = cards.map(\.productId) + d.products.map(\.productId)
        let adds = WorkerStockChange.additionLines(adding, order: order)
        let removes = WorkerStockChange.takeBackLines(adding, order: order)
        do {
            if !removes.isEmpty {
                _ = try await api.send(API.takeBackStationStock(TakeBackIn(
                    clientUuid: takeBackUUID, workerId: workerID, lines: removes, note: removedNote)))
                takeBackUUID = ClientUUID.make("tb")
                // Done: only the additions stay on the steppers.
                adding = adding.filter { $0.value > 0 }
            }
            if !adds.isEmpty {
                // Without a stand on the card the server picks the worker's own (like the web);
                // never skipped while the screen says "added".
                _ = try await api.send(API.issueStationStock(IssueIn(
                    clientUuid: addUUID, workerId: workerID, branchId: d.branchId, kind: .received, lines: adds)))
            }
            adding = [:]
            addUUID = ClientUUID.make("open")
            notice = adds.isEmpty ? .stockRemoved(d.name) : .stockAdded
            problem = nil
            await load()
            return true
        } catch {
            let failure = APIError.from(error)
            await load()  // what did go through (the removals) shows at once
            problem = failure
            return false
        }
    }

    /// The worker's photo: `POST /v1/files` (purpose `worker_photo`), then
    /// `PUT /v1/stall-ops/workers/{id}/photo`. Online only; the slot shows progress and failure.
    @discardableResult
    public func setPhoto(_ jpeg: Data) async -> Bool {
        photo.jpeg = jpeg
        photo.state = .uploading
        do {
            let file = try await api.send(API.uploadFile(jpeg, purpose: "worker_photo"))
            photo.state = .done(file.id)
            _ = try await api.send(API.setStallWorkerPhoto(workerID, WorkerPhotoIn(fileId: file.id)))
            problem = nil
            await load()
            return true
        } catch {
            let failure = APIError.from(error)
            photo.state = .failed(failure)
            problem = failure
            return false
        }
    }

    public func retryPhoto() async {
        guard let jpeg = photo.jpeg else { return }
        await setPhoto(jpeg)
    }

    /// The business's open stands, for "החלף דוכן" (the worker's current ones stay listed).
    public private(set) var stands: [BranchOut] = []

    public func loadStands() async {
        guard let list = try? await api.send(API.listShopBranches()) else { return }
        let current = Set(detail?.branchIds ?? [])
        stands = list.filter { $0.active != false || current.contains($0.id) }
    }

    /// The worker's Gmail for "Continue with Google" (`PUT /v1/stall-ops/workers/{id}/google`);
    /// empty removes it.
    @discardableResult
    public func setGoogle(_ email: String) async -> Bool {
        guard !busy else { return false }
        let clean = email.trimmingCharacters(in: .whitespacesAndNewlines)
        busy = true
        defer { busy = false }
        do {
            _ = try await api.send(API.setStallWorkerGoogle(workerID, WorkerGoogleIn(email: clean.isEmpty ? nil : clean)))
            notice = clean.isEmpty ? .gmailRemoved : .gmailSaved
            problem = nil
            await load()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// "תפקיד": `PUT /v1/stall-ops/workers/{id}/role`; the branch scope follows the role on the
    /// server (a shift or stand manager: the worker's stands).
    @discardableResult
    public func setRole(_ bundle: InviteBundle) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            _ = try await api.send(API.setStallWorkerRole(workerID, WorkerRoleIn(bundle: bundle)))
            notice = .roleChanged
            roleProblem = nil
            await load()
            return true
        } catch {
            // Kept apart from `problem`, which the live refresh clears every 20 seconds.
            roleProblem = APIError.from(error)
            return false
        }
    }

    /// "החלף דוכן": `PUT /v1/stall-ops/workers/{id}/stand` (409 `worker-on-shift` while they
    /// have an open shift at a stand they'd leave).
    @discardableResult
    public func setStands(_ ids: [UUID]) async -> Bool {
        guard !busy else { return false }
        guard !ids.isEmpty else { return false }
        busy = true
        defer { busy = false }
        do {
            _ = try await api.send(API.setStallWorkerStand(workerID, WorkerStandIn(branchIds: ids)))
            notice = .standChanged
            problem = nil
            await load()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// "מחיקת עובד/ת": `DELETE /v1/stall-ops/workers/{id}` (409 `worker-on-shift`,
    /// `worker-is-owner`, `role-self`). The screen pops back to the list on success.
    /// What a refused delete still needs, offered as one tap: closing a forgotten shift
    /// (`worker-on-shift`) or taking the stock back (`worker-holds-stock`).
    public enum DeleteFix: String, Sendable, Hashable {
        case closeShift = "worker-on-shift"
        case takeBack = "worker-holds-stock"
    }

    /// The fix the last refused delete offers (nil after any other answer).
    public var deleteFix: DeleteFix?
    private var deleteFixes: Set<DeleteFix> = []

    /// "מחיקת עובד/ת": `DELETE /v1/stall-ops/workers/{id}`, with the fixes accepted so far.
    public func deleteWorker(adding fix: DeleteFix? = nil) async -> WorkerDeleteOut? {
        guard !busy else { return nil }
        busy = true
        defer { busy = false }
        adminProblem = nil
        deleteFix = nil
        if let fix { deleteFixes.insert(fix) } else { deleteFixes = [] }
        do {
            return try await api.send(API.deleteStallWorker(
                workerID,
                closeShift: deleteFixes.contains(.closeShift),
                takeBack: deleteFixes.contains(.takeBack)))
        } catch {
            let problem = APIError.from(error)
            if let key = problem.problem?.key, let next = DeleteFix(rawValue: key) {
                deleteFix = next
            } else {
                adminProblem = problem
            }
            return nil
        }
    }

    @discardableResult
    public func reviewDiscount(_ discount: EmployeeDiscountOut) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            _ = try await api.send(API.reviewStallDiscount(discount.id))
            notice = .discountReviewed
            await load()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    @discardableResult
    public func cancel(_ transfer: StandTransferOut) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            _ = try await api.send(API.cancelStallTransfer(transfer.id))
            notice = .transferCancelled
            await load()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}

/// פתיחת יום and "+ הוסף מלאי" (`POST /v1/stall-ops/stations/issue`): the worker, the stand, a
/// quantity per product with its photo and the running total. A worker whose day is already
/// open gets `received` (more stock) instead of `issued`, like the web's `OpenDay.tsx`.
@MainActor
@Observable
public final class StockIssueModel {
    public private(set) var products: [ProductCardOut] = []
    public private(set) var workers: [ShopWorkerOut] = []
    public private(set) var branches: [BranchOut] = []
    public private(set) var employees: EmployeesOut?
    public private(set) var busy = false
    public private(set) var loading = false
    public var problem: APIError?
    public var worker: UUID?
    public var branch: UUID?
    public var quantities: [UUID: Int] = [:]
    /// The last stock that went out: (worker's name, total).
    public private(set) var done: (name: String, total: Int, kind: IssueKind)?
    /// Fixed worker and stand ("+ הוסף מלאי" from a worker's screen).
    public let fixed: Bool

    private let api: APIClient
    private var clientUUID = KeptUUID("open")

    /// The day opening: pick a worker and a stand (both may be preset from a link).
    public init(api: APIClient, worker: UUID? = nil, branch: UUID? = nil) {
        self.api = api
        self.worker = worker
        self.branch = branch
        self.fixed = false
    }

    /// "+ הוסף מלאי" for one worker at their stand.
    public init(api: APIClient, addingFor worker: UUID, branch: UUID?) {
        self.api = api
        self.worker = worker
        self.branch = branch
        self.fixed = true
    }

    public func load() async {
        loading = true
        defer { loading = false }
        do {
            async let cards = api.send(API.listStallControlProducts())
            async let list = api.send(API.listStallEmployees())
            products = try await cards
            employees = try await list
            if !fixed {
                async let people = api.send(API.listShopWorkers())
                async let stands = api.send(API.listShopBranches())
                workers = try await people.filter(\.active)
                branches = try await stands.filter { $0.active != false }
            }
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    public var chosenWorker: ShopWorkerOut? { workers.first { $0.id == worker } }

    /// A stand the day can open at, with who already works it today.
    public struct Stand: Sendable, Hashable, Identifiable {
        public let id: UUID
        public let name: String
        public let takenBy: [String]
    }

    /// The worker's own stands (all of them when the worker has none set), without those another
    /// worker works today; when that leaves nothing the taken ones come back with their names.
    /// The stand a link asked for is always there. Mirrors the web's `openDayStands`.
    public var workerStands: [Stand] {
        var others: [UUID: [String]] = [:]
        var mine: Set<UUID> = []
        for row in employees?.rows ?? [] {
            if row.workerId == worker {
                mine.insert(row.branchId)
            } else if row.supplied > 0 {
                others[row.branchId, default: []].append(row.name)
            }
        }
        let own = branches.filter { (chosenWorker?.branchIds ?? []).contains($0.id) }
        let candidates = own.isEmpty ? branches : own
        let free = candidates.filter { mine.contains($0.id) || others[$0.id] == nil }
        var list = free.isEmpty ? candidates : free
        if let branch, !list.contains(where: { $0.id == branch }), let linked = branches.first(where: { $0.id == branch }) {
            list.append(linked)
        }
        return list.map { b in
            Stand(id: b.id, name: b.name, takenBy: mine.contains(b.id) ? [] : (others[b.id] ?? []).filter { !$0.isEmpty })
        }
    }

    /// Why the stock can't go out yet (the line above the button); nil when it can.
    public enum Missing: Sendable, Hashable { case worker, stand, quantity, reopening }
    public var missing: Missing? {
        if busy { return nil }
        if worker == nil { return .worker }
        if stand == nil { return .stand }
        if total == 0 { return .quantity }
        return locked && !DayLockPlan.canReopenAll(locks) ? .reopening : nil
    }

    // MARK: buckets and cartons

    /// "המר לדליים / קרטונים": how many units come in one, set once on the product (nil: single
    /// units again). What is sent stays units.
    public func setPack(_ product: UUID, _ pack: PackLogic.Pack?) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        var patch = ShopProductPatch()
        patch.setPack(pack)
        do {
            _ = try await api.send(API.patchShopProduct(product, patch))
            products = (try? await api.send(API.listStallControlProducts())) ?? products
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// The stand to use: the chosen one, else the worker's only stand.
    public var stand: UUID? {
        if let branch { return branch }
        let mine = workerStands
        return mine.count == 1 ? mine.first?.id : nil
    }

    /// The worker already has stock today: what is sent is an addition (`received`).
    public var opened: Bool {
        fixed || (employees?.rows ?? []).contains { $0.workerId == worker }
    }

    public var kind: IssueKind { opened && !startsNewDay ? .received : .issued }
    public var total: Int { OpeningStock.total(quantities) }

    public func unit(locale: String) -> String {
        employees?.thresholds.unit(locale: locale) ?? StockUnit.word(he: nil, en: nil, locale: locale)
    }

    public func quantity(_ product: UUID) -> Int { quantities[product] ?? 0 }

    public func set(_ product: UUID, _ value: Int) {
        quantities[product] = max(0, min(value, 999))
    }

    /// The last order ("כמו פעם שעברה") for the chosen worker and stand, nil until asked.
    public private(set) var lastIssue: LastIssueOut?

    /// Reads the last order for the chosen worker and stand (nothing sent).
    public func loadLastIssue() async {
        guard let worker, let stand else { lastIssue = nil; return }
        let out = try? await api.send(API.getLastIssue(worker: worker, branch: stand))
        if worker == self.worker, stand == self.stand { lastIssue = out }
    }

    /// Fills the grid with the last order (products still on the grid only); editable after.
    public func repeatLastIssue() {
        guard let lastIssue else { return }
        quantities = PackLogic.repeatLast(lastIssue.lines, products: Set(products.map(\.productId)))
    }

    public func pick(worker id: UUID?) {
        worker = id
        branch = nil
    }

    public var canSubmit: Bool { worker != nil && stand != nil && total > 0 && !busy && !locked }

    // MARK: a day already closed (`GET /v1/stall-ops/day-lock`)

    /// Today's locks for the chosen worker at the chosen stand (nil before asking).
    public private(set) var lock: DayLockStatusOut?
    /// The live locks for the current choice (a stale answer for another choice counts as none).
    public var locks: [DayLockOut] {
        guard let lock, lock.closed, lock.workerId == worker, lock.branchId == stand else { return [] }
        return lock.locks
    }
    public var startsNewDay: Bool { locks.contains { $0.closedBy == .dayEnd } }
    public var locked: Bool { !locks.isEmpty && !startsNewDay }
    /// "פתח את היום מחדש ושלח" can run: every lock is the viewer's to reopen and there's stock.
    public var canReopenAndSend: Bool {
        locked && DayLockPlan.canReopenAll(locks) && worker != nil && stand != nil && total > 0 && !busy
    }

    /// Asks whether today is closed for the chosen worker at the chosen stand (on each choice).
    public func loadLock() async {
        guard let worker, let stand else {
            lock = nil
            return
        }
        let out = try? await api.send(API.getDayLock(worker: worker, branch: stand))
        if worker == self.worker, stand == self.stand { lock = out }
    }

    /// Reopens exactly the closes the server listed (End of Day, the stand, the worker's own;
    /// audited, with `reason`), then sends the stock for today. Stops at the first refusal.
    @discardableResult
    public func reopenAndSend(workerName: String = "", reason: String) async -> StationOut? {
        guard !busy else { return nil }
        guard canReopenAndSend else { return nil }
        busy = true
        do {
            for step in DayLockPlan.steps(locks) {
                switch step.closedBy {
                case .dayEnd: _ = try await api.send(API.reopenDayEnd(step.id, DayReopenIn(reason: reason)))
                case .stand, .station: _ = try await api.send(API.reopenClose(step.id, ReopenIn(reason: reason)))
                }
            }
        } catch {
            busy = false
            problem = APIError.from(error)
            await loadLock()
            return nil
        }
        // A worker whose day was opened before the close gets more stock, not a second opening.
        employees = (try? await api.send(API.listStallEmployees())) ?? employees
        lock = nil
        busy = false
        return await submit(workerName: workerName)
    }

    /// Sends the stock; the employee is pushed and confirms "קיבלתי" on their phone.
    @discardableResult
    public func submit(workerName: String = "") async -> StationOut? {
        guard !busy, let worker, let stand = stand, total > 0, !locked else { return nil }
        busy = true
        defer { busy = false }
        let kind = self.kind
        let total = self.total
        let body = IssueIn(
            clientUuid: clientUUID.uuid(for: [worker.uuidString, stand.uuidString]),
            workerId: worker, branchId: stand, kind: kind,
            lines: OpeningStock.lines(quantities, order: products.map(\.productId)),
            startNewDay: startsNewDay)
        do {
            let out = try await api.send(API.issueStationStock(body))
            done = (workerName.isEmpty ? out.workerName : workerName, total, kind)
            quantities = [:]
            clientUUID.renew()
            problem = nil
            // A failed refresh keeps the list: nil would make the next send look like the
            // worker's first ("issued" twice instead of "received").
            employees = (try? await api.send(API.listStallEmployees())) ?? employees
            lock = nil
            return out
        } catch {
            problem = APIError.from(error)
            // A 409 `stand-day-closed` (closed meanwhile): the notice and the reopen button show.
            await loadLock()
            return nil
        }
    }

    public func dismissDone() { done = nil }
}

/// The employee's side (`/v1/station/receipt`): "היום קיבלת 34 זרים" with photos and
/// quantities and "קיבלתי את המלאי"; transfers on their way with "הגיע – קיבלתי" / "לא הגיע".
@MainActor
@Observable
public final class StationReceiptModel {
    public private(set) var receipt: StationReceiptOut?
    public private(set) var busy = false
    public var problem: APIError?
    public var notice: Notice?

    public enum Notice: Sendable, Hashable { case confirmed, accepted, declined }

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load(branch: UUID? = nil) async {
        do {
            receipt = try await api.send(API.getMyReceipt(branch: branch))
            problem = nil
        } catch {
            let failure = APIError.from(error)
            // Quietly nothing for a business without the control center (404 / 403).
            if case .problem(let p) = failure, p.status == 404 || p.status == 403 {
                receipt = nil
            } else {
                problem = failure
            }
        }
    }

    /// Something to show: the day's receipt, stock to confirm, or a transfer on its way.
    public var hasContent: Bool {
        guard let r = receipt else { return false }
        return r.total > 0 || !r.incoming.isEmpty
    }

    /// "קיבלתי את המלאי" (`received_confirmed_at`, audited).
    @discardableResult
    public func confirm() async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            receipt = try await api.send(API.confirmMyReceipt(branch: receipt?.branchId))
            notice = .confirmed
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// "הגיע – קיבלתי": the stock moves now (`transfer_out` there, `transfer_in` here).
    @discardableResult
    public func accept(_ transfer: StandTransferOut) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            receipt = try await api.send(API.acceptStandTransfer(transfer.id, branch: receipt?.branchId))
            notice = .accepted
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// "לא הגיע": nothing moves; the manager sees it.
    @discardableResult
    public func decline(_ transfer: StandTransferOut) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            receipt = try await api.send(API.declineStandTransfer(transfer.id, branch: receipt?.branchId))
            notice = .declined
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}

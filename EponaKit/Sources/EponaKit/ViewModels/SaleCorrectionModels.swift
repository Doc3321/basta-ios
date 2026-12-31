import Foundation
import Observation

// Correcting recorded sales (the web's `EmployeeSales.tsx`, `SaleDraftFields.tsx`,
// `SaleRequests.tsx`, `stall-ops/MySales.tsx`): the manager's day of an employee's sales with
// "ערוך מכירה" / "ביטול מכירה", the queue of the employees' requests, and the employee's own
// sales with "דווח על טעות". Every write keeps one `client_uuid` for its retries.

/// The fields of a correction, shared by the manager's sheet and the employee's report: each
/// line's quantity and price, "החלפת מוצר", another product sold, the method, a lower amount and
/// the reason (`SaleEditLogic` does the arithmetic).
@MainActor
@Observable
public final class SaleDraftEditor {
    public let sale: ManagedSaleOut
    public let products: [SaleProductOut]
    public var draft: SaleDraft
    /// What is typed in each price field (key: the line number, or an added product's key), so a
    /// half-typed "12." stays as typed.
    public private(set) var priceTexts: [String: String] = [:]

    public init(sale: ManagedSaleOut, products: [SaleProductOut]) {
        self.sale = sale
        self.products = products
        draft = SaleEditLogic.draft(from: sale)
    }

    public var saleMethod: PayMethod { sale.payMethod ?? .cash }
    /// cash / Bit / PayBox, plus card only for a sale already recorded by card.
    public var methods: [PayMethod] { SaleEditLogic.methods(for: saleMethod) }
    public var total: Int { SaleEditLogic.total(draft) }
    public var problem: SaleDraftProblem? {
        let found = SaleEditLogic.problem(draft, saleMethod: saleMethod)
        return found != .empty && unreadablePrice ? .price : found
    }

    /// A price field left empty or not a number: the last readable price is not what's on the
    /// screen, so it must not be saved. A half-typed "12." still reads as 12.
    private var unreadablePrice: Bool {
        func bad(_ key: String) -> Bool {
            guard var text = priceTexts[key]?.trimmingCharacters(in: .whitespaces) else { return false }
            if text.count > 1, text.hasSuffix(".") || text.hasSuffix(",") { text.removeLast() }
            return SaleEditLogic.priceAgorot(text) == nil
        }
        return draft.lines.contains { $0.quantity > 0 && bad(String($0.line)) }
            || draft.added.contains { $0.quantity > 0 && bad($0.key) }
    }

    /// The added product that swaps a recorded line, if any.
    public func swapped(_ line: Int) -> SaleDraftAdded? { draft.added.first { $0.replaces == line } }
    /// Products added on their own (not swaps).
    public var extras: [SaleDraftAdded] { draft.added.filter { $0.replaces == nil } }
    /// What a recorded line may be swapped to (not its own product).
    public func swapChoices(_ line: SaleDraftLine) -> [SaleProductOut] {
        products.filter { $0.id != line.original.productId }
    }

    public func setQuantity(line: Int, _ quantity: Int) {
        guard let i = draft.lines.firstIndex(where: { $0.line == line }) else { return }
        draft.lines[i].quantity = max(quantity, 0)
    }

    public func setQuantity(added key: String, _ quantity: Int) {
        guard let i = draft.added.firstIndex(where: { $0.key == key }) else { return }
        draft.added[i].quantity = max(quantity, 0)
    }

    public func priceText(line: SaleDraftLine) -> String {
        priceTexts[String(line.line)] ?? SaleEditLogic.shekelsText(line.price)
    }

    public func priceText(added: SaleDraftAdded) -> String {
        priceTexts[added.key] ?? SaleEditLogic.shekelsText(added.price)
    }

    /// A typed price: kept as typed, applied once it reads as shekels.
    public func setPrice(line: Int, text: String) {
        priceTexts[String(line)] = text
        guard let agorot = SaleEditLogic.priceAgorot(text),
              let i = draft.lines.firstIndex(where: { $0.line == line }) else { return }
        draft.lines[i].price = agorot
    }

    public func setPrice(added key: String, text: String) {
        priceTexts[key] = text
        guard let agorot = SaleEditLogic.priceAgorot(text),
              let i = draft.added.firstIndex(where: { $0.key == key }) else { return }
        draft.added[i].price = agorot
    }

    public func swap(line: Int, to product: SaleProductOut) {
        draft = SaleEditLogic.swap(draft, line: line, product: product, key: ClientUUID.make("swap"))
    }

    public func unswap(line: Int) {
        draft = SaleEditLogic.unswap(draft, line: line)
    }

    public func add(_ product: SaleProductOut) {
        draft = SaleEditLogic.add(draft, product: product, key: ClientUUID.make("add"))
    }

    /// A one-tap reason (its words from the screen).
    public func pick(reason text: String, quick: [String]) {
        draft.reason = SaleEditLogic.pickReason(draft.reason, text: text, quick: quick)
    }
}

/// מכירות: one day's recorded sales of an employee (`GET /v1/stall-ops/sales`), cancelled ones
/// included, each with its check and corrections.
@MainActor
@Observable
public final class EmployeeSalesModel {
    public let workerID: UUID
    /// nil: today (the API's business day).
    public var day: LocalDate?
    public private(set) var data: ManagedSalesOut?
    public var problem: APIError?
    /// The last correction, for a short banner.
    public var notice: Notice?

    public enum Notice: Sendable, Hashable { case saved, cancelled }

    private let api: APIClient

    public init(api: APIClient, workerID: UUID) {
        self.api = api
        self.workerID = workerID
    }

    public func load() async {
        let asked = day
        do {
            let out = try await api.send(API.listManagedSales(worker: workerID, day: asked))
            // Another day was picked meanwhile: its own answer is on the way.
            guard asked == day else { return }
            data = out
            problem = nil
        } catch {
            guard asked == day else { return }
            problem = APIError.from(error)
        }
    }
}

/// "ערוך מכירה" (`ops:manage`): the draft and the save, with one `client_uuid` for its retries.
@MainActor
@Observable
public final class SaleEditModel {
    public let editor: SaleDraftEditor
    public private(set) var busy = false
    public var problem: APIError?
    public private(set) var saved: ManagedSaleOut?

    private let api: APIClient
    public let clientUUID: String

    public init(api: APIClient, sale: ManagedSaleOut, products: [SaleProductOut], clientUUID: String = ClientUUID.make("sale-edit")) {
        self.api = api
        editor = SaleDraftEditor(sale: sale, products: products)
        self.clientUUID = clientUUID
    }

    public var canSave: Bool { !busy && editor.problem == nil }
    /// 409 `sale-day-locked`: the day was closed meanwhile (reopen it first).
    public var dayLocked: Bool { problem?.problem?.key == "sale-day-locked" }

    @discardableResult
    public func save() async -> Bool {
        guard !busy else { return false }
        guard canSave else { return false }
        busy = true
        defer { busy = false }
        do {
            saved = try await api.send(API.editManagedSale(editor.sale.id, SaleEditLogic.editBody(editor.draft, clientUUID: clientUUID)))
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}

/// "ביטול מכירה" (`ops:manage`): a reason, then the till's own void (never a refund).
@MainActor
@Observable
public final class SaleCancelModel {
    public let sale: ManagedSaleOut
    public var reason = ""
    public private(set) var busy = false
    public var problem: APIError?

    private let api: APIClient
    public let clientUUID: String

    public init(api: APIClient, sale: ManagedSaleOut, clientUUID: String = ClientUUID.make("sale-cancel")) {
        self.api = api
        self.sale = sale
        self.clientUUID = clientUUID
    }

    private var trimmed: String { reason.trimmingCharacters(in: .whitespacesAndNewlines) }
    public var ready: Bool { !busy && trimmed.count >= SaleEditLogic.minReason }
    public var dayLocked: Bool { problem?.problem?.key == "sale-day-locked" }

    public func pick(reason text: String, quick: [String]) {
        reason = SaleEditLogic.pickReason(reason, text: text, quick: quick)
    }

    @discardableResult
    public func confirm() async -> Bool {
        guard !busy else { return false }
        guard ready else { return false }
        busy = true
        defer { busy = false }
        do {
            _ = try await api.send(API.cancelManagedSale(sale.id, SaleCancelIn(clientUuid: clientUUID, reason: String(trimmed.prefix(SaleEditLogic.maxReason)))))
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}

/// "בקשות לתיקון מכירה" (`ops:manage`, the web's `/ops/sale-corrections`): the employees'
/// reports by status; "אשר תיקון" applies one, "דחה בקשה" leaves the sale as it is.
@MainActor
@Observable
public final class SaleCorrectionRequestsModel {
    public var status: StallReviewStatus = .pending
    public private(set) var requests: [SaleCorrectionRequestOut]?
    public private(set) var pendingCount = 0
    public var problem: APIError?
    public var notes: [UUID: String] = [:]
    public private(set) var deciding: UUID?
    public private(set) var rowProblems: [UUID: APIError] = [:]
    public var decided: Bool?

    private let api: APIClient

    public init(api: APIClient) {
        self.api = api
    }

    public func load() async {
        let asked = status
        do {
            let list = try await api.send(API.listSaleCorrectionRequests(status: asked))
            if asked == .pending { pendingCount = list.count }
            guard asked == status else { return }
            requests = list
            problem = nil
        } catch {
            guard asked == status else { return }
            problem = APIError.from(error)
        }
    }

    public func loadPendingCount() async {
        if let list = try? await api.send(API.listSaleCorrectionRequests(status: .pending)) { pendingCount = list.count }
    }

    @discardableResult
    public func decide(_ request: SaleCorrectionRequestOut, approve: Bool) async -> Bool {
        guard deciding == nil else { return false }
        deciding = request.id
        defer { deciding = nil }
        let note = (notes[request.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            _ = try await api.send(API.decideSaleCorrectionRequest(request.id, SaleRequestDecisionIn(
                approve: approve, note: note.isEmpty ? nil : String(note.prefix(300)))))
            rowProblems[request.id] = nil
            notes[request.id] = nil
            decided = approve
            await load()
            if status != .pending { await loadPendingCount() }
            return true
        } catch {
            let problem = APIError.from(error)
            rowProblems[request.id] = problem
            if problem.problem?.key == "sale-request-decided" { await load() }
            return false
        }
    }
}

/// המכירות שלי (the employee, `GET /v1/station/sales`): today's sales, the ones to report first
/// in the banner's count.
@MainActor
@Observable
public final class MySalesModel {
    public private(set) var data: ManagedSalesOut?
    public var problem: APIError?
    /// "הבקשה נשלחה למנהל" / "האישור נשלח לבדיקה".
    public var notice: Notice?

    public enum Notice: Sendable, Hashable { case sent, photoSent }

    private let api: APIClient

    public init(api: APIClient) {
        self.api = api
    }

    /// Sales the employee must report (no payment photo, or a fault on the receipt).
    public var owed: Int { SaleRowLogic.owed(data?.sales ?? []) }

    public func load() async {
        do {
            data = try await api.send(API.listMySales())
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }
}

/// "דווח על טעות" on one of my sales: the details (or "recorded twice" = cancel), why, an
/// optional photo; sent as a request of kind `sale_edit` (`POST /v1/station/tickets`), which
/// creates the correction request for a manager. Nothing changes until a manager approves.
@MainActor
@Observable
public final class SaleReportModel {
    public let editor: SaleDraftEditor
    /// "המכירה נרשמה פעמיים" (or never happened): ask to cancel it.
    public var cancel = false
    /// Why, when asking to cancel (the edit's reason is the draft's).
    public var reason = ""
    public private(set) var photoID: UUID?
    public private(set) var uploading = false
    public private(set) var busy = false
    public var problem: APIError?
    public private(set) var opened: TicketDetailOut?

    private let api: APIClient
    public let clientUUID: String

    public init(api: APIClient, sale: ManagedSaleOut, products: [SaleProductOut], clientUUID: String = ClientUUID.make("salefix")) {
        self.api = api
        editor = SaleDraftEditor(sale: sale, products: products)
        self.clientUUID = clientUUID
    }

    private var why: String {
        (cancel ? reason : editor.draft.reason).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var ready: Bool {
        guard !busy, !uploading else { return false }
        return cancel ? why.count >= SaleEditLogic.minReason : editor.problem == nil
    }

    /// The photo (`stall_photo`) goes up when taken; the request waits for it.
    public func attach(_ jpeg: Data) async {
        uploading = true
        defer { uploading = false }
        do {
            photoID = try await api.send(API.uploadFile(jpeg, purpose: "stall_photo")).id
            problem = nil
        } catch {
            photoID = nil
            problem = APIError.from(error)
        }
    }

    public func removePhoto() { photoID = nil }

    @discardableResult
    public func send() async -> Bool {
        guard !busy else { return false }
        guard ready else { return false }
        busy = true
        defer { busy = false }
        let sale = SaleEditLogic.ticketSale(editor.draft, saleID: editor.sale.id, cancel: cancel)
        do {
            opened = try await api.send(API.openTicket(TicketIn(
                clientUuid: clientUUID, kind: .saleEdit, title: "", body: String(why.prefix(SaleEditLogic.maxReason)),
                priority: .normal, photoId: photoID, sale: sale)))
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}

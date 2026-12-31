import Foundation
import Observation

extension APIError {
    /// A form the screen refused before sending (copy: `problem.validation`).
    static var invalidInput: APIError {
        .problem(Problem(type: "urn:epona:problem:validation", title: "", status: 422))
    }
}

/// The workers' menu editor (`/v1/shop/menu`, `/v1/shop/combos`): sections in order, every tile
/// in its section and place (each move saves at once), a tile's text, colour, price, sold out
/// and shown switches, combinations (their price is the owner's alone) and what they sold.
@MainActor
@Observable
public final class MenuEditorModel {
    public private(set) var menu: MenuOut?
    public private(set) var columns: [MenuColumn] = []
    public private(set) var combos: [ComboOut] = []
    public private(set) var report: ComboReportOut?
    public private(set) var branches: [BranchOut] = []
    public private(set) var workers: [ShopWorkerOut] = []
    public private(set) var busy = false
    public private(set) var saved = 0
    public var problem: APIError?

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        do {
            let out = try await api.send(API.getShopMenu())
            apply(out)
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
        if let list = try? await api.send(API.listShopCombos()) { combos = list }
        if branches.isEmpty, let list = try? await api.send(API.listShopBranches()) { branches = list }
    }

    private func apply(_ out: MenuOut) {
        menu = out
        columns = MenuLayoutLogic.columns(out)
    }

    public var sections: [MenuSectionOut] {
        (menu?.sections ?? []).sorted { ($0.position, $0.id.uuidString) < ($1.position, $1.id.uuidString) }
    }

    public var productTiles: [MenuTileOut] {
        (menu?.tiles ?? []).filter { $0.type == .product }.sorted { $0.nameHe < $1.nameHe }
    }

    public func tile(_ ref: MenuTileRef) -> MenuTileOut? {
        menu?.tiles.first { $0.id == ref.id && $0.type == ref.type }
    }

    public func section(_ id: UUID?) -> MenuSectionOut? {
        guard let id else { return nil }
        return menu?.sections.first { $0.id == id }
    }

    public func combo(_ id: UUID) -> ComboOut? { combos.first { $0.id == id } }

    // MARK: layout (each move is saved at once, rolled back if the API refuses)

    public func moveTile(_ ref: MenuTileRef, by delta: Int) async {
        await saveLayout(MenuLayoutLogic.move(columns, ref, by: delta))
    }

    public func moveTile(_ ref: MenuTileRef, to section: UUID?) async {
        await saveLayout(MenuLayoutLogic.move(columns, ref, to: section))
    }

    /// A column's new order (drag to reorder in the list's edit mode).
    public func reorder(_ section: UUID?, _ refs: [MenuTileRef]) async {
        var next = columns
        guard let i = next.firstIndex(where: { $0.sectionId == section }), Set(next[i].refs) == Set(refs) else { return }
        next[i].refs = refs
        await saveLayout(next)
    }

    public func moveSection(_ id: UUID, by delta: Int) async {
        await saveLayout(MenuLayoutLogic.moveSection(columns, id, by: delta))
    }

    private func saveLayout(_ next: [MenuColumn]) async {
        guard next != columns, !busy else { return }
        let before = columns
        columns = next
        busy = true
        defer { busy = false }
        do {
            apply(try await api.send(API.saveMenuLayout(MenuLayoutLogic.body(next))))
            saved += 1
        } catch {
            columns = before
            problem = APIError.from(error)
        }
    }

    // MARK: sections

    @discardableResult
    public func saveSection(_ id: UUID?, nameHe: String, nameEn: String, color: MenuColor?) async -> Bool {
        let he = nameHe.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !he.isEmpty else {
            problem = .invalidInput
            return false
        }
        let body = MenuSectionIn(nameHe: he, nameEn: nameEn.trimmingCharacters(in: .whitespacesAndNewlines), color: color?.rawValue)
        return await write {
            if let id {
                _ = try await self.api.send(API.updateMenuSection(id, body))
            } else {
                _ = try await self.api.send(API.createMenuSection(body))
            }
        }
    }

    /// Its tiles move to "no section"; they aren't deleted.
    @discardableResult
    public func deleteSection(_ id: UUID) async -> Bool {
        await write { _ = try await self.api.send(API.deleteMenuSection(id)) }
    }

    // MARK: tiles

    @discardableResult
    public func saveTile(_ id: UUID, _ body: MenuTileIn) async -> Bool {
        guard !body.nameHe.trimmingCharacters(in: .whitespaces).isEmpty, body.priceAgorot >= 0 else {
            problem = .invalidInput
            return false
        }
        return await write { _ = try await self.api.send(API.updateMenuTile(id, body)) }
    }

    /// The quick switch on a tile's row.
    public func setSoldOut(_ tile: MenuTileOut, _ on: Bool) async {
        var body = MenuTileIn(tile: tile)
        body.soldOut = on
        await saveTile(tile.id, body)
    }

    // MARK: combinations (owner only; the API answers 403 otherwise)

    @discardableResult
    public func saveCombo(_ id: UUID?, _ body: ComboIn) async -> Bool {
        let parts = body.components.filter { $0.quantity > 0 }
        guard !body.nameHe.trimmingCharacters(in: .whitespaces).isEmpty, !parts.isEmpty, body.priceAgorot > 0 else {
            problem = .invalidInput
            return false
        }
        var clean = body
        clean.components = parts
        return await write {
            if let id {
                _ = try await self.api.send(API.updateShopCombo(id, clean))
            } else {
                _ = try await self.api.send(API.createShopCombo(clean))
            }
        }
    }

    @discardableResult
    public func archiveCombo(_ id: UUID) async -> Bool {
        await write { _ = try await self.api.send(API.archiveShopCombo(id)) }
    }

    /// Runs a write, then reloads the menu and combinations.
    private func write(_ body: @MainActor () async throws -> Void) async -> Bool {
        busy = true
        defer { busy = false }
        do {
            try await body()
            problem = nil
            saved += 1
        } catch {
            problem = APIError.from(error)
            return false
        }
        await load()
        return true
    }

    // MARK: report and preview

    public func loadReport() async {
        do { report = try await api.send(API.getComboReport()) } catch { problem = APIError.from(error) }
    }

    public func loadWorkers() async {
        if let list = try? await api.send(API.listShopWorkers()) {
            workers = list.filter(\.active).sorted { $0.name < $1.name }
        }
    }
}

/// A manager's read-only look at the till as one worker sees it (`?preview_worker=`).
@MainActor
@Observable
public final class MenuPreviewModel {
    public let worker: ShopWorkerOut
    public private(set) var catalog: PosCatalogOut?
    public var problem: APIError?
    private let api: APIClient

    public init(api: APIClient, worker: ShopWorkerOut) {
        self.api = api
        self.worker = worker
    }

    public func load() async {
        do {
            catalog = try await api.send(API.previewPosCatalog(worker: worker.id))
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    public func sections(locale: AppLocale) -> [PosTileSection] {
        guard let catalog else { return [] }
        return MenuArrange.arrange(catalog, locale: locale.rawValue)
    }
}

/// An owner's read-only look at one worker's station screens (`?preview_worker=` on the
/// station GETs): their stock today, supply requests, performance and wallet.
@MainActor
@Observable
public final class StationPreviewModel {
    public let worker: ShopWorkerOut
    public private(set) var station: StationOut?
    public private(set) var requests: [SupplyRequestOut] = []
    public private(set) var performance: PerformanceOut?
    public private(set) var wallet: WalletOut?
    public var problem: APIError?
    private let api: APIClient

    public init(api: APIClient, worker: ShopWorkerOut) {
        self.api = api
        self.worker = worker
    }

    public func load() async {
        do {
            station = try await api.send(API.previewStation(worker: worker.id))
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
        requests = (try? await api.send(API.previewSupplyRequests(worker: worker.id))) ?? []
        performance = try? await api.send(API.previewPerformance(worker: worker.id))
        wallet = try? await api.send(API.previewWallet(worker: worker.id))
    }
}

/// "מה להביא ולאן": the day's plan per product and stand, one tap per move between stands, and
/// the supplier orders to send (WhatsApp / share).
@MainActor
@Observable
public final class SupplyOrderModel {
    public private(set) var plan: SupplyOrderPlanOut?
    public private(set) var moved: Set<String> = []
    public private(set) var moving: String?
    public var day: LocalDate
    public var problem: APIError?
    private let api: APIClient
    private let today: LocalDate

    public init(api: APIClient, today: LocalDate = JerusalemTime.today()) {
        self.api = api
        self.today = today
        self.day = JerusalemTime.adding(days: 1, to: today)
    }

    public var isTomorrow: Bool { day == JerusalemTime.adding(days: 1, to: today) }
    public var canGoBack: Bool { day > today }
    public var canGoForward: Bool { day < JerusalemTime.adding(days: 14, to: today) }

    public func load() async {
        let asked = day
        do {
            let out = try await api.send(API.getSupplyOrderPlan(day: day))
            guard asked == day else { return }
            plan = out
            moved = []
            problem = nil
        } catch {
            guard asked == day else { return }
            problem = APIError.from(error)
        }
    }

    public func shift(days: Int) async {
        let next = JerusalemTime.adding(days: days, to: day)
        guard next >= today, next <= JerusalemTime.adding(days: 14, to: today) else { return }
        day = next
        plan = nil
        await load()
    }

    public static func key(_ product: PlanProductOut, _ line: PlanLineOut, _ move: PlanMoveOut) -> String {
        "\(product.productId.uuidString):\(move.fromBranchId.uuidString):\(line.branchId.uuidString)"
    }

    /// Moves the stock through the shop's transfer (`shop:manage`), one tap per move.
    @discardableResult
    public func move(_ product: PlanProductOut, _ line: PlanLineOut, _ move: PlanMoveOut, note: String) async -> Bool {
        let key = Self.key(product, line, move)
        moving = key
        defer { moving = nil }
        do {
            _ = try await api.send(API.transferShopStock(ShopStockTransferIn(
                productId: product.productId, day: day, from: move.fromBranchId, to: line.branchId,
                quantity: move.quantity, note: note)))
            moved.insert(key)
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// The supplier order as plain text for WhatsApp ("20 × ורד אדום (2 חבילות)").
    public static func orderText(_ order: PlanSupplierOrderOut, day: LocalDate, title: String, packs: (Int, Int) -> String) -> String {
        var out = [title + " " + JerusalemTime.shortDate(day)]
        for l in order.lines {
            let pack = l.packSize > 1 ? " (" + packs(l.packs, l.packSize) + ")" : ""
            out.append("\(l.units) × \(l.product)\(pack)")
        }
        return out.joined(separator: "\n")
    }

    /// A wa.me link to the supplier (the share picker without a number).
    public static func whatsappURL(phone: String?, text: String) -> URL? {
        let to = (phone ?? "").filter(\.isNumber)
        var c = URLComponents(string: "https://wa.me/\(to)")
        c?.queryItems = [URLQueryItem(name: "text", value: text)]
        return c?.url
    }
}

/// Today's stock per stand: what's left, set a count, mark sold out (`shop:manage`).
@MainActor
@Observable
public final class StockModel {
    public private(set) var rows: [ShopStockOut] = []
    public private(set) var branches: [BranchOut] = []
    public private(set) var busy = false
    public var branch: UUID?
    public var problem: APIError?
    private let api: APIClient
    public let day: LocalDate

    public init(api: APIClient, today: LocalDate = JerusalemTime.today()) {
        self.api = api
        self.day = today
    }

    public func load() async {
        if branches.isEmpty { branches = (try? await api.send(API.listShopBranches())) ?? [] }
        if branch == nil { branch = (branches.first { $0.isDefault == true } ?? branches.first)?.id }
        let asked = (day, branch)
        do {
            let out = try await api.send(API.listShopStock(day: day, branch: branch)).sorted { $0.nameHe < $1.nameHe }
            guard asked == (day, branch) else { return }
            rows = out
            problem = nil
        } catch {
            guard asked == (day, branch) else { return }
            problem = APIError.from(error)
        }
    }

    public func select(_ branch: UUID) async {
        self.branch = branch
        await load()
    }

    /// A new count for today (nil: not counted), or sold out on / off.
    @discardableResult
    public func set(_ row: ShopStockOut, quantity: Int?, soldOut: Bool) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            let out = try await api.send(API.setShopStock(row.productId, ShopStockIn(
                branchId: row.branchId, day: row.day, quantity: quantity.map { max(0, $0) }, soldOut: soldOut)))
            if let i = rows.firstIndex(where: { $0.productId == out.productId }) { rows[i] = out }
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}

/// End-of-day deals: what's likely left at closing and a suggested price, one tap to put it on
/// today's till (and a ready text to share), or end a deal.
@MainActor
@Observable
public final class MarkdownsModel {
    public private(set) var markdowns: MarkdownsOut?
    public private(set) var branches: [BranchOut] = []
    public private(set) var busy = false
    public private(set) var shareText: String?
    public var branch: UUID?
    public var problem: APIError?
    private let api: APIClient
    private let locale: @MainActor () -> AppLocale

    public init(api: APIClient, locale: @escaping @MainActor () -> AppLocale) {
        self.api = api
        self.locale = locale
    }

    public func load() async {
        if branches.isEmpty { branches = (try? await api.send(API.listShopBranches())) ?? [] }
        let asked = branch
        do {
            let out = try await api.send(API.getMarkdowns(branch: branch))
            guard asked == branch else { return }
            markdowns = out
            branch = out.branchId
            problem = nil
        } catch {
            guard asked == branch else { return }
            problem = APIError.from(error)
        }
    }

    public func select(_ branch: UUID) async {
        self.branch = branch
        await load()
    }

    @discardableResult
    public func apply(_ m: MarkdownOut, priceAgorot: Int) async -> Bool {
        guard priceAgorot > 0 else {
            problem = .invalidInput
            return false
        }
        busy = true
        defer { busy = false }
        do {
            let out = try await api.send(API.applyMarkdown(ApplyMarkdownIn(
                branchId: m.branchId, productId: m.productId, priceAgorot: priceAgorot, locale: locale())))
            shareText = out.shareText
            problem = nil
            await load()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    public func end(_ deal: OverrideOut) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            _ = try await api.send(API.endMarkdown(deal.id))
            problem = nil
            await load()
        } catch {
            problem = APIError.from(error)
        }
    }

    public func clearShare() { shareText = nil }
}

// MARK: shift handover

/// "החלפת עובד בדוכן" on an employee's phone (`station`: their sign-in confirms, writes queue
/// offline with their own uuid) or on the stand's shared till (`till`: each side confirms with
/// their PIN, which is never stored, so those steps need the network).
@MainActor
@Observable
public final class HandoverModel {
    public enum Mode: Sendable, Hashable { case station, till }

    public enum Outcome: Sendable, Equatable {
        case started, startQueued, accepted(HandoverAcceptOut), acceptQueued, cancelled
    }

    public let mode: Mode
    public private(set) var pending: [HandoverOut] = []
    public private(set) var workers: [PosWorkerOut] = []
    public private(set) var prefill: HandoverPrefillOut?
    public private(set) var loaded = false
    public private(set) var busy = false
    public private(set) var outcome: Outcome?
    public var problem: APIError?

    // The outgoing worker's form.
    public var counts: [UUID: Int] = [:]
    public var cashText = ""
    public var note = ""
    /// On a shared till: who is leaving (picked first; the prefill is theirs).
    public var outgoingWorker: UUID?
    public var toWorker: UUID?
    public var pin = ""

    // The incoming worker's form.
    public var incomingCounts: [UUID: Int] = [:]
    public var incomingCashText = ""
    public var incomingNote = ""
    public var incomingWorker: UUID?
    public var incomingPin = ""

    private let api: APIClient
    private let queue: OfflineQueue
    private let branch: UUID?
    /// The employee's own worker (station mode).
    public let me: UUID?
    private let token: @MainActor () -> String?
    private var startUUID = ClientUUID.make("handover")
    private var acceptUUID = ClientUUID.make("accept")

    public init(
        api: APIClient, queue: OfflineQueue, mode: Mode, branch: UUID?, me: UUID? = nil,
        token: @escaping @MainActor () -> String? = { nil }
    ) {
        self.api = api
        self.queue = queue
        self.mode = mode
        self.branch = branch
        self.me = me
        self.token = token
    }

    public var mine: HandoverOut? { HandoverMath.split(pending, me: me).mine }
    public var incoming: HandoverOut? { HandoverMath.split(pending, me: me).incoming }

    /// The incoming side confirms with a PIN on a shared till, or when it's the same phone as the
    /// outgoing worker's.
    public func acceptNeedsPin(_ h: HandoverOut) -> Bool { mode == .till || me == h.fromWorkerId }

    public func load() async {
        do {
            pending = try await api.send(API.listPendingHandovers(branch: branch, token: token()))
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
        if workers.isEmpty, let list = try? await api.send(API.listPosWorkers(branch: branch)) { workers = list }
        if prefill == nil { await loadPrefill() }
        loaded = true
    }

    public func watch(every interval: Duration = .seconds(15)) async {
        while !Task.isCancelled {
            try? await Task.sleep(for: interval)
            if let list = try? await api.send(API.listPendingHandovers(branch: branch, token: token())) { pending = list }
        }
    }

    /// What the outgoing worker should have now; the cash field starts at the drawer's expected.
    public func loadPrefill() async {
        let who = mode == .till ? outgoingWorker : nil
        if mode == .till && who == nil {
            prefill = nil
            return
        }
        do {
            let out = try await api.send(API.getHandoverPrefill(branch: branch, worker: who, token: token()))
            prefill = out
            counts = [:]
            cashText = HandoverMath.cashInput(out.cashExpectedAgorot)
        } catch {
            problem = APIError.from(error)
        }
    }

    public var shortTotal: Int { HandoverMath.shortTotal(prefill?.lines ?? [], counts) }
    public var cashAgorot: Int? { Money.parse(cashText) }

    /// `POST /v1/pos/handovers` (idempotent by its uuid).
    @discardableResult
    public func start() async -> Bool {
        guard !busy else { return false }
        guard let p = prefill, let cash = cashAgorot, cash >= 0 else {
            problem = .invalidInput
            return false
        }
        if mode == .till && (outgoingWorker == nil || pin.count < 4) {
            problem = .invalidInput
            return false
        }
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = HandoverStartIn(
            clientUuid: startUUID, branchId: p.branchId, counts: HandoverMath.startCounts(p.lines, counts),
            cashCountedAgorot: cash, note: trimmed.isEmpty ? nil : trimmed, toWorkerId: toWorker,
            workerId: mode == .till ? outgoingWorker : nil, pin: mode == .till ? pin : nil)
        let endpoint = API.startHandover(body, token: token())
        busy = true
        defer { busy = false }
        if mode == .station {
            switch await Writes.sendOrQueue(api, queue, endpoint, id: startUUID, kind: .station, summary: p.workerName, afterWaiting: true) {
            case .sent(let out):
                pending.removeAll { $0.id == out.id }
                pending.append(out)
                outcome = .started
            case .queued:
                outcome = .startQueued
            case .refused(let failure):
                problem = failure
                return false
            }
        } else {
            // The till's waiting sales first: they belong to the shift that ends here.
            if await queue.pendingCount > 0 { _ = await queue.flush(using: api) }
            do {
                let out = try await api.send(endpoint)
                pending.removeAll { $0.id == out.id }
                pending.append(out)
                outcome = .started
            } catch {
                problem = APIError.from(error)
                return false
            }
        }
        problem = nil
        pin = ""
        note = ""
        startUUID = ClientUUID.make("handover")
        return true
    }

    public func incomingCash(_ h: HandoverOut) -> Int? {
        incomingCashText.isEmpty ? h.cashCountedAgorot : Money.parse(incomingCashText)
    }

    public func differs(_ h: HandoverOut) -> Bool {
        HandoverMath.differs(h, counts: incomingCounts, cashAgorot: incomingCash(h))
    }

    /// The incoming worker accepts the counts, or records their own (a dispute).
    @discardableResult
    public func accept(_ h: HandoverOut) async -> Bool {
        guard !busy else { return false }
        let usePin = acceptNeedsPin(h)
        if usePin && (incomingWorker == nil || incomingPin.count < 4) {
            problem = .invalidInput
            return false
        }
        guard let cash = incomingCash(h) else {
            problem = .invalidInput
            return false
        }
        let trimmed = incomingNote.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = HandoverAcceptIn(
            acceptUuid: acceptUUID, counts: HandoverMath.acceptCounts(h.lines, incomingCounts),
            cashCountedAgorot: HandoverMath.acceptCash(h, cashAgorot: cash), note: trimmed.isEmpty ? nil : trimmed,
            workerId: usePin ? incomingWorker : nil, pin: usePin ? incomingPin : nil)
        let endpoint = API.acceptHandover(h.id, body, token: token())
        busy = true
        defer { busy = false }
        if usePin {
            do {
                outcome = .accepted(try await api.send(endpoint))
            } catch {
                problem = APIError.from(error)
                return false
            }
        } else {
            switch await Writes.sendOrQueue(api, queue, endpoint, id: acceptUUID, kind: .station, summary: h.fromName) {
            case .sent(let out): outcome = .accepted(out)
            case .queued: outcome = .acceptQueued
            case .refused(let failure):
                problem = failure
                return false
            }
        }
        problem = nil
        pending.removeAll { $0.id == h.id }
        incomingPin = ""
        incomingCounts = [:]
        incomingCashText = ""
        incomingNote = ""
        acceptUUID = ClientUUID.make("accept")
        return true
    }

    /// The outgoing worker takes it back while it waits (on a shared till with their PIN).
    @discardableResult
    public func cancel(_ h: HandoverOut, pin: String? = nil) async -> Bool {
        guard !busy else { return false }
        let body = mode == .till ? HandoverCancelIn(workerId: h.fromWorkerId, pin: pin) : HandoverCancelIn()
        busy = true
        defer { busy = false }
        do {
            _ = try await api.send(API.cancelHandover(h.id, body, token: token()))
            pending.removeAll { $0.id == h.id }
            outcome = .cancelled
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    public func clearOutcome() { outcome = nil }

    /// The worker who just took the stand on this till by PIN, for the till to sell as them.
    public func adoptedWorker(_ out: HandoverAcceptOut) -> (worker: PosWorkerOut, token: String, expiresIn: Int)? {
        guard let token = out.workerToken, let id = out.toWorkerId ?? incomingWorker else { return nil }
        let name = out.toName ?? workers.first { $0.id == id }?.name ?? ""
        return (PosWorkerOut(id: id, name: name), token, out.tokenExpiresIn ?? 8 * 3600)
    }
}

/// Managers: who holds each stand now, the day's timeline per stand (who was responsible when,
/// with each person's own sales, missing stock and cash), and disputes to settle.
@MainActor
@Observable
public final class HandoverTimelineModel {
    public private(set) var holders: [HolderOut] = []
    public private(set) var disputes: [HandoverOut] = []
    public private(set) var branches: [BranchOut] = []
    public private(set) var timeline: HandoverTimelineOut?
    public private(set) var busy = false
    public var branch: UUID?
    public var day: LocalDate
    public var problem: APIError?
    private let api: APIClient

    public init(api: APIClient, today: LocalDate = JerusalemTime.today()) {
        self.api = api
        self.day = today
    }

    public func load() async {
        do {
            holders = try await api.send(API.listStandHolders())
            disputes = (try? await api.send(API.listHandovers(status: "disputed"))) ?? []
            if branches.isEmpty { branches = (try? await api.send(API.listShopBranches())) ?? [] }
            if branch == nil { branch = holders.first?.branchId ?? branches.first?.id }
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
        await loadTimeline()
    }

    public func loadTimeline() async {
        guard let branch else { return }
        let asked = day
        do {
            let out = try await api.send(API.getHandoverTimeline(branch: branch, day: asked))
            if branch == self.branch, asked == day { timeline = out }
        } catch {
            if branch == self.branch, asked == day { problem = APIError.from(error) }
        }
    }

    public func select(branch: UUID) async {
        self.branch = branch
        await loadTimeline()
    }

    public func show(day next: LocalDate) async {
        day = next
        await loadTimeline()
    }

    /// Settles a dispute: who answers for the difference (`ops:manage`, audited).
    @discardableResult
    public func resolve(_ h: HandoverOut, to attribution: HandoverAttribution, note: String) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            _ = try await api.send(API.resolveHandover(h.id, HandoverResolveIn(attributeTo: attribution, note: trimmed.isEmpty ? nil : trimmed)))
            disputes.removeAll { $0.id == h.id }
            problem = nil
            await loadTimeline()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}

// MARK: decisions

/// "כמה שווה כל החלטה": the month's value strip and the decisions, each with its estimate and
/// what really happened.
@MainActor
@Observable
public final class DecisionsModel {
    public private(set) var summary: DecisionSummaryOut?
    public private(set) var decisions: [DecisionOut] = []
    public private(set) var busy = false
    public private(set) var loaded = false
    public var kind: DecisionKind?
    public var problem: APIError?
    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    /// The strip on Today: quietly absent when not allowed or not there, like the web.
    public func loadSummary() async {
        summary = try? await api.send(API.getDecisionsSummary())
    }

    public func load() async {
        do {
            async let s = api.send(API.getDecisionsSummary())
            async let list = api.send(API.listDecisions(kind: kind))
            summary = try await s
            decisions = try await list
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
        loaded = true
    }

    public func filter(_ kind: DecisionKind?) async {
        self.kind = kind
        do {
            let out = try await api.send(API.listDecisions(kind: kind))
            if kind == self.kind { decisions = out }
        } catch {
            if kind == self.kind { problem = APIError.from(error) }
        }
    }

    /// `chain:manage`.
    public func recompute() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            summary = try await api.send(API.recomputeDecisions())
            decisions = try await api.send(API.listDecisions(kind: kind))
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }
}

// MARK: competitions

/// The owner's competitions: create, edit, cancel, and live standings.
@MainActor
@Observable
public final class CompetitionsModel {
    public private(set) var competitions: [CompetitionOut] = []
    public private(set) var standings: StandingsOut?
    public private(set) var branches: [BranchOut] = []
    public private(set) var busy = false
    public private(set) var loaded = false
    public var problem: APIError?
    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public var current: [CompetitionOut] {
        CompetitionLogic.ordered(competitions.filter { $0.status == .active || $0.status == .upcoming })
    }

    public var past: [CompetitionOut] {
        CompetitionLogic.ordered(competitions.filter { $0.status != .active && $0.status != .upcoming })
    }

    public func load() async {
        do {
            competitions = try await api.send(API.listCompetitions())
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
        if branches.isEmpty { branches = (try? await api.send(API.listShopBranches())) ?? [] }
        loaded = true
    }

    public func loadStandings(_ id: UUID) async {
        standings = nil
        do { standings = try await api.send(API.getCompetition(id)) } catch { problem = APIError.from(error) }
    }

    @discardableResult
    public func save(_ id: UUID?, _ body: CompetitionIn) async -> Bool {
        guard !busy else { return false }
        guard !body.name.trimmingCharacters(in: .whitespaces).isEmpty else {
            problem = .invalidInput
            return false
        }
        if body.period == .custom, body.startsOn == nil || body.endsOn == nil {
            problem = .invalidInput
            return false
        }
        // A race or a personal goal needs a target (the API answers 422 otherwise).
        if CompetitionLogic.needsTarget(body.mode ?? .leaderboard), body.target == nil {
            problem = .invalidInput
            return false
        }
        busy = true
        defer { busy = false }
        do {
            let out = try await api.send(id.map { API.updateCompetition($0, body) } ?? API.createCompetition(body))
            competitions.removeAll { $0.id == out.id }
            competitions.insert(out, at: 0)
            problem = nil
            // An edit changes the open standings too (prizes per place, target).
            if let id, standings?.competition.id == id { await loadStandings(id) }
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    @discardableResult
    public func cancel(_ id: UUID) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            _ = try await api.send(API.cancelCompetition(id))
            problem = nil
            await load()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}

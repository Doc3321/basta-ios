import Foundation
import Observation

/// A sale as the till shows and shares it.
public struct Receipt: Sendable, Hashable, Identifiable, Codable {
    public struct Line: Sendable, Hashable, Codable {
        public let name: String
        public let options: String
        public let quantity: Int
        public let totalAgorot: Int
    }

    /// The sale's `client_uuid`.
    public let id: String
    public let lines: [Line]
    public let totalAgorot: Int
    public let method: PayMethod
    public let soldAt: Date
    public let workerName: String?
    /// Waiting in the offline queue (the total is the till's; the server's arrives on sync).
    public var queued: Bool
    public var rewardsEarned: Int = 0
}

/// Labels for the shareable text receipt, from the app's string catalog.
public struct ReceiptLabels: Sendable {
    public var business: String
    public var total: String
    public var method: String
    public var methodName: String
    public var seller: String
    public var thanks: String

    public init(business: String, total: String, method: String, methodName: String, seller: String, thanks: String) {
        self.business = business
        self.total = total
        self.method = method
        self.methodName = methodName
        self.seller = seller
        self.thanks = thanks
    }
}

public enum ReceiptText {
    /// Plain text for the share sheet (WhatsApp, Messages). Bidi isolates are kept: messaging
    /// apps render them and they keep amounts in order in Hebrew.
    public static func render(_ r: Receipt, labels: ReceiptLabels, locale: AppLocale) -> String {
        var out = [labels.business]
        out.append(JerusalemTime.shortDate(JerusalemTime.day(of: r.soldAt)) + " " + Bidi.ltr(JerusalemTime.clock(r.soldAt)))
        out.append("")
        for line in r.lines {
            let qty = line.quantity > 1 ? Bidi.ltr("\(line.quantity)×") + " " : ""
            let opts = line.options.isEmpty ? "" : " (\(line.options))"
            out.append("\(qty)\(line.name)\(opts) · \(Money.format(line.totalAgorot, locale: locale, agorotMode: .always))")
        }
        out.append("")
        out.append("\(labels.total): \(Money.format(r.totalAgorot, locale: locale, agorotMode: .always))")
        out.append("\(labels.method): \(labels.methodName)")
        if let w = r.workerName { out.append("\(labels.seller): \(w)") }
        out.append(labels.thanks)
        return out.joined(separator: "\n")
    }
}

/// The stall till on a phone: big product buttons, the worker who sells (PIN), the shift's drawer,
/// cash / Bit / card recorded (not processed), offline-first writes with the web POS's
/// idempotency keys.
@MainActor
@Observable
public final class PosModel {
    public struct WorkerSession: Codable, Sendable, Hashable {
        public let worker: PosWorkerOut
        public let token: String
        public let expiresAt: Date
    }

    struct DeviceState: Codable {
        /// The business these belong to (nil: kept by an older version).
        var businessID: UUID?
        var branchID: UUID?
        var shiftUUID: String?
        var worker: WorkerSession?
    }

    public private(set) var branches: [BranchOut] = []
    public private(set) var catalog: PosCatalogOut?
    public private(set) var workers: [PosWorkerOut] = []
    public private(set) var shift: PosShiftOut?
    /// The open shift's `client_uuid` (also when it was opened offline and isn't synced yet).
    public private(set) var shiftUUID: String?
    public private(set) var worker: WorkerSession?
    public private(set) var receipts: [Receipt] = []
    public private(set) var summary: PosSummaryOut?
    public private(set) var pending = 0
    public private(set) var refused: [QueuedWrite] = []
    public private(set) var paying = false
    public var cart = Cart()
    /// A gift card checked and applied to this sale ("יש לי כרטיס מתנה"): sent as the sale's
    /// instrument, so such a sale is never queued offline (the server takes the amount).
    public var giftCard: AppliedGift?
    /// The business's discount reasons and this seller's maximum percent.
    public private(set) var discountReasons: DiscountReasonsOut?
    public var category: UUID?
    /// The tile group the chips show (a `PosTileSection.id`), nil: everything.
    public var section: String?
    public var problem: APIError?
    public private(set) var branchID: UUID?
    /// "My goal today" for whoever sells on this till (the PIN-switched worker, else the
    /// signed-in employee); nil when nothing applies.
    public private(set) var goal: DailyGoalOut?
    /// The method a voice sale heard ("…, ביט"): the pay bar marks it until the sale.
    public var suggestedMethod: PayMethod?

    private let api: APIClient
    private let queue: OfflineQueue
    private let store: any SecureStore
    private let locale: @MainActor () -> AppLocale
    private let now: @Sendable () -> Date
    private let businessID: UUID?

    public init(
        api: APIClient, queue: OfflineQueue, store: any SecureStore,
        locale: @escaping @MainActor () -> AppLocale, now: @escaping @Sendable () -> Date = { Date() },
        business: UUID? = nil
    ) {
        businessID = business
        self.api = api
        self.queue = queue
        self.store = store
        self.locale = locale
        self.now = now
        if let data = store.data(for: SecureKey.device),
           let state = try? APICoding.decoder().decode(DeviceState.self, from: data),
           business == nil || state.businessID == nil || state.businessID == business {
            branchID = state.branchID
            shiftUUID = state.shiftUUID
            if let w = state.worker, w.expiresAt > now() { worker = w }
        }
    }

    // MARK: loading

    public func load() async {
        await flush()
        do {
            branches = try await api.send(API.listShopBranches())
            if branchID == nil || !branches.contains(where: { $0.id == branchID }) {
                branchID = (branches.first { $0.isDefault == true } ?? branches.first)?.id
                save()
            }
        } catch {
            // A stand employee can't list the stands: the till's stand comes from the API
            // (where their flowers are, `PosCatalogOut.branchId`), never an error on screen.
            let failure = APIError.from(error)
            if failure.problem?.status != 403 { problem = failure }
        }
        await reloadCatalog()
    }

    /// The till lists the seller's own stock (a stand employee).
    public var sellerStock: Bool { catalog?.sellerStock == true }

    /// "אין לך כרגע מלאי למכירה": loaded, the seller's own stock, nothing left.
    public var noStock: Bool { TillStock.noStock(catalog) }

    /// A stand employee's till follows the stand the API chose for them (their stock's).
    private func adopt(_ fresh: PosCatalogOut) {
        catalog = fresh
        if fresh.sellerStock == true, let stand = fresh.branchId, stand != branchID {
            branchID = stand
            save()
        }
    }

    public func reloadCatalog() async {
        let branch = branchID
        do {
            adopt(try await api.send(API.getPosCatalog(branch: branch)))
            workers = try await api.send(API.listPosWorkers(branch: branchID))
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
        await reloadShift()
        await loadGoal()
    }

    /// `GET /v1/pos/goal`, quietly (no goal or no answer keeps the header as it was).
    public func loadGoal() async {
        let branch = branchID
        do {
            let out = try await api.send(API.getPosGoal(branch: branch, worker: activeToken))
            if branch == branchID { goal = out.goal }
        } catch {
            // Offline or not allowed: the strip simply stays as it was.
        }
    }

    /// Voice sale lines into the cart (only what the catalog has, through the same `add` as a
    /// tap). Products with options come back for their picker; nothing is recorded here.
    @discardableResult
    public func addProposed(_ lines: [ProposedLine], method: PayMethod?) -> [PosCatalogItem] {
        var needsOptions: [PosCatalogItem] = []
        for addition in VoiceCart.additions(lines) {
            guard let item = item(for: addition.productId), !item.isSoldOut else { continue }
            if !item.options.isEmpty {
                needsOptions.append(item)
                continue
            }
            for _ in 0..<min(addition.quantity, 500) { cart.add(item) }
        }
        if let method { suggestedMethod = method }
        return needsOptions
    }

    /// The catalog alone, quietly (a failure keeps the tiles on screen): fresh signed photo links
    /// and prices for a till that stays open all day (the web's `refreshInterval`).
    public func refreshCatalog() async {
        let branch = branchID
        if let fresh = try? await api.send(API.getPosCatalog(branch: branch)), branch == branchID {
            adopt(fresh)
        }
    }

    /// Every 15 minutes while the till is on screen: product photo links are signed for a
    /// limited time server-side (12 h), and a till stays open all day.
    /// A stand employee's till checks every 30 seconds instead, so stock handed or transferred
    /// to them shows by itself (the web's station refresh).
    public func watchCatalog(every interval: Duration = .seconds(15 * 60), seller: Duration = .seconds(30)) async {
        while !Task.isCancelled {
            try? await Task.sleep(for: sellerStock ? seller : interval)
            if Task.isCancelled { return }
            await refreshCatalog()
        }
    }

    private var lastPhotoRetry: Date?

    /// A product photo failed to load (an expired or rotated link): fetch fresh links, at most
    /// twice a minute (the web's `onPhotoError`). Returns whether it refetched.
    @discardableResult
    public func photoFailed() async -> Bool {
        let at = now()
        if let last = lastPhotoRetry, at.timeIntervalSince(last) < 30 { return false }
        lastPhotoRetry = at
        await refreshCatalog()
        return true
    }

    public func reloadShift() async {
        do {
            shift = try await api.send(API.getPosCurrentShift(worker: activeToken))
            if let s = shift {
                shiftUUID = s.clientUuid
            } else if pending == 0 {
                shiftUUID = nil
            }
            save()
        } catch {
            // Offline: keep the local shift key so sales still attach to it.
        }
    }

    public func loadSummary() async {
        do { summary = try await api.send(API.getPosSummary(branch: branchID)) } catch { problem = APIError.from(error) }
    }

    public func selectBranch(_ id: UUID) async {
        guard id != branchID, !paying else { return }
        branchID = id
        shift = nil
        shiftUUID = nil
        cart.clear()
        save()
        await reloadCatalog()
    }

    public var categories: [ShopCategoryOut] {
        (catalog?.categories ?? []).filter { $0.hidden != true }.sorted { ($0.position ?? 0) < ($1.position ?? 0) }
    }

    public var items: [PosCatalogItem] {
        let all = catalog?.items ?? []
        guard let category else { return all }
        return all.filter { $0.categoryId == category }
    }

    /// The owner's menu on the till: sections with their tiles (products and combinations), or
    /// the category layout when there are no sections (`MenuArrange`).
    public var tileSections: [PosTileSection] {
        guard let catalog else { return [] }
        return MenuArrange.arrange(catalog, locale: locale().rawValue)
    }

    /// The groups the chip bar filters to.
    public var visibleSections: [PosTileSection] {
        let all = tileSections
        guard let section else { return all }
        let hit = all.filter { $0.id == section }
        return hit.isEmpty ? all : hit
    }

    public func combo(for id: UUID) -> PosCatalogCombo? {
        catalog?.combos?.first { $0.comboId == id }
    }

    public func addCombo(_ combo: PosCatalogCombo) {
        guard !paying else { return }
        cart.addCombo(combo)
    }

    /// "נמצא שילוב" for the cart as it is now.
    public var comboSuggestion: ComboLogic.Suggestion? {
        let prices = Dictionary((catalog?.items ?? []).map { ($0.productId, $0.priceAgorot) }, uniquingKeysWith: { a, _ in a })
        return cart.comboSuggestion(catalog?.combos ?? [], prices: prices, locale: locale().rawValue)
    }

    /// Swaps the suggested components for the combination.
    public func applyComboSuggestion() {
        guard !paying, let s = comboSuggestion, let picked = self.combo(for: s.comboId) else { return }
        cart.apply(s, combo: picked)
    }

    /// The worker the till sells as (PIN-switched), for the handover's shared-till side.
    public var activeWorkerToken: String? { activeToken }

    public func item(for productID: UUID) -> PosCatalogItem? {
        catalog?.items.first { $0.productId == productID }
    }

    /// A scanned or typed code: the product's QR label, its barcode (EAN/UPC) or its SKU.
    public func item(forCode code: String) -> PosCatalogItem? {
        ProductCode.find(code, in: catalog?.items ?? [])
    }

    // MARK: discounts

    public func loadDiscountReasons() async {
        if let out = try? await api.send(API.getDiscountReasons()) { discountReasons = out }
    }

    /// The seller's cap: a PIN-switched worker on this device sells under the employee's cap,
    /// which the API applies; the screen shows the signed-in seller's.
    public var maxDiscountPct: Int { discountReasons?.maxPct ?? 0 }

    public func reason(_ key: String?) -> DiscountReason? {
        discountReasons?.reasons.first { $0.key == key }
    }

    /// What stops a line's discount (reason, note, the maximum percent), or nil.
    public func discountIssue(_ line: CartLine) -> DiscountRules.Issue? {
        DiscountRules.issue(
            amount: line.discountAgorot, pctBps: line.discountPctBps, reason: reason(line.discountReason),
            note: line.discountNote ?? "", maxPct: maxDiscountPct)
    }

    public var discountsReady: Bool { cart.lines.allSatisfy { discountIssue($0) == nil } }

    // MARK: Pay by QR

    /// The PSP confirmed the QR checkout: the server wrote the sale (`client_uuid` = the
    /// checkout's); the till keeps a receipt and starts a new cart.
    @discardableResult
    public func completeQrSale(_ checkout: QrCheckoutOut) -> Receipt {
        // The sheet may report the same payment twice (its poll and its return).
        if let done = receipts.first(where: { $0.id == checkout.clientUuid }) { return done }
        let loc = locale()
        let receipt = Receipt(
            id: checkout.clientUuid,
            lines: cart.lines.map {
                .init(name: $0.item.name(locale: loc.rawValue), options: $0.optionsLabel(locale: loc),
                      quantity: $0.quantity, totalAgorot: $0.totalAgorot)
            },
            totalAgorot: checkout.amountAgorot,
            method: checkout.method.flatMap(PayMethod.init(rawValue:)) ?? .card,
            soldAt: checkout.paidAt ?? now(), workerName: worker?.worker.name, queued: false)
        if let current = catalog { catalog = TillStock.afterSale(current, sold: TillStock.units(cart)) }
        cart.clear()
        receipts.insert(receipt, at: 0)
        return receipt
    }

    // MARK: worker PIN

    private var activeToken: String? {
        guard let w = worker, w.expiresAt > now() else { return nil }
        return w.token
    }

    /// The PIN sign-in ran out (it lasts a shift): the till never goes on selling under the
    /// device owner's name while the worker's still shows. Asks who sells instead.
    private func workerRanOut() -> Bool {
        guard let w = worker, w.expiresAt <= now() else { return false }
        worker = nil
        shift = nil
        shiftUUID = nil
        save()
        problem = .problem(Problem(type: "urn:epona:problem:pos-worker-invalid", title: "", status: 401))
        return true
    }

    /// `POST /v1/pos/workers/switch`: five wrong PINs lock the worker for 15 minutes (429).
    @discardableResult
    public func switchWorker(_ id: UUID, pin: String) async -> Bool {
        do {
            let out = try await api.send(API.switchPosWorker(PosSwitchIn(workerId: id, pin: pin)))
            worker = WorkerSession(worker: out.worker, token: out.token, expiresAt: now().addingTimeInterval(TimeInterval(out.expiresIn)))
            shiftUUID = nil
            shift = nil
            problem = nil
            save()
            await reloadShift()
            await loadGoal()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// A handover accepted on this till by PIN: the incoming worker now sells here.
    public func adoptWorker(_ worker: PosWorkerOut, token: String, expiresIn: Int) async {
        self.worker = WorkerSession(worker: worker, token: token, expiresAt: now().addingTimeInterval(TimeInterval(expiresIn)))
        shiftUUID = nil
        shift = nil
        save()
        await reloadShift()
        await loadGoal()
    }

    public func endWorker() async {
        worker = nil
        shift = nil
        shiftUUID = nil
        save()
        await reloadShift()
        await loadGoal()
    }

    // MARK: selling

    /// What the applied gift card takes off this sale.
    public var giftCoveredAgorot: Int {
        giftCard.map { GiftCardCode.covers(balance: $0.balanceAgorot, total: cart.totalAgorot) } ?? 0
    }

    /// Left to collect after the gift card.
    public var dueAgorot: Int { cart.totalAgorot - giftCoveredAgorot }

    /// Pay by QR takes no gift card (nor combinations or discounts).
    public var qrAllowed: Bool { cart.qrAllowed && giftCard == nil }

    public func add(_ item: PosCatalogItem, choices: [String: [String]] = [:]) {
        // While a sale is being recorded its cart is fixed: a tap then would be cleared with it.
        guard !paying else { return }
        cart.add(item, choices: choices)
    }

    /// The sale id of the cart being paid: a second tap on the same cart after an unclear
    /// answer reuses it, so the server (idempotent by `client_uuid`) never records it twice.
    private var attempt: (cart: Cart, uuid: String)?

    /// Records the sale; with no answer it waits in the encrypted queue and still counts.
    @discardableResult
    public func pay(_ method: PayMethod) async -> Receipt? {
        guard !cart.isEmpty, !paying else { return nil }
        guard !workerRanOut() else { return nil }
        guard discountsReady else {
            problem = .problem(Problem(type: "urn:epona:problem:discount-reason-required", title: "", status: 422))
            return nil
        }
        paying = true
        problem = nil
        defer { paying = false }
        let loc = locale()
        let paid = cart
        let uuid = attempt?.cart == paid ? (attempt?.uuid ?? ClientUUID.make("sale")) : ClientUUID.make("sale")
        attempt = (paid, uuid)
        let soldAt = now()
        let phone = cart.phone.filter { $0.isNumber || $0 == "+" }
        let body = PosSaleIn(
            clientUuid: uuid, soldAt: soldAt, method: method, items: cart.saleItems(locale: loc),
            branchId: branchID, shiftUuid: shiftUUID, phone: phone.isEmpty ? nil : phone,
            instruments: giftCard.map { [InstrumentIn(kind: "gift_card", code: $0.code)] } ?? [],
            combos: cart.saleCombos)
        let endpoint = API.recordPosSale(body, worker: activeToken)
        let itemLines: [Receipt.Line] = cart.lines.map {
            Receipt.Line(name: $0.item.name(locale: loc.rawValue), options: $0.optionsLabel(locale: loc),
                         quantity: $0.quantity, totalAgorot: $0.totalAgorot)
        }
        let comboLines: [Receipt.Line] = cart.combos.map {
            Receipt.Line(name: $0.combo.name(locale: loc.rawValue), options: "", quantity: $0.quantity, totalAgorot: $0.totalAgorot)
        }
        var receipt = Receipt(
            id: uuid,
            lines: itemLines + comboLines,
            totalAgorot: dueAgorot, method: method, soldAt: soldAt,
            workerName: worker?.worker.name, queued: false)
        // On the phone before it's on the way: closing the app before the answer never loses it
        // (a gift card sale needs the server: never kept).
        let write = QueuedWrite.from(endpoint, id: uuid, kind: .sale,
                                     summary: "\(Money.format(receipt.totalAgorot, locale: loc)) · \(method.rawValue)")
        var kept = false
        if giftCard == nil {
            do {
                try await queue.hold(write)
                kept = true
            } catch {}
        }
        do {
            let sale = try await api.send(endpoint)
            await queue.settle(uuid, waits: false)
            // The server's total is what was collected: after a gift card, or an earlier try of this
            // same sale that did go through.
            if giftCard != nil || sale.clientUuid == uuid {
                receipt = Receipt(id: uuid, lines: receipt.lines, totalAgorot: sale.totalAgorot, method: method,
                                  soldAt: soldAt, workerName: receipt.workerName, queued: false)
            }
            receipt.rewardsEarned = sale.rewardsEarned
        } catch {
            let failure = APIError.from(error)
            // A gift card sale needs the server (it takes the card's amount): never queued.
            // A 401 signs the session out with the sale kept for the same person's next sign-in.
            var signedOut = false
            if case .unauthenticated = failure { signedOut = true }
            let waits = kept && (failure.isTransient || signedOut)
            await queue.settle(uuid, waits: waits)
            guard waits, failure.isTransient else {
                problem = failure
                return nil
            }
            receipt.queued = true
        }
        // The sold flowers leave the till at once (also a sale kept offline): 4 roses → 3.
        let sold = TillStock.units(paid)
        if let current = catalog { catalog = TillStock.afterSale(current, sold: sold) }
        cart.clear()
        attempt = nil
        giftCard = nil
        suggestedMethod = nil
        receipts.insert(receipt, at: 0)
        await refreshPending()
        await loadGoal()
        if !receipt.queued { await refreshCatalog() }
        return receipt
    }

    public var lastReceipt: Receipt? { receipts.first }

    /// Today's sales on this device (the screen's "my sales"), newest first.
    public var todayReceipts: [Receipt] {
        let today = JerusalemTime.today(now: now())
        return receipts.filter { JerusalemTime.day(of: $0.soldAt) == today }
    }

    public var todayTotal: Int { todayReceipts.reduce(0) { $0 + $1.totalAgorot } }

    // MARK: shifts

    public var shiftOpen: Bool { shiftUUID != nil }

    /// A clock-in or clock-out is on its way: a second tap waits for it.
    public private(set) var clocking = false

    /// Clock in with the opening float. Works offline (queued with its `client_uuid`).
    public func clockIn(floatAgorot: Int) async {
        guard !clocking, !shiftOpen, !workerRanOut() else { return }
        clocking = true
        defer { clocking = false }
        problem = nil
        let uuid = ClientUUID.make("shift")
        let body = ClockInIn(clientUuid: uuid, openedAt: now(), openingFloatAgorot: max(0, floatAgorot), branchId: branchID)
        let endpoint = API.posClockIn(body, worker: activeToken)
        do {
            shift = try await api.send(endpoint)
            shiftUUID = uuid
        } catch {
            let failure = APIError.from(error)
            guard failure.isTransient else {
                problem = failure
                return
            }
            do {
                try await queue.enqueue(.from(endpoint, id: uuid, kind: .clockIn))
            } catch {
                problem = .network
                return
            }
            shiftUUID = uuid
        }
        save()
        await refreshPending()
    }

    /// Clock out with the counted cash; the server computes expected cash and the difference.
    /// Returns the closed shift when online (nil when it was queued).
    @discardableResult
    public func clockOut(countedAgorot: Int) async -> PosShiftOut? {
        guard !clocking, let shiftKey = shift?.clientUuid ?? shiftUUID else { return nil }
        clocking = true
        defer { clocking = false }
        problem = nil
        let closeUUID = ClientUUID.make("close")
        let body = ClockOutIn(closeUuid: closeUUID, closedAt: now(), countedCashAgorot: max(0, countedAgorot), shiftUuid: shiftKey)
        let endpoint = API.posClockOut(body, worker: activeToken)
        var closed: PosShiftOut?
        do {
            closed = try await api.send(endpoint)
        } catch {
            let failure = APIError.from(error)
            guard failure.isTransient else {
                problem = failure
                return nil
            }
            do {
                try await queue.enqueue(.from(endpoint, id: closeUUID, kind: .clockOut))
            } catch {
                problem = .network
                return nil
            }
        }
        shift = nil
        shiftUUID = nil
        save()
        await refreshPending()
        return closed
    }

    // MARK: queue

    public func flush() async {
        _ = await queue.flush(using: api)
        await refreshPending()
    }

    public func dismissRefused(_ id: String) async {
        try? await queue.dismiss(id)
        await refreshPending()
    }

    func refreshPending() async {
        pending = await queue.pendingCount
        refused = await queue.refused
    }

    private func save() {
        let state = DeviceState(businessID: businessID, branchID: branchID, shiftUUID: shiftUUID, worker: worker)
        if let data = try? APICoding.encoder().encode(state) { store.set(data, for: SecureKey.device) }
    }
}

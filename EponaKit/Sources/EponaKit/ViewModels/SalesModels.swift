import Foundation
import Observation

/// Event quotes (`/v1/quotes`): the pipeline by stage, the coming events (fulfilments), a
/// quote's detail, sending / sharing its link, the board's moves, the PDF, duplicate / delete and
/// the deposit / final documents. Building and editing is `QuoteBuilderModel`.
@MainActor
@Observable
public final class QuotesModel {
    public private(set) var quotes: [QuoteCardOut] = []
    /// Accepted quotes' jobs from today on, soonest first (`GET /v1/quotes/fulfilments`).
    public private(set) var fulfilments: [QuoteFulfilmentOut] = []
    public private(set) var loaded = false
    public private(set) var busy = false
    public var stage: QuoteStage = .waiting
    public var problem: APIError?
    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func count(_ stage: QuoteStage) -> Int { quotes.filter { QuoteStage.of($0.status) == stage }.count }

    /// This stage's quotes, the soonest event first (no date last).
    public var visible: [QuoteCardOut] {
        let far = LocalDate(year: 9999, month: 12, day: 31)
        let rows = quotes.filter { QuoteStage.of($0.status) == stage }
        return rows.sorted { a, b in
            let da = a.eventDate ?? far
            let db = b.eventDate ?? far
            return da == db ? a.number < b.number : da < db
        }
    }

    public var pipelineAgorot: Int { QuoteMoves.pipelineAgorot(quotes) }

    public func load() async {
        do {
            async let coming = api.send(API.listQuoteFulfilments(from: JerusalemTime.today()))
            quotes = try await api.send(API.listQuotes())
            fulfilments = (try? await coming) ?? fulfilments
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
        loaded = true
    }

    /// A copy as a new draft; nil on a refusal (shown in `problem`).
    public func duplicate(_ id: UUID) async -> QuoteOut? {
        guard !busy else { return nil }
        busy = true
        defer { busy = false }
        do {
            let out = try await api.send(API.duplicateQuote(id))
            await load()
            problem = nil
            return out
        } catch {
            problem = APIError.from(error)
            return nil
        }
    }

    @discardableResult
    public func delete(_ id: UUID) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            _ = try await api.send(API.deleteQuote(id))
            quotes.removeAll { $0.id == id }
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// Issues the deposit or the final document (through the invoicing provider).
    public func invoice(_ id: UUID, kind: QuoteInvoiceKind) async -> QuoteOut? {
        guard !busy else { return nil }
        busy = true
        defer { busy = false }
        do {
            let out = try await api.send(API.invoiceQuote(id, QuoteInvoiceIn(kind: kind)))
            replaceCard(out)
            problem = nil
            return out
        } catch {
            problem = APIError.from(error)
            return nil
        }
    }

    /// An issued document's PDF (the quote's deposit / final document).
    public func documentPdf(_ document: UUID) async -> URL? {
        do {
            let file = try await api.download(API.getInvoiceDocumentPdf(document), fallbackName: "document.pdf")
            return try FileStore.write(file)
        } catch {
            problem = APIError.from(error)
            return nil
        }
    }

    /// After the builder saved: refresh the board so the new or edited card shows.
    public func saved(_ quote: QuoteOut) async {
        await load()
    }

    public func detail(_ id: UUID) async -> QuoteOut? {
        do { return try await api.send(API.getQuote(id)) } catch {
            problem = APIError.from(error)
            return nil
        }
    }

    /// Texts the customer the link (`message`) or only makes it (`link`, to share by hand).
    /// Returns the answer with the link.
    public func send(_ id: UUID, byMessage: Bool) async -> QuoteSendOut? {
        guard !busy else { return nil }
        busy = true
        defer { busy = false }
        do {
            let out = try await api.send(API.sendQuote(id, QuoteSendIn(channel: byMessage ? "message" : "link")))
            replaceCard(out.quote)
            problem = nil
            return out
        } catch {
            problem = APIError.from(error)
            return nil
        }
    }

    public func move(_ id: UUID, to status: QuoteStatus) async -> QuoteOut? {
        guard !busy else { return nil }
        busy = true
        defer { busy = false }
        do {
            let out = try await api.send(API.moveQuote(id, QuoteStatusIn(status: status)))
            replaceCard(out)
            problem = nil
            return out
        } catch {
            problem = APIError.from(error)
            return nil
        }
    }

    public func pdf(_ quote: QuoteOut) async -> URL? {
        do {
            let file = try await api.download(API.getQuotePdf(quote.id), fallbackName: "quote-\(quote.number).pdf")
            return try FileStore.write(file)
        } catch {
            problem = APIError.from(error)
            return nil
        }
    }

    private func replaceCard(_ quote: QuoteOut) {
        if let i = quotes.firstIndex(where: { $0.id == quote.id }) { quotes[i].status = quote.status }
    }
}

/// Invoices and receipts (`/v1/invoicing/documents`): filters, the PDF, resend, the failed
/// state with retry (issuing runs in the background with backoff), a manual document and a
/// credit note. The settings (which document types the business issues) come along.
@MainActor
@Observable
public final class InvoicesModel {
    public private(set) var page: InvoiceDocumentsOut?
    public private(set) var settings: InvoicingSettingsOut?
    public private(set) var busy: Set<UUID> = []
    public var status: InvoiceStatus?
    public var docType: InvoiceDocType?
    public var range: ExportRange = .month
    public var search = ""
    public var problem: APIError?
    private let api: APIClient
    private let today: @MainActor () -> LocalDate

    public init(api: APIClient, today: @escaping @MainActor () -> LocalDate = { JerusalemTime.today() }) {
        self.api = api
        self.today = today
    }

    public var docs: [InvoiceDocumentOut] { page?.items ?? [] }

    public func load() async {
        let dates = range.dates(today: today())
        do {
            async let current = api.send(API.getInvoicingSettings())
            page = try await api.send(API.listInvoiceDocuments(
                status: status, docType: docType, start: dates.start, end: dates.end, search: search))
            settings = (try? await current) ?? settings
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    /// The types this business may issue (`[]` until the settings load).
    public var allowed: [InvoiceDocType] { settings?.allowedDocTypes ?? [] }

    public func canCredit(_ doc: InvoiceDocumentOut) -> Bool { InvoiceDocRules.canCredit(doc, allowed: allowed) }

    /// A one-off document, issued at once; the list reloads on success.
    @discardableResult
    public func create(_ body: ManualDocumentIn) async -> InvoiceDocumentOut? {
        do {
            let out = try await api.send(API.createInvoiceDocument(body))
            await load()
            problem = nil
            return out
        } catch {
            problem = APIError.from(error)
            return nil
        }
    }

    /// A credit note for an issued document (it cancels the document in the books).
    @discardableResult
    public func credit(_ doc: InvoiceDocumentOut, reason: String?) async -> Bool {
        busy.insert(doc.id)
        defer { busy.remove(doc.id) }
        do {
            _ = try await api.send(API.creditInvoiceDocument(doc.id, CreditIn(reason: MoneyInput.clean(reason ?? ""))))
            await load()
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// The settings screen saved something: keep its answer for the allowed types.
    public func adopt(_ settings: InvoicingSettingsOut) { self.settings = settings }

    public func retry(_ doc: InvoiceDocumentOut) async { await act(doc) { try await self.api.send(API.retryInvoiceDocument(doc.id)) } }
    public func resend(_ doc: InvoiceDocumentOut) async { await act(doc) { try await self.api.send(API.resendInvoiceDocument(doc.id)) } }

    public func pdf(_ doc: InvoiceDocumentOut) async -> URL? {
        do {
            let file = try await api.download(API.getInvoiceDocumentPdf(doc.id), fallbackName: "document-\(doc.number ?? doc.id.uuidString.prefix(8).description).pdf")
            return try FileStore.write(file)
        } catch {
            problem = APIError.from(error)
            return nil
        }
    }

    private func act(_ doc: InvoiceDocumentOut, _ call: @MainActor () async throws -> InvoiceDocumentOut) async {
        busy.insert(doc.id)
        defer { busy.remove(doc.id) }
        do {
            let out = try await call()
            if let current = page, let i = current.items.firstIndex(where: { $0.id == out.id }) {
                var items = current.items
                items[i] = out
                page = InvoiceDocumentsOut(
                    failed: items.filter { $0.status == .failed }.count, items: items,
                    sumTotalAgorot: current.sumTotalAgorot, sumVatAgorot: current.sumVatAgorot, total: current.total)
            }
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }
}

/// Subscriptions (`/v1/subscriptions`): MRR and churn, the list, pause / skip / cancel, the
/// plans (create, edit, archive) and "create orders now".
@MainActor
@Observable
public final class SubscriptionsModel {
    public private(set) var items: [ShopSubscriptionOut] = []
    public private(set) var stats: SubscriptionStatsOut?
    public private(set) var plans: [SubPlanOut] = []
    public private(set) var plansLoaded = false
    public private(set) var products: [WP2CatalogProduct] = []
    public private(set) var busy: Set<UUID> = []
    public private(set) var running = false
    public private(set) var savingPlan = false
    /// The last "create orders now" answer, for the confirmation line.
    public var lastRun: SubRunOut?
    public var filter: String?
    public var problem: APIError?
    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public var visible: [ShopSubscriptionOut] {
        guard let filter else { return items.filter { $0.status != "cancelled" } }
        return items.filter { $0.status == filter }
    }

    public func load() async {
        do {
            async let list = api.send(API.listSubscriptions())
            async let numbers = api.send(API.getSubscriptionStats())
            async let kinds = api.send(API.listSubscriptionPlans())
            items = try await list
            stats = try? await numbers
            if let p = try? await kinds {
                plans = p
                plansLoaded = true
            }
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    /// The catalog for the plan editor (active products only).
    public func loadProducts() async {
        guard products.isEmpty else { return }
        if let list = try? await api.send(API.listCatalogProductsWP2()) {
            products = list.filter { $0.archived != true }
        }
    }

    public func planName(_ id: UUID?, locale: String) -> String? {
        guard let id else { return nil }
        return plans.first { $0.id == id }?.name(locale: locale)
    }

    /// Creates the coming deliveries' orders now; the counts land in `lastRun`.
    @discardableResult
    public func runNow() async -> Bool {
        running = true
        defer { running = false }
        do {
            lastRun = try await api.send(API.runSubscriptionCycles())
            await load()
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// Creates (`plan == nil`) or edits a plan; true when saved.
    @discardableResult
    public func savePlan(_ body: SubPlanIn, plan: UUID?) async -> Bool {
        savingPlan = true
        defer { savingPlan = false }
        do {
            if let plan {
                _ = try await api.send(API.updateSubscriptionPlan(plan, body))
            } else {
                _ = try await api.send(API.createSubscriptionPlan(body))
            }
            plans = (try? await api.send(API.listSubscriptionPlans())) ?? plans
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// Archives a plan (its subscribers keep their subscriptions).
    @discardableResult
    public func archivePlan(_ plan: SubPlanOut) async -> Bool {
        busy.insert(plan.id)
        defer { busy.remove(plan.id) }
        do {
            _ = try await api.send(API.archiveSubscriptionPlan(plan.id))
            plans.removeAll { $0.id == plan.id }
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    @discardableResult
    public func act(_ sub: ShopSubscriptionOut, _ action: SubscriptionAction, until: LocalDate? = nil, reason: String? = nil) async -> Bool {
        let day = action == .skip ? SubscriptionRules.nextSkippable(sub)?.day : nil
        if action == .skip && day == nil { return false }
        busy.insert(sub.id)
        defer { busy.remove(sub.id) }
        do {
            let out = try await api.send(API.actOnSubscription(sub.id, SubscriptionActionIn(action: action, day: day, until: until, reason: reason)))
            if let i = items.firstIndex(where: { $0.id == out.id }) { items[i] = out }
            stats = try? await api.send(API.getSubscriptionStats())
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}

/// Gift cards (`/v1/gift-cards`): balance lookup by code, issue (the code is shown once), void.
@MainActor
@Observable
public final class GiftCardsModel {
    public private(set) var list: GiftListOut?
    public private(set) var checked: GiftCheckOut?
    /// The card just issued with its plain code; cleared when the sheet closes, never stored.
    public private(set) var issued: GiftIssuedOut?
    public private(set) var busy = false
    public var problem: APIError?
    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public var cards: [GiftCardOut] { list?.items ?? [] }

    public func load() async {
        do {
            list = try await api.send(API.listGiftCards())
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    public func lookup(_ code: String) async {
        guard !busy else { return }
        let clean = GiftCardRules.normalize(code)
        guard !clean.isEmpty else { return }
        busy = true
        defer { busy = false }
        do {
            checked = try await api.send(API.lookupGiftCard(GiftCheckIn(code: clean)))
            problem = nil
        } catch {
            checked = nil
            problem = APIError.from(error)
        }
    }

    @discardableResult
    public func issue(amountAgorot: Int, buyer: String?, recipient: String?, message: String?) async -> Bool {
        guard !busy else { return false }
        guard amountAgorot > 0 else { return false }
        busy = true
        defer { busy = false }
        func clean(_ s: String?) -> String? {
            let t = s?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return t.isEmpty ? nil : t
        }
        do {
            issued = try await api.send(API.issueGiftCard(GiftIssueIn(
                amountAgorot: amountAgorot, buyerName: clean(buyer), recipientName: clean(recipient), message: clean(message))))
            await load()
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    public func forgetIssued() { issued = nil }

    /// Reissues a card: the old code stops working and the balance moves to a new code, shown
    /// once in `issued` (never stored on the phone).
    @discardableResult
    public func reissue(_ card: GiftCardOut, reason: String?) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            issued = try await api.send(API.reissueGiftCard(card.id, GiftReasonIn(reason: MoneyInput.clean(reason ?? ""))))
            await load()
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
    public func clearCheck() { checked = nil }

    @discardableResult
    public func void(_ card: GiftCardOut, reason: String?) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            _ = try await api.send(API.voidGiftCard(card.id, GiftReasonIn(reason: reason)))
            await load()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}

/// One bubble of the WhatsApp simulator: the customer's message or the reply with its buttons.
public struct WaChatLine: Sendable, Hashable, Identifiable {
    public let id: UUID
    public let fromCustomer: Bool
    public let text: String
    public let buttons: [String]

    public init(fromCustomer: Bool, text: String, buttons: [String] = []) {
        self.id = UUID()
        self.fromCustomer = fromCustomer
        self.text = text
        self.buttons = buttons
    }
}

/// WhatsApp ordering: the switches (ordering, confirm by "yes", new customers), the latest
/// parsed orders, and the simulator (a customer's message → the reply they'd get; nothing saved).
@MainActor
@Observable
public final class WaOrderingModel {
    public private(set) var settings: CommerceSettingsOut?
    public private(set) var drafts: [WaDraftOut] = []
    public private(set) var saving = false
    public private(set) var chat: [WaChatLine] = []
    public private(set) var last: WaSimulateOut?
    public private(set) var simulating = false
    public var problem: APIError?
    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public var on: Bool { settings?.waOrdering ?? false }

    public func load() async {
        do {
            async let s = api.send(API.getCommerceSettings())
            async let d = api.send(API.listWaOrderDrafts())
            settings = try await s
            drafts = (try? await d) ?? []
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    public func setOn(_ value: Bool) async { await save(CommerceSettingsIn(waOrdering: value)) }
    public func setConfirmByReply(_ value: Bool) async { await save(CommerceSettingsIn(waConfirmByReply: value)) }
    public func setNewCustomers(_ value: Bool) async { await save(CommerceSettingsIn(waNewCustomers: value)) }

    private func save(_ body: CommerceSettingsIn) async {
        guard !saving else { return }
        saving = true
        defer { saving = false }
        do {
            settings = try await api.send(API.updateCommerceSettings(body))
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    /// Sends one message through the simulator (`wa_order_parse` credits). `notOrder` is the
    /// line shown when the message isn't read as an order. True when answered.
    @discardableResult
    public func simulate(_ text: String, notOrder: String) async -> Bool {
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty, !simulating else { return false }
        simulating = true
        defer { simulating = false }
        do {
            let out = try await api.send(API.simulateWaOrder(WaSimulateIn(text: String(message.prefix(1500)))))
            last = out
            chat.append(WaChatLine(fromCustomer: true, text: message))
            chat.append(WaChatLine(fromCustomer: false, text: out.reply.isEmpty ? notOrder : out.reply, buttons: out.buttons))
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    public func clearChat() {
        chat = []
        last = nil
    }
}

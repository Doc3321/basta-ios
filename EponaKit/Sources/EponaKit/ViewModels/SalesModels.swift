import Foundation
import Observation

/// Event quotes (`/v1/quotes`): the pipeline by stage, a quote's detail, sending / sharing its
/// link, the board's moves and the PDF. Building and editing a quote stays on the web.
@MainActor
@Observable
public final class QuotesModel {
    public private(set) var quotes: [QuoteCardOut] = []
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
            quotes = try await api.send(API.listQuotes())
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
        loaded = true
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

/// Invoices and receipts (`/v1/invoicing/documents`): filters, the PDF, resend, and the failed
/// state with retry (issuing runs in the background with backoff).
@MainActor
@Observable
public final class InvoicesModel {
    public private(set) var page: InvoiceDocumentsOut?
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
            page = try await api.send(API.listInvoiceDocuments(
                status: status, docType: docType, start: dates.start, end: dates.end, search: search))
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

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

/// Subscriptions (`/v1/subscriptions`): MRR and churn, the list, pause / skip / cancel.
@MainActor
@Observable
public final class SubscriptionsModel {
    public private(set) var items: [ShopSubscriptionOut] = []
    public private(set) var stats: SubscriptionStatsOut?
    public private(set) var busy: Set<UUID> = []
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
            items = try await list
            stats = try? await numbers
            problem = nil
        } catch {
            problem = APIError.from(error)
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
    public func clearCheck() { checked = nil }

    @discardableResult
    public func void(_ card: GiftCardOut, reason: String?) async -> Bool {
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

/// WhatsApp ordering: the switch and the latest parsed orders (read only).
@MainActor
@Observable
public final class WaOrderingModel {
    public private(set) var settings: CommerceSettingsOut?
    public private(set) var drafts: [WaDraftOut] = []
    public private(set) var saving = false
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

    public func setOn(_ value: Bool) async {
        saving = true
        defer { saving = false }
        do {
            settings = try await api.send(API.updateCommerceSettings(CommerceSettingsIn(waOrdering: value)))
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }
}

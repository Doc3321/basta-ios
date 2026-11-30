import Foundation
import Observation

// WP2 view models: the quote builder, the invoicing settings (business details, the provider's
// write-only credentials, the connection test), the payments screen's sales and coupons tabs,
// and the Pay by QR gateway. Each mirrors its web screen; the API checks every call.

// MARK: the quote builder

/// Builds a new quote or edits one (`QuoteBuilder.tsx`): the event, the customer (with repeat
/// customer lookup), lines from the catalog or free, fees, deposit, terms, photos, templates and
/// "describe the event" (AI, catalog items only). Totals are shown live; the server's are saved.
@MainActor
@Observable
public final class QuoteBuilderModel {
    public enum Busy: Sendable, Hashable { case save, draft, template, photo }

    public let quoteID: UUID?
    public private(set) var status: QuoteStatus
    public var title = ""
    public var clientId: UUID?
    public var contactName = ""
    public var contactPhone = ""
    public var contactEmail = ""
    public var companyName = ""
    public var companyVatId = ""
    public var eventType: EventType = .wedding
    public var eventDate: LocalDate?
    public var eventTime: String?
    public var venue = ""
    public var intro = ""
    public var lines: [DraftLine] = []
    public var delivery = ""
    public var setup = ""
    public var discount = ""
    public var inclusive = true
    public var depositPct = "30"
    public var terms = ""
    public var validUntil: LocalDate?
    public private(set) var photos: [QuotePhotoOut] = []
    /// A new quote's starting template (the server copies its lines and terms).
    public var templateId: UUID?
    public private(set) var templates: [QuoteTemplateOut] = []
    public private(set) var products: [WP2CatalogProduct] = []
    /// VAT in basis points: 0 for an exempt dealer, 18% until the settings say otherwise.
    public private(set) var rateBps = 1800
    public private(set) var busy: Busy?
    public var titleMissing = false
    public var linesMissing = false
    public var problem: APIError?
    private let locale: String
    private let api: APIClient

    public static let maxPhotos = 6

    public init(api: APIClient, quote: QuoteOut? = nil, today: LocalDate = JerusalemTime.today()) {
        self.api = api
        quoteID = quote?.id
        status = quote?.status ?? .draft
        locale = quote?.locale ?? "he"
        validUntil = JerusalemTime.adding(days: 14, to: today)
        if let quote { fill(quote) }
    }

    private func fill(_ q: QuoteOut) {
        title = q.title
        clientId = q.clientId
        contactName = q.contactName
        contactPhone = QuoteBuilderRules.localPhone(q.contactPhone)
        contactEmail = q.contactEmail ?? ""
        companyName = q.companyName ?? ""
        companyVatId = q.companyVatId ?? ""
        eventType = q.eventType == .unknown ? .other : q.eventType
        eventDate = q.eventDate
        eventTime = q.eventTime
        venue = q.venue ?? ""
        intro = q.intro ?? ""
        lines = q.lines.map(DraftLine.init)
        delivery = MoneyInput.text(q.deliveryFeeAgorot)
        setup = MoneyInput.text(q.setupFeeAgorot)
        discount = MoneyInput.text(q.discountAgorot)
        inclusive = q.pricesIncludeVat ?? true
        depositPct = String(q.depositPct ?? 30)
        terms = q.terms ?? ""
        validUntil = q.validUntil
        photos = q.photos ?? []
        if let rate = q.vatRateBps { rateBps = rate }
    }

    public var isNew: Bool { quoteID == nil }
    public var editable: Bool { isNew || QuoteBuilderRules.editable(status) }
    public var canAddPhoto: Bool { photos.count < Self.maxPhotos && busy != .photo }

    /// Templates, the VAT rate and the catalog; each read stands alone (a missing permission
    /// only hides its part).
    public func load() async {
        async let t = api.send(API.listQuoteTemplates())
        async let s = api.send(API.getInvoicingSettings())
        async let p = api.send(API.listCatalogProductsWP2())
        if let list = try? await t { templates = list }
        if let settings = try? await s {
            rateBps = settings.businessKind == .exempt ? 0 : settings.rules.vatRateBps
        }
        if let list = try? await p { products = list.filter { $0.archived != true } }
    }

    // MARK: the form

    public var body: QuoteIn {
        var b = QuoteIn(title: title.trimmingCharacters(in: .whitespacesAndNewlines))
        b.clientId = clientId
        b.contactName = contactName.trimmingCharacters(in: .whitespacesAndNewlines)
        b.contactPhone = MoneyInput.clean(contactPhone)
        b.contactEmail = MoneyInput.clean(contactEmail)
        b.companyName = MoneyInput.clean(companyName)
        b.companyVatId = MoneyInput.clean(companyVatId)
        b.eventType = eventType
        b.eventDate = eventDate
        b.eventTime = eventTime
        b.venue = MoneyInput.clean(venue)
        b.intro = MoneyInput.clean(intro)
        b.lines = lines.compactMap { $0.quoteLine }
        b.deliveryFeeAgorot = MoneyInput.agorot(delivery)
        b.setupFeeAgorot = MoneyInput.agorot(setup)
        b.discountAgorot = MoneyInput.agorot(discount)
        b.pricesIncludeVat = rateBps == 0 ? true : inclusive
        b.depositPct = min(100, max(0, Int(depositPct) ?? 0))
        b.terms = MoneyInput.clean(terms)
        b.validUntil = validUntil
        b.photoIds = photos.map(\.id)
        b.locale = locale == "en" ? "en" : "he"
        return b
    }

    public var totals: QuoteTotals {
        let b = body
        return QuoteTotals.compute(
            lines: b.lines ?? [], delivery: b.deliveryFeeAgorot ?? 0, setup: b.setupFeeAgorot ?? 0,
            discount: b.discountAgorot ?? 0, inclusive: b.pricesIncludeVat ?? true, rateBps: rateBps,
            depositPct: b.depositPct ?? 0)
    }

    public func addLine(_ line: DraftLine = DraftLine()) { lines.append(line) }

    public func add(_ product: WP2CatalogProduct, locale: String) {
        lines.append(DraftLine(
            productId: product.id, description: product.name(locale: locale), price: MoneyInput.text(product.priceAgorot)))
        linesMissing = false
    }

    public func removeLines(at offsets: IndexSet) {
        for i in offsets.sorted(by: >) where lines.indices.contains(i) { lines.remove(at: i) }
    }

    public func moveLines(from source: IndexSet, to destination: Int) {
        var copy = lines
        let moving = source.sorted().compactMap { copy.indices.contains($0) ? copy[$0] : nil }
        for i in source.sorted(by: >) where copy.indices.contains(i) { copy.remove(at: i) }
        let before = source.filter { $0 < destination }.count
        let at = min(max(0, destination - before), copy.count)
        copy.insert(contentsOf: moving, at: at)
        lines = copy
    }

    /// Fills the customer's details from an earlier quote.
    public func pick(_ customer: QuoteCustomerOut) {
        clientId = customer.clientId
        contactName = customer.contactName
        contactPhone = QuoteBuilderRules.localPhone(customer.contactPhone)
        contactEmail = customer.contactEmail ?? ""
        companyName = customer.companyName ?? ""
        companyVatId = customer.companyVatId ?? ""
    }

    public func customers(_ query: String) async -> [QuoteCustomerOut] {
        do {
            let out = try await api.send(API.listQuoteCustomers(query: query))
            return out
        } catch {
            problem = APIError.from(error)
            return []
        }
    }

    // MARK: actions

    /// Saves (create or replace). Returns the saved quote, nil when refused or invalid.
    public func save() async -> QuoteOut? {
        let b = body
        titleMissing = b.title.isEmpty
        linesMissing = templateId == nil && (b.lines ?? []).isEmpty
        guard !titleMissing, !linesMissing, busy == nil else { return nil }
        busy = .save
        defer { busy = nil }
        do {
            let out: QuoteOut
            if let quoteID {
                out = try await api.send(API.updateQuote(quoteID, b))
            } else {
                out = try await api.send(API.createQuote(QuoteCreateIn(b, templateId: templateId)))
            }
            status = out.status
            problem = nil
            return out
        } catch {
            problem = APIError.from(error)
            return nil
        }
    }

    /// "Describe the event": adds the drafted catalog lines, fills an empty title and the event
    /// type. Returns how many lines were added (nil on a refusal).
    public func draft(description: String, budget: String) async -> Int? {
        let text = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 5, busy == nil else { return nil }
        busy = .draft
        defer { busy = nil }
        let cap = Money.parse(budget)
        do {
            let out = try await api.send(API.draftQuoteLines(QuoteDraftIn(description: String(text.prefix(2000)), budgetAgorot: cap)))
            if title.trimmingCharacters(in: .whitespaces).isEmpty { title = out.title }
            if out.eventType != .unknown { eventType = out.eventType }
            lines.append(contentsOf: out.lines.map(DraftLine.init))
            if !out.lines.isEmpty { linesMissing = false }
            problem = nil
            return out.lines.count
        } catch {
            problem = APIError.from(error)
            return nil
        }
    }

    /// Saves the quote (or, before it's saved, the form) as a template.
    @discardableResult
    public func saveTemplate(name: String) async -> Bool {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, busy == nil else { return false }
        busy = .template
        defer { busy = nil }
        let input = quoteID == nil
            ? QuoteTemplateIn(name: String(clean.prefix(120)), quoteId: nil, data: body)
            : QuoteTemplateIn(name: String(clean.prefix(120)), quoteId: quoteID, data: nil)
        do {
            let out = try await api.send(API.createQuoteTemplate(input))
            templates.insert(out, at: 0)
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    @discardableResult
    public func deleteTemplate(_ template: QuoteTemplateOut) async -> Bool {
        do {
            _ = try await api.send(API.deleteQuoteTemplate(template.id))
            templates.removeAll { $0.id == template.id }
            if templateId == template.id { templateId = nil }
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// Uploads a photo (purpose `quote_photo`); it joins the quote on the next save.
    @discardableResult
    public func addPhoto(_ jpeg: Data) async -> Bool {
        guard canAddPhoto else { return false }
        busy = .photo
        defer { busy = nil }
        do {
            let file = try await api.send(API.uploadFile(jpeg, purpose: "quote_photo"))
            photos.append(QuotePhotoOut(id: file.id, status: "processing", url: nil))
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    public func removePhoto(_ photo: QuotePhotoOut) { photos.removeAll { $0.id == photo.id } }
}

// MARK: invoicing settings

/// The invoicing settings (`SettingsPanel.tsx`): the business on documents, automatic issuing,
/// and the provider. Credentials are write-only: typed, sent once, cleared from memory, never
/// read back (the screen shows only "connected" and the API's hint).
@MainActor
@Observable
public final class InvoicingSettingsModel {
    public enum Busy: Sendable, Hashable { case save, connect, disconnect, test }

    public private(set) var settings: InvoicingSettingsOut?
    public var businessKind: BusinessKind = .licensed
    public var legalName = ""
    public var vatId = ""
    public var address = ""
    public var phone = ""
    public var email = ""
    public var footer = ""
    public var autoMode: InvoiceAutoMode = .off
    public var pricesIncludeVat = true
    public var sendToCustomer = true
    /// The provider being connected and its credentials as typed (never prefilled).
    public var provider: InvoiceProvider = .morning
    public var key = ""
    public var secret = ""
    public var sandbox = false
    public private(set) var test: ConnectionTestOut?
    public private(set) var busy: Busy?
    public var notice: Busy?
    public var problem: APIError?
    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        do {
            adopt(try await api.send(API.getInvoicingSettings()))
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    private func adopt(_ s: InvoicingSettingsOut) {
        settings = s
        businessKind = s.businessKind == .unknown ? .licensed : s.businessKind
        legalName = s.legalName ?? ""
        vatId = s.vatId ?? ""
        address = s.address ?? ""
        phone = s.phone ?? ""
        email = s.email ?? ""
        footer = s.footerNote ?? ""
        autoMode = s.autoMode == .unknown ? .off : s.autoMode
        pricesIncludeVat = s.pricesIncludeVat
        sendToCustomer = s.sendToCustomer
        provider = s.provider == .icount ? .icount : .morning
        sandbox = s.sandbox
    }

    public var dirty: Bool {
        guard let s = settings else { return false }
        return businessKind != s.businessKind || legalName != (s.legalName ?? "") || vatId != (s.vatId ?? "")
            || address != (s.address ?? "") || phone != (s.phone ?? "") || email != (s.email ?? "")
            || footer != (s.footerNote ?? "") || autoMode != s.autoMode || pricesIncludeVat != s.pricesIncludeVat
            || sendToCustomer != s.sendToCustomer
    }

    /// The provider needs a secret too (Morning); iCount takes a token only.
    public var needsSecret: Bool { provider == .morning }
    public var canConnect: Bool {
        key.trimmingCharacters(in: .whitespaces).count >= 4 && (!needsSecret || !secret.trimmingCharacters(in: .whitespaces).isEmpty) && busy == nil
    }

    @discardableResult
    public func save() async -> InvoicingSettingsOut? {
        guard busy == nil else { return nil }
        busy = .save
        defer { busy = nil }
        var body = InvoicingSettingsIn(businessKind: businessKind)
        body.legalName = MoneyInput.clean(legalName)
        body.vatId = MoneyInput.clean(vatId)
        body.address = MoneyInput.clean(address)
        body.phone = MoneyInput.clean(phone)
        body.email = MoneyInput.clean(email)
        body.footerNote = MoneyInput.clean(footer)
        body.autoMode = autoMode
        body.pricesIncludeVat = businessKind == .exempt ? true : pricesIncludeVat
        body.sendToCustomer = sendToCustomer
        do {
            let out = try await api.send(API.updateInvoicingSettings(body))
            adopt(out)
            notice = .save
            problem = nil
            return out
        } catch {
            problem = APIError.from(error)
            return nil
        }
    }

    /// Sends the credentials once; the typed key and secret are cleared either way.
    @discardableResult
    public func connect() async -> Bool {
        guard canConnect else { return false }
        busy = .connect
        defer {
            busy = nil
            key = ""
            secret = ""
        }
        let body = InvoicingCredentialsIn(
            provider: provider, key: key.trimmingCharacters(in: .whitespacesAndNewlines),
            secret: needsSecret ? secret.trimmingCharacters(in: .whitespacesAndNewlines) : nil, sandbox: needsSecret && sandbox)
        do {
            adopt(try await api.send(API.setInvoicingCredentials(body)))
            test = nil
            notice = .connect
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    @discardableResult
    public func disconnect() async -> Bool {
        guard busy == nil else { return false }
        busy = .disconnect
        defer { busy = nil }
        do {
            adopt(try await api.send(API.clearInvoicingCredentials()))
            test = nil
            notice = .disconnect
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    public func runTest() async {
        guard busy == nil else { return }
        busy = .test
        defer { busy = nil }
        do {
            test = try await api.send(API.testInvoicingConnection())
            if let s = try? await api.send(API.getInvoicingSettings()) { settings = s }
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }
}

// MARK: the payments tabs

/// "מכירות" (`SalesPanel.tsx`): revenue, net after fees, MRR, coupon discounts, by day, by
/// product, challenges with their leaderboard, coupons used.
@MainActor
@Observable
public final class SalesSummaryModel {
    public static let ranges = [7, 30, 90]
    public private(set) var summary: SalesOut?
    public var days = 30
    public private(set) var board: LeaderboardOut?
    public private(set) var loadingBoard = false
    public var problem: APIError?
    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        do {
            summary = try await api.send(API.getSalesSummary(days: days))
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    public func leaderboard(_ challenge: ChallengeStat) async {
        board = nil
        loadingBoard = true
        defer { loadingBoard = false }
        do {
            board = try await api.send(API.getChallengeLeaderboard(challenge.productId))
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    public var maxDayRevenue: Int { max(1, summary?.byDay.map(\.revenueAgorot).max() ?? 1) }
}

/// "קופונים" (`CouponsPanel.tsx`): the codes with their use, create and edit.
@MainActor
@Observable
public final class CouponsModel {
    public private(set) var coupons: [CouponOut]?
    public private(set) var products: [ProductOut] = []
    public private(set) var saving = false
    public var problem: APIError?
    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        do {
            async let p = api.send(API.listSellableProducts())
            coupons = try await api.send(API.listCoupons())
            products = (try? await p) ?? products
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    public func productName(_ id: UUID?) -> String? {
        guard let id else { return nil }
        return products.first { $0.id == id }?.name
    }

    /// Creates (`coupon == nil`) or replaces a coupon; true when saved.
    @discardableResult
    public func save(_ body: CouponIn, coupon: UUID?) async -> Bool {
        saving = true
        defer { saving = false }
        do {
            if let coupon {
                _ = try await api.send(API.updateCoupon(coupon, body))
            } else {
                _ = try await api.send(API.createCoupon(body))
            }
            coupons = try? await api.send(API.listCoupons())
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}

// MARK: the Pay by QR gateway

/// The gateway card (`PaymentSettings.tsx::GatewayCard`): state, provider, its credential fields
/// (write-only: typed, sent once, cleared, never shown again), sandbox, test, disconnect.
@MainActor
@Observable
public final class GatewayModel {
    public enum Busy: Sendable, Hashable { case save, test, disconnect }

    public private(set) var gateway: GatewayOut?
    public var provider: GatewayProvider = .payplus
    public var fields: [String: String] = [:]
    public var sandbox = false
    public private(set) var test: GatewayTestOut?
    public private(set) var busy: Busy?
    public var notice: Busy?
    public var problem: APIError?
    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        do {
            adopt(try await api.send(API.getPaymentGateway()))
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    private func adopt(_ g: GatewayOut) {
        gateway = g
        if GatewayRules.connectable.contains(g.provider) { provider = g.provider }
        sandbox = g.sandbox
    }

    /// The fields the chosen provider needs (as the API lists them).
    public var keys: [String] {
        let listed = gateway?.fields(for: provider) ?? []
        return listed.isEmpty ? GatewayRules.defaultFields(provider) : listed
    }

    public var canSave: Bool { GatewayRules.complete(fields, for: keys) != nil && busy == nil }

    public func choose(_ next: GatewayProvider) {
        provider = next
        fields = [:]
    }

    @discardableResult
    public func save() async -> Bool {
        guard let typed = GatewayRules.complete(fields, for: keys), busy == nil else { return false }
        busy = .save
        defer {
            busy = nil
            fields = [:]
        }
        do {
            adopt(try await api.send(API.setPaymentGatewayCredentials(GatewayCredentialsIn(provider: provider, fields: typed, sandbox: sandbox))))
            test = nil
            notice = .save
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    public func runTest() async {
        guard busy == nil else { return }
        busy = .test
        defer { busy = nil }
        do {
            test = try await api.send(API.testPaymentGateway())
            if let g = try? await api.send(API.getPaymentGateway()) { gateway = g }
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    @discardableResult
    public func disconnect() async -> Bool {
        guard busy == nil else { return false }
        busy = .disconnect
        defer { busy = nil }
        do {
            adopt(try await api.send(API.clearPaymentGatewayCredentials()))
            test = nil
            notice = .disconnect
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}

import Foundation

// The quote builder (`app/modules/quotes`), manual documents, credit notes and invoicing settings
// (`app/modules/invoicing`), subscription plans and the WhatsApp ordering simulator
// (`app/modules/commerce`), the payments screen's sales summary and coupons
// (`app/modules/payments`), and the Pay by QR gateway (`payment_proof/gateway.py`).

// MARK: quote builder

/// A photo on a quote ("השראה"): the file id, its signed link once the scan passed.
/// spec: QuotePhotoOut
public struct QuotePhotoOut: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public let status: String
    public let url: String?

    enum CodingKeys: String, CodingKey, CaseIterable { case id, status, url }
}

/// spec: QuoteLineIn
public struct QuoteLineIn: Codable, Sendable, Hashable {
    public var description: String
    public var details: String?
    public var productId: UUID?
    public var quantity: Int
    public var unitAgorot: Int

    public init(description: String, details: String? = nil, productId: UUID? = nil, quantity: Int, unitAgorot: Int) {
        self.description = description
        self.details = details
        self.productId = productId
        self.quantity = quantity
        self.unitAgorot = unitAgorot
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case description, details
        case productId = "product_id"
        case quantity
        case unitAgorot = "unit_agorot"
    }
}

/// A quote as saved by `PUT /v1/quotes/{id}` (every field is replaced; `nil` = the default).
/// spec: QuoteIn
public struct QuoteIn: Codable, Sendable, Hashable {
    public var clientId: UUID?
    public var companyName: String?
    public var companyVatId: String?
    public var contactEmail: String?
    public var contactName: String?
    public var contactPhone: String?
    public var deliveryFeeAgorot: Int?
    public var depositPct: Int?
    public var discountAgorot: Int?
    public var eventDate: LocalDate?
    public var eventTime: String?
    public var eventType: EventType?
    public var intro: String?
    public var lines: [QuoteLineIn]?
    public var locale: String?
    public var photoIds: [UUID]?
    public var pricesIncludeVat: Bool?
    public var setupFeeAgorot: Int?
    public var terms: String?
    public var title: String
    public var validUntil: LocalDate?
    public var venue: String?

    public init(title: String) { self.title = title }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case clientId = "client_id"
        case companyName = "company_name"
        case companyVatId = "company_vat_id"
        case contactEmail = "contact_email"
        case contactName = "contact_name"
        case contactPhone = "contact_phone"
        case deliveryFeeAgorot = "delivery_fee_agorot"
        case depositPct = "deposit_pct"
        case discountAgorot = "discount_agorot"
        case eventDate = "event_date"
        case eventTime = "event_time"
        case eventType = "event_type"
        case intro, lines, locale
        case photoIds = "photo_ids"
        case pricesIncludeVat = "prices_include_vat"
        case setupFeeAgorot = "setup_fee_agorot"
        case terms, title
        case validUntil = "valid_until"
        case venue
    }
}

/// A new quote (`POST /v1/quotes`): the same fields, plus the template it starts from.
/// spec: QuoteCreateIn
public struct QuoteCreateIn: Codable, Sendable, Hashable {
    public var clientId: UUID?
    public var companyName: String?
    public var companyVatId: String?
    public var contactEmail: String?
    public var contactName: String?
    public var contactPhone: String?
    public var deliveryFeeAgorot: Int?
    public var depositPct: Int?
    public var discountAgorot: Int?
    public var eventDate: LocalDate?
    public var eventTime: String?
    public var eventType: EventType?
    public var intro: String?
    public var lines: [QuoteLineIn]?
    public var locale: String?
    public var photoIds: [UUID]?
    public var pricesIncludeVat: Bool?
    public var setupFeeAgorot: Int?
    public var templateId: UUID?
    public var terms: String?
    public var title: String
    public var validUntil: LocalDate?
    public var venue: String?

    public init(_ quote: QuoteIn, templateId: UUID?) {
        clientId = quote.clientId
        companyName = quote.companyName
        companyVatId = quote.companyVatId
        contactEmail = quote.contactEmail
        contactName = quote.contactName
        contactPhone = quote.contactPhone
        deliveryFeeAgorot = quote.deliveryFeeAgorot
        depositPct = quote.depositPct
        discountAgorot = quote.discountAgorot
        eventDate = quote.eventDate
        eventTime = quote.eventTime
        eventType = quote.eventType
        intro = quote.intro
        lines = quote.lines
        locale = quote.locale
        photoIds = quote.photoIds
        pricesIncludeVat = quote.pricesIncludeVat
        setupFeeAgorot = quote.setupFeeAgorot
        self.templateId = templateId
        terms = quote.terms
        title = quote.title
        validUntil = quote.validUntil
        venue = quote.venue
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case clientId = "client_id"
        case companyName = "company_name"
        case companyVatId = "company_vat_id"
        case contactEmail = "contact_email"
        case contactName = "contact_name"
        case contactPhone = "contact_phone"
        case deliveryFeeAgorot = "delivery_fee_agorot"
        case depositPct = "deposit_pct"
        case discountAgorot = "discount_agorot"
        case eventDate = "event_date"
        case eventTime = "event_time"
        case eventType = "event_type"
        case intro, lines, locale
        case photoIds = "photo_ids"
        case pricesIncludeVat = "prices_include_vat"
        case setupFeeAgorot = "setup_fee_agorot"
        case templateId = "template_id"
        case terms, title
        case validUntil = "valid_until"
        case venue
    }
}

/// A repeat customer from earlier quotes (`GET /v1/quotes/customers?q=`).
/// spec: QuoteCustomerOut
public struct QuoteCustomerOut: Codable, Sendable, Hashable {
    public let clientId: UUID?
    public let companyName: String?
    public let companyVatId: String?
    public let contactEmail: String?
    public let contactName: String
    public let contactPhone: String?
    public let lastEventDate: LocalDate?
    public let quotes: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case clientId = "client_id"
        case companyName = "company_name"
        case companyVatId = "company_vat_id"
        case contactEmail = "contact_email"
        case contactName = "contact_name"
        case contactPhone = "contact_phone"
        case lastEventDate = "last_event_date"
        case quotes
    }
}

/// "Describe the event" (`quote_draft` credits): catalog items only, catalog prices.
/// spec: QuoteDraftIn
public struct QuoteDraftIn: Codable, Sendable, Hashable {
    public var budgetAgorot: Int?
    public var description: String

    public init(description: String, budgetAgorot: Int?) {
        self.description = description
        self.budgetAgorot = budgetAgorot
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case budgetAgorot = "budget_agorot"
        case description
    }
}

/// spec: QuoteDraftOut
public struct QuoteDraftOut: Codable, Sendable, Hashable {
    public let eventType: EventType
    public let lines: [QuoteLineOut]
    public let note: String?
    public let title: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case eventType = "event_type"
        case lines, note, title
    }
}

/// An accepted quote's job (`GET /v1/quotes/fulfilments`): the day, time and place to deliver.
/// spec: QuoteFulfilmentOut
public struct QuoteFulfilmentOut: Codable, Sendable, Hashable, Identifiable {
    public let day: LocalDate?
    public let id: UUID
    public let items: [[String: JSONValue]]
    public let quoteId: UUID
    public let quoteNumber: Int
    public let status: String
    public let time: String?
    public let title: String
    public let venue: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case day, id, items
        case quoteId = "quote_id"
        case quoteNumber = "quote_number"
        case status, time, title, venue
    }
}

/// spec: QuoteTemplateOut
public struct QuoteTemplateOut: Codable, Sendable, Hashable, Identifiable {
    public let createdAt: Date
    public let eventType: EventType
    public let id: UUID
    public let lines: Int
    public let name: String
    public let totalAgorot: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case createdAt = "created_at"
        case eventType = "event_type"
        case id, lines, name
        case totalAgorot = "total_agorot"
    }
}

/// A template from a saved quote (`quoteId`) or from the builder's unsaved form (`data`).
/// spec: QuoteTemplateIn
public struct QuoteTemplateIn: Codable, Sendable, Hashable {
    public var data: QuoteIn?
    public var name: String
    public var quoteId: UUID?

    public init(name: String, quoteId: UUID?, data: QuoteIn?) {
        self.name = name
        self.quoteId = quoteId
        self.data = data
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case data, name
        case quoteId = "quote_id"
    }
}

public enum QuoteInvoiceKind: String, OpenEnum, CaseIterable {
    case deposit, final
    case unknown
    public static var unknownValue: QuoteInvoiceKind { .unknown }
}

/// spec: QuoteInvoiceIn
public struct QuoteInvoiceIn: Codable, Sendable, Hashable {
    public var kind: QuoteInvoiceKind

    public init(kind: QuoteInvoiceKind) { self.kind = kind }

    enum CodingKeys: String, CodingKey, CaseIterable { case kind }
}

// MARK: invoicing: manual documents, credit notes, settings

public enum InvoicePaymentMethod: String, OpenEnum, CaseIterable {
    case cash, card, bit, transfer, online, cheque
    case unknown
    public static var unknownValue: InvoicePaymentMethod { .unknown }

    /// The methods offered on a new document, in the web's order.
    public static var offered: [InvoicePaymentMethod] { [.cash, .card, .bit, .transfer, .online, .cheque] }
}

/// spec: DocLineIn
public struct DocLineIn: Codable, Sendable, Hashable {
    public var description: String
    public var quantity: Int
    public var unitAgorot: Int

    public init(description: String, quantity: Int, unitAgorot: Int) {
        self.description = description
        self.quantity = quantity
        self.unitAgorot = unitAgorot
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case description, quantity
        case unitAgorot = "unit_agorot"
    }
}

/// A one-off document (`POST /v1/invoicing/documents`), issued at once through the provider.
/// spec: ManualDocumentIn
public struct ManualDocumentIn: Codable, Sendable, Hashable {
    public var branchId: UUID?
    public var clientId: UUID?
    public var customerAddress: String?
    public var customerEmail: String?
    public var customerName: String
    public var customerPhone: String?
    public var customerVatId: String?
    public var docType: InvoiceDocType?
    public var lines: [DocLineIn]
    public var paymentMethod: InvoicePaymentMethod?
    public var pricesIncludeVat: Bool?
    public var remarks: String?

    public init(customerName: String, lines: [DocLineIn]) {
        self.customerName = customerName
        self.lines = lines
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case clientId = "client_id"
        case customerAddress = "customer_address"
        case customerEmail = "customer_email"
        case customerName = "customer_name"
        case customerPhone = "customer_phone"
        case customerVatId = "customer_vat_id"
        case docType = "doc_type"
        case lines
        case paymentMethod = "payment_method"
        case pricesIncludeVat = "prices_include_vat"
        case remarks
    }
}

/// spec: CreditIn
public struct CreditIn: Codable, Sendable, Hashable {
    public var reason: String?

    public init(reason: String?) { self.reason = reason }

    enum CodingKeys: String, CodingKey, CaseIterable { case reason }
}

public enum BusinessKind: String, OpenEnum, CaseIterable {
    case exempt, licensed, company
    case unknown
    public static var unknownValue: BusinessKind { .unknown }
}

public enum InvoiceAutoMode: String, OpenEnum, CaseIterable {
    case off
    case perSale = "per_sale"
    case dailySummary = "daily_summary"
    case unknown
    public static var unknownValue: InvoiceAutoMode { .unknown }
}

public enum InvoiceProvider: String, OpenEnum, CaseIterable {
    case demo, morning, icount
    case unknown
    public static var unknownValue: InvoiceProvider { .unknown }
}

/// The legal values in force today (`invoicing/rules.py`).
/// spec: InvoicingRulesOut
public struct InvoicingRulesOut: Codable, Sendable, Hashable {
    public let allocationThresholdAgorot: Int?
    public let nextThresholdAgorot: Int?
    public let nextThresholdOn: LocalDate?
    public let vatRateBps: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case allocationThresholdAgorot = "allocation_threshold_agorot"
        case nextThresholdAgorot = "next_threshold_agorot"
        case nextThresholdOn = "next_threshold_on"
        case vatRateBps = "vat_rate_bps"
    }
}

/// The business on its documents and the provider connection. The credentials are never
/// returned: only `connected` and a short `credentialsHint`.
/// spec: InvoicingSettingsOut
public struct InvoicingSettingsOut: Codable, Sendable, Hashable {
    public let address: String?
    public let allowedDocTypes: [InvoiceDocType]
    public let autoMode: InvoiceAutoMode
    public let businessKind: BusinessKind
    public let connected: Bool
    public let credentialsHint: String?
    public let email: String?
    public let footerNote: String?
    public let lastTestAt: Date?
    public let lastTestMessage: String?
    public let lastTestOk: Bool?
    public let legalName: String?
    public let phone: String?
    public let pricesIncludeVat: Bool
    public let provider: InvoiceProvider
    public let rules: InvoicingRulesOut
    public let sandbox: Bool
    public let sendToCustomer: Bool
    public let vatId: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case address
        case allowedDocTypes = "allowed_doc_types"
        case autoMode = "auto_mode"
        case businessKind = "business_kind"
        case connected
        case credentialsHint = "credentials_hint"
        case email
        case footerNote = "footer_note"
        case lastTestAt = "last_test_at"
        case lastTestMessage = "last_test_message"
        case lastTestOk = "last_test_ok"
        case legalName = "legal_name"
        case phone
        case pricesIncludeVat = "prices_include_vat"
        case provider, rules, sandbox
        case sendToCustomer = "send_to_customer"
        case vatId = "vat_id"
    }
}

/// spec: InvoicingSettingsIn
public struct InvoicingSettingsIn: Codable, Sendable, Hashable {
    public var address: String?
    public var autoMode: InvoiceAutoMode?
    public var businessKind: BusinessKind
    public var email: String?
    public var footerNote: String?
    public var legalName: String?
    public var phone: String?
    public var pricesIncludeVat: Bool?
    public var sendToCustomer: Bool?
    public var vatId: String?

    public init(businessKind: BusinessKind) { self.businessKind = businessKind }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case address
        case autoMode = "auto_mode"
        case businessKind = "business_kind"
        case email
        case footerNote = "footer_note"
        case legalName = "legal_name"
        case phone
        case pricesIncludeVat = "prices_include_vat"
        case sendToCustomer = "send_to_customer"
        case vatId = "vat_id"
    }
}

/// Write-only: the key and secret go to the API once, encrypted there, never read back.
/// spec: InvoicingCredentialsIn
public struct InvoicingCredentialsIn: Codable, Sendable, Hashable {
    public var key: String
    public var provider: InvoiceProvider
    public var sandbox: Bool?
    public var secret: String?

    public init(provider: InvoiceProvider, key: String, secret: String?, sandbox: Bool) {
        self.provider = provider
        self.key = key
        self.secret = secret
        self.sandbox = sandbox
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case key, provider, sandbox, secret }
}

/// spec: ConnectionTestOut
public struct ConnectionTestOut: Codable, Sendable, Hashable {
    public let message: String
    public let ok: Bool
    public let provider: InvoiceProvider

    enum CodingKeys: String, CodingKey, CaseIterable { case message, ok, provider }
}

// MARK: subscription plans

public enum SubFrequency: String, OpenEnum, CaseIterable {
    case weekly, biweekly, monthly
    case unknown
    public static var unknownValue: SubFrequency { .unknown }
}

public enum SubFulfilment: String, OpenEnum, CaseIterable {
    case both, pickup, delivery
    case unknown
    public static var unknownValue: SubFulfilment { .unknown }
}

public enum SubPaymentMode: String, OpenEnum, CaseIterable {
    case online
    case onDelivery = "on_delivery"
    case invoice
    case unknown
    public static var unknownValue: SubPaymentMode { .unknown }
}

/// A plan's product: one catalog product, a quantity and its chosen options (group → choices).
/// spec: SubPlanItemIn
public struct SubPlanItemIn: Codable, Sendable, Hashable {
    public var options: [String: JSONValue]?
    public var productId: UUID
    public var quantity: Int?

    public init(productId: UUID, quantity: Int, options: [String: [String]]) {
        self.productId = productId
        self.quantity = quantity
        self.options = options.mapValues { JSONValue.array($0.map(JSONValue.string)) }
    }

    /// The chosen choice keys per option group.
    public var choices: [String: [String]] {
        var out: [String: [String]] = [:]
        for (group, value) in options ?? [:] {
            if case .array(let items) = value { out[group] = items.compactMap { $0.string } }
        }
        return out
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case options
        case productId = "product_id"
        case quantity
    }
}

/// spec: SubPlanOut
public struct SubPlanOut: Codable, Sendable, Hashable, Identifiable {
    public let active: Bool?
    public let corporate: Bool?
    public let descriptionEn: String?
    public let descriptionHe: String?
    public let frequency: SubFrequency?
    public let fulfilment: SubFulfilment?
    public let id: UUID
    public let items: [SubPlanItemIn]
    public let itemsLabelEn: String
    public let itemsLabelHe: String
    public let listPriceAgorot: Int
    public let locationId: UUID?
    public let nameEn: String?
    public let nameHe: String
    public let paymentModes: [SubPaymentMode]?
    public let position: Int?
    public let priceAgorot: Int
    public let slotId: UUID?
    public let subscribers: Int
    public let weekday: Int

    public func name(locale: String) -> String {
        if locale == "en", let en = nameEn, !en.isEmpty { return en }
        return nameHe
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case active, corporate
        case descriptionEn = "description_en"
        case descriptionHe = "description_he"
        case frequency, fulfilment, id, items
        case itemsLabelEn = "items_label_en"
        case itemsLabelHe = "items_label_he"
        case listPriceAgorot = "list_price_agorot"
        case locationId = "location_id"
        case nameEn = "name_en"
        case nameHe = "name_he"
        case paymentModes = "payment_modes"
        case position
        case priceAgorot = "price_agorot"
        case slotId = "slot_id"
        case subscribers, weekday
    }
}

/// spec: SubPlanIn
public struct SubPlanIn: Codable, Sendable, Hashable {
    public var active: Bool?
    public var corporate: Bool?
    public var descriptionEn: String?
    public var descriptionHe: String?
    public var frequency: SubFrequency?
    public var fulfilment: SubFulfilment?
    public var items: [SubPlanItemIn]
    public var locationId: UUID?
    public var nameEn: String?
    public var nameHe: String
    public var paymentModes: [SubPaymentMode]?
    public var position: Int?
    public var priceAgorot: Int
    public var slotId: UUID?
    public var weekday: Int

    public init(nameHe: String, items: [SubPlanItemIn], priceAgorot: Int, weekday: Int) {
        self.nameHe = nameHe
        self.items = items
        self.priceAgorot = priceAgorot
        self.weekday = weekday
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case active, corporate
        case descriptionEn = "description_en"
        case descriptionHe = "description_he"
        case frequency, fulfilment, items
        case locationId = "location_id"
        case nameEn = "name_en"
        case nameHe = "name_he"
        case paymentModes = "payment_modes"
        case position
        case priceAgorot = "price_agorot"
        case slotId = "slot_id"
        case weekday
    }
}

/// "יצירת הזמנות עכשיו" (`POST /v1/subscriptions/run`).
/// spec: SubRunOut
public struct SubRunOut: Codable, Sendable, Hashable {
    public let created: Int
    public let failed: Int

    enum CodingKeys: String, CodingKey, CaseIterable { case created, failed }
}

/// A catalog product as the plan editor needs it: names, price and option groups. Read from
/// `GET /v1/shop/products` (`ShopProductOut`, a subset; not spec-annotated because the shop's
/// own product model owns that schema).
public struct WP2CatalogProduct: Codable, Sendable, Hashable, Identifiable {
    public let archived: Bool?
    public let id: UUID
    public let nameEn: String?
    public let nameHe: String
    public let options: [WP2OptionGroup]?
    public let priceAgorot: Int

    public func name(locale: String) -> String {
        if locale == "en", let en = nameEn, !en.isEmpty { return en }
        return nameHe
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case archived, id
        case nameEn = "name_en"
        case nameHe = "name_he"
        case options
        case priceAgorot = "price_agorot"
    }
}

/// A product's option group (`ShopOptionGroupIn`, subset).
public struct WP2OptionGroup: Codable, Sendable, Hashable, Identifiable {
    public let choices: [WP2OptionChoice]
    public let key: String
    public let nameEn: String?
    public let nameHe: String

    public var id: String { key }

    public func name(locale: String) -> String {
        if locale == "en", let en = nameEn, !en.isEmpty { return en }
        return nameHe
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case choices, key
        case nameEn = "name_en"
        case nameHe = "name_he"
    }
}

/// An option group's choice (`ShopChoiceIn`, subset).
public struct WP2OptionChoice: Codable, Sendable, Hashable, Identifiable {
    public let key: String
    public let nameEn: String?
    public let nameHe: String

    public var id: String { key }

    public func name(locale: String) -> String {
        if locale == "en", let en = nameEn, !en.isEmpty { return en }
        return nameHe
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case key
        case nameEn = "name_en"
        case nameHe = "name_he"
    }
}

// MARK: WhatsApp ordering simulator

/// spec: WaSimulateIn
public struct WaSimulateIn: Codable, Sendable, Hashable {
    public var text: String

    public init(text: String) { self.text = text }

    enum CodingKeys: String, CodingKey, CaseIterable { case text }
}

/// spec: WaParsedItemOut
public struct WaParsedItemOut: Codable, Sendable, Hashable {
    public let options: [String]
    public let phrase: String
    public let quantity: Int

    enum CodingKeys: String, CodingKey, CaseIterable { case options, phrase, quantity }
}

/// What the model read from the message (phrases only; prices come from the shop).
/// spec: WaParsedOut
public struct WaParsedOut: Codable, Sendable, Hashable {
    public let address: String
    public let cardMessage: String
    public let date: String
    public let fulfilment: String
    public let isOrder: Bool
    public let items: [WaParsedItemOut]
    public let language: String
    public let place: String
    public let time: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case address
        case cardMessage = "card_message"
        case date, fulfilment
        case isOrder = "is_order"
        case items, language, place, time
    }
}

/// The reply a customer would get, without saving anything (`POST /v1/commerce/wa-ordering/simulate`).
/// spec: WaSimulateOut
public struct WaSimulateOut: Codable, Sendable, Hashable {
    public let buttons: [String]
    public let cardMessage: String
    public let day: LocalDate?
    public let deliveryFeeAgorot: Int
    public let fulfilment: String?
    public let lines: [WaOrderLineOut]
    public let outcome: String
    public let parsed: WaParsedOut
    public let place: String
    public let reason: String
    public let reply: String
    public let subtotalAgorot: Int
    public let totalAgorot: Int
    public let windowEnd: Int?
    public let windowStart: Int?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case buttons
        case cardMessage = "card_message"
        case day
        case deliveryFeeAgorot = "delivery_fee_agorot"
        case fulfilment, lines, outcome, parsed, place, reason, reply
        case subtotalAgorot = "subtotal_agorot"
        case totalAgorot = "total_agorot"
        case windowEnd = "window_end"
        case windowStart = "window_start"
    }
}

// MARK: payments: sales summary, challenges, coupons

/// spec: DaySales
public struct DaySales: Codable, Sendable, Hashable {
    public let count: Int
    public let day: LocalDate
    public let revenueAgorot: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case count, day
        case revenueAgorot = "revenue_agorot"
    }
}

/// spec: ProductSales
public struct ProductSales: Codable, Sendable, Hashable {
    public let count: Int
    public let kind: String?
    public let name: String
    public let productId: UUID?
    public let revenueAgorot: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case count, kind, name
        case productId = "product_id"
        case revenueAgorot = "revenue_agorot"
    }
}

/// spec: ChallengeStat
public struct ChallengeStat: Codable, Sendable, Hashable, Identifiable {
    public let capacity: Int?
    public let endsOn: LocalDate?
    public let name: String
    public let participants: Int
    public let productId: UUID
    public let revenueAgorot: Int
    public let startsOn: LocalDate?

    public var id: UUID { productId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case capacity
        case endsOn = "ends_on"
        case name, participants
        case productId = "product_id"
        case revenueAgorot = "revenue_agorot"
        case startsOn = "starts_on"
    }
}

/// spec: CouponStat
public struct CouponStat: Codable, Sendable, Hashable {
    public let code: String
    public let discountAgorot: Int
    public let redeemed: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case code
        case discountAgorot = "discount_agorot"
        case redeemed
    }
}

/// The payments screen's "מכירות" tab (`GET /v1/sales/summary?days=`).
/// spec: SalesOut
public struct SalesOut: Codable, Sendable, Hashable {
    public let activeSubscriptions: Int
    public let buyers: Int
    public let byDay: [DaySales]
    public let byProduct: [ProductSales]
    public let challenges: [ChallengeStat]
    public let coupons: [CouponStat]
    public let days: Int
    public let discountsAgorot: Int
    public let grossAgorot: Int
    public let mrrAgorot: Int
    public let netAgorot: Int
    public let payments: Int
    public let platformFeesAgorot: Int
    public let refundsAgorot: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case activeSubscriptions = "active_subscriptions"
        case buyers
        case byDay = "by_day"
        case byProduct = "by_product"
        case challenges, coupons, days
        case discountsAgorot = "discounts_agorot"
        case grossAgorot = "gross_agorot"
        case mrrAgorot = "mrr_agorot"
        case netAgorot = "net_agorot"
        case payments
        case platformFeesAgorot = "platform_fees_agorot"
        case refundsAgorot = "refunds_agorot"
    }
}

/// spec: StandingOut
public struct StandingOut: Codable, Sendable, Hashable {
    public let clientId: UUID?
    public let daysActive: Int
    public let me: Bool?
    public let name: String
    public let points: Int
    public let rank: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case clientId = "client_id"
        case daysActive = "days_active"
        case me, name, points, rank
    }
}

/// A challenge's leaderboard as staff see it (full names).
/// spec: LeaderboardOut
public struct LeaderboardOut: Codable, Sendable, Hashable {
    public let endsOn: LocalDate?
    public let name: String
    public let participants: Int
    public let points: [String: Int]
    public let productId: UUID
    public let standings: [StandingOut]
    public let startsOn: LocalDate?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case endsOn = "ends_on"
        case name, participants, points
        case productId = "product_id"
        case standings
        case startsOn = "starts_on"
    }
}

/// spec: CouponOut
public struct CouponOut: Codable, Sendable, Hashable, Identifiable {
    public let active: Bool?
    public let amountOffAgorot: Int?
    public let code: String
    public let expiresOn: LocalDate?
    public let id: UUID
    public let maxRedemptions: Int?
    public let percentOff: Int?
    public let productIds: [UUID]?
    public let redeemed: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case active
        case amountOffAgorot = "amount_off_agorot"
        case code
        case expiresOn = "expires_on"
        case id
        case maxRedemptions = "max_redemptions"
        case percentOff = "percent_off"
        case productIds = "product_ids"
        case redeemed
    }
}

/// spec: CouponIn
public struct CouponIn: Codable, Sendable, Hashable {
    public var active: Bool?
    public var amountOffAgorot: Int?
    public var code: String
    public var expiresOn: LocalDate?
    public var maxRedemptions: Int?
    public var percentOff: Int?
    public var productIds: [UUID]?

    public init(
        code: String, percentOff: Int?, amountOffAgorot: Int?, maxRedemptions: Int?,
        expiresOn: LocalDate?, productIds: [UUID], active: Bool
    ) {
        self.code = code
        self.percentOff = percentOff
        self.amountOffAgorot = amountOffAgorot
        self.maxRedemptions = maxRedemptions
        self.expiresOn = expiresOn
        self.productIds = productIds
        self.active = active
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case active
        case amountOffAgorot = "amount_off_agorot"
        case code
        case expiresOn = "expires_on"
        case maxRedemptions = "max_redemptions"
        case percentOff = "percent_off"
        case productIds = "product_ids"
    }
}

/// A sellable product (`GET /v1/products`) as the coupon editor's "on" picker needs it.
/// spec: ProductOut
public struct ProductOut: Codable, Sendable, Hashable, Identifiable {
    public let active: Bool?
    public let id: UUID
    public let name: String

    enum CodingKeys: String, CodingKey, CaseIterable { case active, id, name }
}

// MARK: Pay by QR gateway

public enum GatewayProvider: String, OpenEnum, CaseIterable {
    case demo, grow, payplus, cardcom
    case unknown
    public static var unknownValue: GatewayProvider { .unknown }
}

/// The gateway's state. Credentials are never returned: `connected` and `accountHint` only.
/// spec: GatewayOut
public struct GatewayOut: Codable, Sendable, Hashable {
    public let accountHint: String?
    public let connected: Bool
    public let demo: Bool
    public let lastTestAt: Date?
    public let lastTestMessage: String?
    public let lastTestOk: Bool?
    public let provider: GatewayProvider
    /// Provider → the credential fields it needs.
    public let requiredFields: [String: JSONValue]
    public let sandbox: Bool

    /// The fields one provider needs, as the API lists them.
    public func fields(for provider: GatewayProvider) -> [String] {
        guard case .array(let items) = requiredFields[provider.rawValue] ?? .null else { return [] }
        return items.compactMap { $0.string }
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case accountHint = "account_hint"
        case connected, demo
        case lastTestAt = "last_test_at"
        case lastTestMessage = "last_test_message"
        case lastTestOk = "last_test_ok"
        case provider
        case requiredFields = "required_fields"
        case sandbox
    }
}

/// Write-only: sent once, encrypted by the API, never read back.
/// spec: GatewayCredentialsIn
public struct GatewayCredentialsIn: Codable, Sendable, Hashable {
    public var fields: [String: String]
    public var provider: GatewayProvider
    public var sandbox: Bool?

    public init(provider: GatewayProvider, fields: [String: String], sandbox: Bool) {
        self.provider = provider
        self.fields = fields
        self.sandbox = sandbox
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case fields, provider, sandbox }
}

/// spec: GatewayTestOut
public struct GatewayTestOut: Codable, Sendable, Hashable {
    public let message: String
    public let ok: Bool
    public let provider: String

    enum CodingKeys: String, CodingKey, CaseIterable { case message, ok, provider }
}

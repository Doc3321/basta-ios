import Foundation

// Event quotes (`app/modules/quotes`), invoices (`app/modules/invoicing`), and commerce plus
// (`app/modules/commerce`: subscriptions, gift cards, WhatsApp ordering).

// MARK: quotes

public enum QuoteStatus: String, OpenEnum, CaseIterable {
    case draft, sent, viewed, accepted
    case depositPaid = "deposit_paid"
    case scheduled, delivered, closed, declined, expired
    case unknown
    public static var unknownValue: QuoteStatus { .unknown }
}

public enum EventType: String, OpenEnum, CaseIterable {
    case wedding
    case barMitzvah = "bar_mitzvah"
    case conference, office, hotel, `private`, other
    case unknown
    public static var unknownValue: EventType { .unknown }
}

/// spec: QuoteCardOut
public struct QuoteCardOut: Codable, Sendable, Hashable, Identifiable {
    public let changeRequest: String?
    public let companyName: String?
    public let contactName: String
    public let depositAgorot: Int
    public let eventDate: LocalDate?
    public let eventType: EventType
    public let id: UUID
    public let number: Int
    public let sentAt: Date?
    public var status: QuoteStatus
    public let title: String
    public let totalAgorot: Int
    public let updatedAt: Date
    public let venue: String?
    public let viewedAt: Date?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case changeRequest = "change_request"
        case companyName = "company_name"
        case contactName = "contact_name"
        case depositAgorot = "deposit_agorot"
        case eventDate = "event_date"
        case eventType = "event_type"
        case id, number
        case sentAt = "sent_at"
        case status, title
        case totalAgorot = "total_agorot"
        case updatedAt = "updated_at"
        case venue
        case viewedAt = "viewed_at"
    }
}

/// spec: QuoteOut
public struct QuoteOut: Codable, Sendable, Hashable, Identifiable {
    public let acceptedAt: Date?
    public let acceptedName: String?
    public let changeRequest: String?
    public let clientId: UUID?
    public let companyName: String?
    public let companyVatId: String?
    public let contactEmail: String?
    public let contactName: String
    public let contactPhone: String?
    public let deliveryFeeAgorot: Int
    public let depositAgorot: Int
    public let depositDocumentId: UUID?
    public let depositPaidAt: Date?
    public let depositPct: Int?
    public let discountAgorot: Int
    public let eventDate: LocalDate?
    public let eventTime: String?
    public let eventType: EventType
    public let events: [QuoteEventOut]
    public let finalDocumentId: UUID?
    public let id: UUID
    public let intro: String?
    public let lines: [QuoteLineOut]
    public let linkExpiresAt: Date?
    public let locale: String?
    public let netAgorot: Int
    public let number: Int
    public let photos: [QuotePhotoOut]?
    public let pricesIncludeVat: Bool?
    public let publicPath: String?
    public let sentAt: Date?
    public let setupFeeAgorot: Int
    public let status: QuoteStatus
    public let terms: String?
    public let title: String
    public let totalAgorot: Int
    public let validUntil: LocalDate?
    public let vatAgorot: Int
    public let vatRateBps: Int?
    public let venue: String?
    public let viewedAt: Date?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case acceptedAt = "accepted_at"
        case acceptedName = "accepted_name"
        case changeRequest = "change_request"
        case clientId = "client_id"
        case companyName = "company_name"
        case companyVatId = "company_vat_id"
        case contactEmail = "contact_email"
        case contactName = "contact_name"
        case contactPhone = "contact_phone"
        case deliveryFeeAgorot = "delivery_fee_agorot"
        case depositAgorot = "deposit_agorot"
        case depositDocumentId = "deposit_document_id"
        case depositPaidAt = "deposit_paid_at"
        case depositPct = "deposit_pct"
        case discountAgorot = "discount_agorot"
        case eventDate = "event_date"
        case eventTime = "event_time"
        case eventType = "event_type"
        case events
        case finalDocumentId = "final_document_id"
        case id, intro, lines
        case linkExpiresAt = "link_expires_at"
        case locale
        case netAgorot = "net_agorot"
        case number, photos
        case pricesIncludeVat = "prices_include_vat"
        case publicPath = "public_path"
        case sentAt = "sent_at"
        case setupFeeAgorot = "setup_fee_agorot"
        case status, terms, title
        case totalAgorot = "total_agorot"
        case validUntil = "valid_until"
        case vatAgorot = "vat_agorot"
        case vatRateBps = "vat_rate_bps"
        case venue
        case viewedAt = "viewed_at"
    }
}

/// spec: QuoteEventOut
public struct QuoteEventOut: Codable, Sendable, Hashable {
    public let createdAt: Date
    public let kind: String
    public let note: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case createdAt = "created_at"
        case kind, note
    }
}

/// spec: QuoteLineOut
public struct QuoteLineOut: Codable, Sendable, Hashable {
    public let description: String
    public let details: String?
    public let productId: UUID?
    public let quantity: Int
    public let totalAgorot: Int
    public let unitAgorot: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case description, details
        case productId = "product_id"
        case quantity
        case totalAgorot = "total_agorot"
        case unitAgorot = "unit_agorot"
    }
}

/// spec: QuoteSendIn
public struct QuoteSendIn: Codable, Sendable, Hashable {
    public var channel: String?

    /// "message" texts the customer the link; "link" only makes it (to share by hand).
    public init(channel: String) { self.channel = channel }

    enum CodingKeys: String, CodingKey, CaseIterable { case channel }
}

/// spec: QuoteSendOut
public struct QuoteSendOut: Codable, Sendable, Hashable {
    public let delivered: String?
    public let quote: QuoteOut
    public let url: String

    enum CodingKeys: String, CodingKey, CaseIterable { case delivered, quote, url }
}

/// spec: QuoteStatusIn
public struct QuoteStatusIn: Codable, Sendable, Hashable {
    public var note: String?
    public var status: QuoteStatus

    public init(status: QuoteStatus, note: String? = nil) {
        self.status = status
        self.note = note
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case note, status }
}

// MARK: invoices

public enum InvoiceStatus: String, OpenEnum, CaseIterable {
    case pending, issuing, issued, failed
    case unknown
    public static var unknownValue: InvoiceStatus { .unknown }
}

public enum InvoiceDocType: String, OpenEnum, CaseIterable {
    case receipt
    case taxInvoice = "tax_invoice"
    case invoiceReceipt = "invoice_receipt"
    case creditNote = "credit_note"
    case unknown
    public static var unknownValue: InvoiceDocType { .unknown }
}

/// spec: InvoiceDocumentsOut
public struct InvoiceDocumentsOut: Codable, Sendable, Hashable {
    public let failed: Int
    public let items: [InvoiceDocumentOut]
    public let sumTotalAgorot: Int
    public let sumVatAgorot: Int
    public let total: Int

    public init(failed: Int, items: [InvoiceDocumentOut], sumTotalAgorot: Int, sumVatAgorot: Int, total: Int) {
        self.failed = failed
        self.items = items
        self.sumTotalAgorot = sumTotalAgorot
        self.sumVatAgorot = sumVatAgorot
        self.total = total
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case failed, items
        case sumTotalAgorot = "sum_total_agorot"
        case sumVatAgorot = "sum_vat_agorot"
        case total
    }
}

/// spec: InvoiceDocumentOut
public struct InvoiceDocumentOut: Codable, Sendable, Hashable, Identifiable {
    public let allocationNumber: String?
    public let allocationRequired: Bool?
    public let attempts: Int
    public let branchName: String?
    public let clientId: UUID?
    public let createdAt: Date
    public let creditOfId: UUID?
    public let creditedById: UUID?
    public let customerEmail: String?
    public let customerName: String
    public let customerPhone: String?
    public let deliveredAt: Date?
    public let demo: Bool
    public let docType: InvoiceDocType
    public let id: UUID
    public let issueDate: LocalDate
    public let lastError: String?
    public let lines: [DocLineOut]
    public let number: String?
    public let provider: String?
    public let remarks: String?
    public let sourceType: String?
    public let status: InvoiceStatus
    public let totalAgorot: Int
    public let vatAgorot: Int

    /// The customer can be reached for a resend (the API answers 422 otherwise).
    public var reachable: Bool { clientId != nil || customerPhone != nil || customerEmail != nil }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case allocationNumber = "allocation_number"
        case allocationRequired = "allocation_required"
        case attempts
        case branchName = "branch_name"
        case clientId = "client_id"
        case createdAt = "created_at"
        case creditOfId = "credit_of_id"
        case creditedById = "credited_by_id"
        case customerEmail = "customer_email"
        case customerName = "customer_name"
        case customerPhone = "customer_phone"
        case deliveredAt = "delivered_at"
        case demo
        case docType = "doc_type"
        case id
        case issueDate = "issue_date"
        case lastError = "last_error"
        case lines, number, provider, remarks
        case sourceType = "source_type"
        case status
        case totalAgorot = "total_agorot"
        case vatAgorot = "vat_agorot"
    }
}

/// spec: DocLineOut
public struct DocLineOut: Codable, Sendable, Hashable {
    public let description: String
    public let quantity: Int
    public let unitAgorot: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case description, quantity
        case unitAgorot = "unit_agorot"
    }
}

// MARK: commerce plus: settings and WhatsApp ordering

/// spec: CommerceSettingsOut
public struct CommerceSettingsOut: Codable, Sendable, Hashable {
    public let features: [String]
    public let giftMaxAgorot: Int
    public let giftMinAgorot: Int
    public let giftPresets: [Int]
    public let ownNumber: Bool
    public let waConfirmByReply: Bool
    public let waNewCustomers: Bool
    public let waOrdering: Bool

    enum CodingKeys: String, CodingKey, CaseIterable {
        case features
        case giftMaxAgorot = "gift_max_agorot"
        case giftMinAgorot = "gift_min_agorot"
        case giftPresets = "gift_presets"
        case ownNumber = "own_number"
        case waConfirmByReply = "wa_confirm_by_reply"
        case waNewCustomers = "wa_new_customers"
        case waOrdering = "wa_ordering"
    }
}

/// Only the fields sent change (`exclude_none` on the API).
/// spec: CommerceSettingsIn
public struct CommerceSettingsIn: Codable, Sendable, Hashable {
    public var waConfirmByReply: Bool?
    public var waNewCustomers: Bool?
    public var waOrdering: Bool?

    public init(waOrdering: Bool? = nil, waConfirmByReply: Bool? = nil, waNewCustomers: Bool? = nil) {
        self.waOrdering = waOrdering
        self.waConfirmByReply = waConfirmByReply
        self.waNewCustomers = waNewCustomers
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case waConfirmByReply = "wa_confirm_by_reply"
        case waNewCustomers = "wa_new_customers"
        case waOrdering = "wa_ordering"
    }
}

/// spec: WaDraftOut
public struct WaDraftOut: Codable, Sendable, Hashable, Identifiable {
    public let clientName: String
    public let createdAt: Date
    public let id: UUID
    public let lines: [WaOrderLineOut]
    public let orderNumber: Int?
    public let question: String?
    public let status: String
    public let totalAgorot: Int?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case clientName = "client_name"
        case createdAt = "created_at"
        case id, lines
        case orderNumber = "order_number"
        case question, status
        case totalAgorot = "total_agorot"
    }
}

/// spec: WaOrderLineOut
public struct WaOrderLineOut: Codable, Sendable, Hashable {
    public let lineTotalAgorot: Int
    public let name: String
    public let optionsLabel: String
    public let quantity: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case lineTotalAgorot = "line_total_agorot"
        case name
        case optionsLabel = "options_label"
        case quantity
    }
}

// MARK: subscriptions

public enum SubscriptionAction: String, OpenEnum, CaseIterable {
    case pause, resume, skip, unskip, cancel
    case unknown
    public static var unknownValue: SubscriptionAction { .unknown }
}

/// spec: ShopSubscriptionOut
public struct ShopSubscriptionOut: Codable, Sendable, Hashable, Identifiable {
    public let companyName: String?
    public let customerName: String
    public let customerPhone: String?
    public let frequency: String
    public let fulfilment: String
    public let id: UUID
    public let monthlyAgorot: Int
    public let name: String
    public let next: [CycleOut]
    public let pausedUntil: LocalDate?
    public let place: String
    public let priceAgorot: Int
    public let status: String
    public let weekday: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case companyName = "company_name"
        case customerName = "customer_name"
        case customerPhone = "customer_phone"
        case frequency, fulfilment, id
        case monthlyAgorot = "monthly_agorot"
        case name, next
        case pausedUntil = "paused_until"
        case place
        case priceAgorot = "price_agorot"
        case status, weekday
    }
}

/// spec: CycleOut
public struct CycleOut: Codable, Sendable, Hashable {
    public let day: LocalDate
    public let orderId: UUID?
    public let reason: String?
    public let state: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case day
        case orderId = "order_id"
        case reason, state
    }
}

/// spec: SubscriptionStatsOut
public struct SubscriptionStatsOut: Codable, Sendable, Hashable {
    public let active: Int
    public let cancelled30d: Int
    public let churn30d: Double?
    public let failed: [UpcomingOut]
    public let mrrAgorot: Int
    public let new30d: Int
    public let paused: Int
    public let upcoming: [UpcomingOut]

    enum CodingKeys: String, CodingKey, CaseIterable {
        case active
        case cancelled30d = "cancelled_30d"
        case churn30d = "churn_30d"
        case failed
        case mrrAgorot = "mrr_agorot"
        case new30d = "new_30d"
        case paused, upcoming
    }
}

/// spec: UpcomingOut
public struct UpcomingOut: Codable, Sendable, Hashable {
    public let customerName: String
    public let day: LocalDate
    public let name: String
    public let priceAgorot: Int
    public let state: String
    public let subscriptionId: UUID

    enum CodingKeys: String, CodingKey, CaseIterable {
        case customerName = "customer_name"
        case day, name
        case priceAgorot = "price_agorot"
        case state
        case subscriptionId = "subscription_id"
    }
}

/// spec: SubscriptionActionIn
public struct SubscriptionActionIn: Codable, Sendable, Hashable {
    public var action: SubscriptionAction
    public var day: LocalDate?
    public var reason: String?
    public var until: LocalDate?

    public init(action: SubscriptionAction, day: LocalDate? = nil, until: LocalDate? = nil, reason: String? = nil) {
        self.action = action
        self.day = day
        self.until = until
        self.reason = reason
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case action, day, reason, until }
}

// MARK: gift cards

/// spec: GiftListOut
public struct GiftListOut: Codable, Sendable, Hashable {
    public let items: [GiftCardOut]
    public let stats: GiftStatsOut

    enum CodingKeys: String, CodingKey, CaseIterable { case items, stats }
}

/// spec: GiftCardOut
public struct GiftCardOut: Codable, Sendable, Hashable, Identifiable {
    public let balanceAgorot: Int
    public let buyerName: String?
    public let createdAt: Date
    public let expiresOn: LocalDate
    public let id: UUID
    public let initialAgorot: Int
    public let last4: String
    public let recipientName: String?
    public let source: String
    public let status: String
    public let voidReason: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case balanceAgorot = "balance_agorot"
        case buyerName = "buyer_name"
        case createdAt = "created_at"
        case expiresOn = "expires_on"
        case id
        case initialAgorot = "initial_agorot"
        case last4
        case recipientName = "recipient_name"
        case source, status
        case voidReason = "void_reason"
    }
}

/// spec: GiftStatsOut
public struct GiftStatsOut: Codable, Sendable, Hashable {
    public let active: Int
    public let outstandingAgorot: Int
    public let redeemedAgorot: Int
    public let soldAgorot: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case active
        case outstandingAgorot = "outstanding_agorot"
        case redeemedAgorot = "redeemed_agorot"
        case soldAgorot = "sold_agorot"
    }
}

/// spec: GiftIssueIn
public struct GiftIssueIn: Codable, Sendable, Hashable {
    public var amountAgorot: Int
    public var buyerName: String?
    public var message: String?
    public var recipientName: String?

    public init(amountAgorot: Int, buyerName: String? = nil, recipientName: String? = nil, message: String? = nil) {
        self.amountAgorot = amountAgorot
        self.buyerName = buyerName
        self.recipientName = recipientName
        self.message = message
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case amountAgorot = "amount_agorot"
        case buyerName = "buyer_name"
        case message
        case recipientName = "recipient_name"
    }
}

/// The plain code is in this answer only (stored as a hash); the screen shows it once.
/// spec: GiftIssuedOut
public struct GiftIssuedOut: Codable, Sendable, Hashable {
    public let card: GiftCardOut
    public let code: String

    enum CodingKeys: String, CodingKey, CaseIterable { case card, code }
}

/// spec: GiftCheckIn
public struct GiftCheckIn: Codable, Sendable, Hashable {
    public var code: String

    public init(code: String) { self.code = code }

    enum CodingKeys: String, CodingKey, CaseIterable { case code }
}

/// spec: GiftCheckOut
public struct GiftCheckOut: Codable, Sendable, Hashable {
    public let balanceAgorot: Int
    public let expiresOn: LocalDate
    public let last4: String
    public let status: String
    public let usable: Bool

    enum CodingKeys: String, CodingKey, CaseIterable {
        case balanceAgorot = "balance_agorot"
        case expiresOn = "expires_on"
        case last4, status, usable
    }
}

/// spec: GiftReasonIn
public struct GiftReasonIn: Codable, Sendable, Hashable {
    public var reason: String?

    public init(reason: String?) { self.reason = reason }

    enum CodingKeys: String, CodingKey, CaseIterable { case reason }
}

import Foundation

// The stall till and the orders board (`app/modules/shop/pos_router.py`, `router.py`,
// `docs/runbooks/shop.md`). Money is integer agorot everywhere.

public enum PayMethod: String, Codable, Sendable, CaseIterable, Hashable {
    case cash, bit, paybox, card

    /// The methods the till offers: every method but card while card is switched off
    /// (`PaymentFlags.cardEnabled`). The API still accepts and reports `card` for old sales.
    public static var offered: [PayMethod] {
        allCases.filter { $0 != .card || PaymentFlags.cardEnabled }
    }
}

/// Mirrors the web's `payments/method-meta.ts::CARD_ENABLED`.
public enum PaymentFlags {
    /// Card ("אשראי") is off for now: the till doesn't offer it. Set to `true` to bring it back.
    public static let cardEnabled = false
}

/// spec: PosCatalogOut
public struct PosCatalogOut: Codable, Sendable, Hashable {
    /// The stand this till sells at: for a stand employee, where their stock is (the API picks
    /// it; the till sends it with the sale and the shift).
    public let branchId: UUID?
    public let categories: [ShopCategoryOut]
    /// The owner's combinations shown at this stand (`menu_router`), with what stock still makes.
    public var combos: [PosCatalogCombo]?
    public let day: LocalDate
    public var items: [PosCatalogItem]
    /// A manager's read-only look at a worker's till (`?preview_worker=`).
    public let preview: Bool?
    /// The owner's menu sections, in order; without any the till keeps its category layout.
    public let sections: [PosMenuSection]?
    /// The items are the seller's own stock (a stand employee): only what they hold, at their
    /// count; none = "אין לך כרגע מלאי למכירה".
    public let sellerStock: Bool?

    public init(
        categories: [ShopCategoryOut], day: LocalDate, items: [PosCatalogItem],
        combos: [PosCatalogCombo] = [], sections: [PosMenuSection] = [], preview: Bool = false,
        branchId: UUID? = nil, sellerStock: Bool = false
    ) {
        self.categories = categories
        self.day = day
        self.items = items
        self.combos = combos
        self.sections = sections
        self.preview = preview
        self.branchId = branchId
        self.sellerStock = sellerStock
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case categories, combos, day, items, preview, sections
        case sellerStock = "seller_stock"
    }
}

/// spec: ShopCategoryOut
public struct ShopCategoryOut: Codable, Sendable, Hashable, Identifiable {
    public let hidden: Bool?
    public let id: UUID
    public let nameEn: String?
    public let nameHe: String
    public let position: Int?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case hidden, id
        case nameEn = "name_en"
        case nameHe = "name_he"
        case position
    }

    public func name(locale: String) -> String {
        locale == "en" ? (nameEn.flatMap { $0.isEmpty ? nil : $0 } ?? nameHe) : nameHe
    }
}

/// spec: PosCatalogItem
public struct PosCatalogItem: Codable, Sendable, Hashable, Identifiable {
    /// EAN/UPC on the product's label (unique per business when set).
    public let barcode: String?
    public let categoryId: UUID?
    public let descriptionEn: String?
    public let descriptionHe: String?
    /// The type within the category (רד, זר, עציץ).
    public let kind: String?
    /// The catalog price before today's markdown, when there is one.
    public let listPriceAgorot: Int?
    public let nameEn: String
    public let nameHe: String
    public let options: [ShopOptionGroupIn]
    public let photoUrl: String?
    /// The tile's place within its menu section.
    public let posSort: Int?
    public let priceAgorot: Int
    public let productId: UUID
    /// What's left today at this branch (a stand employee: their own count); nil when the
    /// product isn't counted.
    public var remaining: Int?
    /// The owner's menu section (`/v1/shop/menu`), nil when the tile isn't placed in one.
    public let sectionId: UUID?
    public let sku: String?
    /// The owner marked it sold out: the tile shows but can't be sold.
    public let soldOut: Bool?
    /// A colour token name from `MenuColor` (never a hex value).
    public let tileColor: String?
    public let tileLabelEn: String?
    public let tileLabelHe: String?

    public var id: UUID { productId }

    public init(
        productId: UUID, nameHe: String, nameEn: String, priceAgorot: Int,
        categoryId: UUID? = nil, options: [ShopOptionGroupIn] = [], remaining: Int? = nil,
        barcode: String? = nil, sku: String? = nil, sectionId: UUID? = nil, posSort: Int = 0,
        soldOut: Bool = false
    ) {
        self.productId = productId
        self.nameHe = nameHe
        self.nameEn = nameEn
        self.priceAgorot = priceAgorot
        self.categoryId = categoryId
        self.options = options
        self.photoUrl = nil
        self.remaining = remaining
        self.barcode = barcode
        self.sku = sku
        self.kind = nil
        self.listPriceAgorot = nil
        self.descriptionEn = nil
        self.descriptionHe = nil
        self.sectionId = sectionId
        self.posSort = posSort
        self.soldOut = soldOut
        self.tileColor = nil
        self.tileLabelEn = nil
        self.tileLabelHe = nil
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case barcode
        case categoryId = "category_id"
        case descriptionEn = "description_en"
        case descriptionHe = "description_he"
        case kind
        case listPriceAgorot = "list_price_agorot"
        case nameEn = "name_en"
        case nameHe = "name_he"
        case options
        case photoUrl = "photo_url"
        case posSort = "pos_sort"
        case priceAgorot = "price_agorot"
        case productId = "product_id"
        case remaining
        case sectionId = "section_id"
        case sku
        case soldOut = "sold_out"
        case tileColor = "tile_color"
        case tileLabelEn = "tile_label_en"
        case tileLabelHe = "tile_label_he"
    }

    public func name(locale: String) -> String {
        locale == "en" && !nameEn.isEmpty ? nameEn : nameHe
    }

    /// The short line the owner wrote on the tile ("5 גבעולים · עטיפה"), if any.
    public func tileLabel(locale: String) -> String? {
        let en = tileLabelEn?.isEmpty == false ? tileLabelEn : nil
        let he = tileLabelHe?.isEmpty == false ? tileLabelHe : nil
        return locale == "en" ? (en ?? he) : he
    }

    /// Marked sold out by the owner, or nothing left today.
    public var isSoldOut: Bool { soldOut == true || (remaining ?? 1) <= 0 }
}

/// spec: ShopOptionGroupIn
public struct ShopOptionGroupIn: Codable, Sendable, Hashable {
    public let choices: [ShopChoiceIn]
    public let key: String
    public let max: Int?
    public let multi: Bool?
    public let nameEn: String?
    public let nameHe: String
    public let required: Bool?

    public init(
        key: String, nameHe: String, choices: [ShopChoiceIn], multi: Bool = false,
        required: Bool = false, max: Int? = nil
    ) {
        self.key = key
        self.nameHe = nameHe
        self.nameEn = nil
        self.choices = choices
        self.multi = multi
        self.required = required
        self.max = max
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case choices, key, max, multi
        case nameEn = "name_en"
        case nameHe = "name_he"
        case required
    }

    public func name(locale: String) -> String {
        locale == "en" ? (nameEn.flatMap { $0.isEmpty ? nil : $0 } ?? nameHe) : nameHe
    }
}

/// spec: ShopChoiceIn
public struct ShopChoiceIn: Codable, Sendable, Hashable {
    public let deltaAgorot: Int?
    public let key: String
    public let nameEn: String?
    public let nameHe: String

    public init(key: String, nameHe: String, deltaAgorot: Int = 0) {
        self.key = key
        self.nameHe = nameHe
        self.nameEn = nil
        self.deltaAgorot = deltaAgorot
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case deltaAgorot = "delta_agorot"
        case key
        case nameEn = "name_en"
        case nameHe = "name_he"
    }

    public func name(locale: String) -> String {
        locale == "en" ? (nameEn.flatMap { $0.isEmpty ? nil : $0 } ?? nameHe) : nameHe
    }
}

/// spec: PosWorkerOut
public struct PosWorkerOut: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public let name: String

    public init(id: UUID, name: String) {
        self.id = id
        self.name = name
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case id, name }
}

/// spec: PosSwitchIn
public struct PosSwitchIn: Codable, Sendable, Hashable {
    public let pin: String
    public let workerId: UUID

    public init(workerId: UUID, pin: String) {
        self.workerId = workerId
        self.pin = pin
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case pin
        case workerId = "worker_id"
    }
}

/// spec: PosSwitchOut
public struct PosSwitchOut: Codable, Sendable, Hashable {
    public let expiresIn: Int
    public let token: String
    public let worker: PosWorkerOut

    enum CodingKeys: String, CodingKey, CaseIterable {
        case expiresIn = "expires_in"
        case token, worker
    }
}

/// spec: ClockInIn
public struct ClockInIn: Codable, Sendable, Hashable {
    public let branchId: UUID?
    public let clientUuid: String
    public let openedAt: Date
    public let openingFloatAgorot: Int?

    public init(clientUuid: String, openedAt: Date, openingFloatAgorot: Int, branchId: UUID?) {
        self.clientUuid = clientUuid
        self.openedAt = openedAt
        self.openingFloatAgorot = openingFloatAgorot
        self.branchId = branchId
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case clientUuid = "client_uuid"
        case openedAt = "opened_at"
        case openingFloatAgorot = "opening_float_agorot"
    }
}

/// spec: ClockOutIn
public struct ClockOutIn: Codable, Sendable, Hashable {
    public let closeUuid: String
    public let closedAt: Date
    public let countedCashAgorot: Int
    public let shiftUuid: String

    public init(closeUuid: String, closedAt: Date, countedCashAgorot: Int, shiftUuid: String) {
        self.closeUuid = closeUuid
        self.closedAt = closedAt
        self.countedCashAgorot = countedCashAgorot
        self.shiftUuid = shiftUuid
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case closeUuid = "close_uuid"
        case closedAt = "closed_at"
        case countedCashAgorot = "counted_cash_agorot"
        case shiftUuid = "shift_uuid"
    }
}

/// spec: PosShiftOut
public struct PosShiftOut: Codable, Sendable, Hashable, Identifiable {
    public let bitAgorot: Int
    public let branchId: UUID
    public let cardAgorot: Int
    public let cashAgorot: Int
    public let cashRefundsAgorot: Int
    public let clientUuid: String
    public let closedAt: Date?
    public let countedCashAgorot: Int?
    public let differenceAgorot: Int?
    public let expectedCashAgorot: Int
    public let hours: Double
    public let id: UUID
    public let openedAt: Date
    public let openingFloatAgorot: Int
    public let personName: String
    public let sales: Int
    public let tipsAgorot: Int
    public let workerId: UUID?
    /// An office member's shift (no worker).
    public let memberId: UUID?
    /// A manager fixed it (a forgotten clock-out; audited), with the reason.
    public let fixed: Bool?
    public let fixNote: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case bitAgorot = "bit_agorot"
        case branchId = "branch_id"
        case cardAgorot = "card_agorot"
        case cashAgorot = "cash_agorot"
        case cashRefundsAgorot = "cash_refunds_agorot"
        case clientUuid = "client_uuid"
        case closedAt = "closed_at"
        case countedCashAgorot = "counted_cash_agorot"
        case differenceAgorot = "difference_agorot"
        case expectedCashAgorot = "expected_cash_agorot"
        case fixNote = "fix_note"
        case fixed
        case hours, id
        case memberId = "member_id"
        case openedAt = "opened_at"
        case openingFloatAgorot = "opening_float_agorot"
        case personName = "person_name"
        case sales
        case tipsAgorot = "tips_agorot"
        case workerId = "worker_id"
    }
}

/// spec: PosSaleIn
public struct PosSaleIn: Codable, Sendable, Hashable {
    public let branchId: UUID?
    public let clientUuid: String
    /// Combinations at the owner's price (the server splits it over the components).
    public let combos: [PosComboIn]?
    public let instruments: [InstrumentIn]?
    public let items: [PosItemIn]?
    public let method: PayMethod
    public let phone: String?
    public let shiftUuid: String?
    public let soldAt: Date
    public let tipAgorot: Int?

    public init(
        clientUuid: String, soldAt: Date, method: PayMethod, items: [PosItemIn],
        branchId: UUID?, shiftUuid: String?, phone: String? = nil,
        instruments: [InstrumentIn] = [], tipAgorot: Int = 0, combos: [PosComboIn] = []
    ) {
        self.combos = combos
        self.clientUuid = clientUuid
        self.soldAt = soldAt
        self.method = method
        self.items = items
        self.branchId = branchId
        self.shiftUuid = shiftUuid
        self.phone = phone
        self.instruments = instruments
        self.tipAgorot = tipAgorot
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case clientUuid = "client_uuid"
        case combos, instruments, items, method, phone
        case shiftUuid = "shift_uuid"
        case soldAt = "sold_at"
        case tipAgorot = "tip_agorot"
    }
}

/// spec: InstrumentIn
public struct InstrumentIn: Codable, Sendable, Hashable {
    public let code: String?
    public let kind: String

    public init(kind: String, code: String?) {
        self.kind = kind
        self.code = code
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case code, kind }
}

/// spec: PosItemIn
public struct PosItemIn: Codable, Sendable, Hashable {
    /// The line's discount (on top of any price below the list price); needs a reason.
    public let discountAgorot: Int?
    public let discountNote: String?
    /// A key from `GET /v1/stall-ops/discount-reasons`.
    public let discountReason: String?
    public let name: String?
    public let options: [String]?
    public let productId: UUID?
    public let quantity: Int
    public let unitPriceAgorot: Int

    public init(
        productId: UUID?, quantity: Int, unitPriceAgorot: Int, options: [String], name: String? = nil,
        discountAgorot: Int? = nil, discountReason: String? = nil, discountNote: String? = nil
    ) {
        self.productId = productId
        self.quantity = quantity
        self.unitPriceAgorot = unitPriceAgorot
        self.options = options
        self.name = name
        self.discountAgorot = discountAgorot
        self.discountReason = discountReason
        self.discountNote = discountNote
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case discountAgorot = "discount_agorot"
        case discountNote = "discount_note"
        case discountReason = "discount_reason"
        case name, options
        case productId = "product_id"
        case quantity
        case unitPriceAgorot = "unit_price_agorot"
    }
}

/// spec: PosSaleOut
public struct PosSaleOut: Codable, Sendable, Hashable, Identifiable {
    public let branchId: UUID
    public let clientUuid: String
    public let day: LocalDate
    public let discountAgorot: Int
    public let duplicate: Bool?
    public let id: UUID
    public let method: String
    public let rewardsEarned: Int
    public let soldAt: Date
    public let tipAgorot: Int
    public let totalAgorot: Int
    public let voided: Bool

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case clientUuid = "client_uuid"
        case day
        case discountAgorot = "discount_agorot"
        case duplicate, id, method
        case rewardsEarned = "rewards_earned"
        case soldAt = "sold_at"
        case tipAgorot = "tip_agorot"
        case totalAgorot = "total_agorot"
        case voided
    }
}

/// spec: PosVoidIn
public struct PosVoidIn: Codable, Sendable, Hashable {
    public let pin: String?
    public let reason: String?

    public init(reason: String?, pin: String? = nil) {
        self.reason = reason
        self.pin = pin
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case pin, reason }
}

/// spec: PosSummaryOut
public struct PosSummaryOut: Codable, Sendable, Hashable {
    public let byMethod: [ShopAmountCount]
    public let byProduct: [ShopTopProduct]
    public let day: LocalDate
    public let onlineCollected: [ShopAmountCount]
    public let sales: Int
    public let tipsAgorot: Int
    public let totalAgorot: Int
    public let voids: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case byMethod = "by_method"
        case byProduct = "by_product"
        case day
        case onlineCollected = "online_collected"
        case sales
        case tipsAgorot = "tips_agorot"
        case totalAgorot = "total_agorot"
        case voids
    }
}

/// spec: ShopAmountCount
public struct ShopAmountCount: Codable, Sendable, Hashable {
    public let count: Int
    public let key: String
    public let revenueAgorot: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case count, key
        case revenueAgorot = "revenue_agorot"
    }
}

/// spec: ShopTopProduct
public struct ShopTopProduct: Codable, Sendable, Hashable {
    public let name: String
    public let quantity: Int
    public let revenueAgorot: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case name, quantity
        case revenueAgorot = "revenue_agorot"
    }
}

/// spec: ShopReportOut
public struct ShopReportOut: Codable, Sendable, Hashable {
    public let averageAgorot: Int
    public let byBranch: [ShopAmountCount]
    public let byChannel: [ShopAmountCount]
    public let byDay: [ShopAmountCount]
    public let byMethod: [ShopAmountCount]
    public let end: LocalDate
    public let noShowRate: Double?
    public let noShows: Int
    public let ordersFinished: Int
    public let revenueAgorot: Int
    public let sales: Int
    public let start: LocalDate
    public let topProducts: [ShopTopProduct]

    enum CodingKeys: String, CodingKey, CaseIterable {
        case averageAgorot = "average_agorot"
        case byBranch = "by_branch"
        case byChannel = "by_channel"
        case byDay = "by_day"
        case byMethod = "by_method"
        case end
        case noShowRate = "no_show_rate"
        case noShows = "no_shows"
        case ordersFinished = "orders_finished"
        case revenueAgorot = "revenue_agorot"
        case sales, start
        case topProducts = "top_products"
    }
}

/// spec: BranchOut
public struct BranchOut: Codable, Sendable, Hashable, Identifiable {
    public let active: Bool?
    public let address: String?
    /// Deleted while it had history: closed, out of the pickers, restorable
    /// (`GET /v1/shop/branches?include_archived=true` lists it).
    public let archivedAt: Date?
    public let city: String?
    /// Opening hours by weekday ({"0": [[480, 1200]], ...}); sent back unchanged on an edit.
    public let hours: [String: JSONValue]?
    public let id: UUID
    public let isDefault: Bool?
    public let name: String
    public let phone: String?
    public let position: Int?

    public init(
        id: UUID, name: String, isDefault: Bool = false, active: Bool = true, city: String? = nil,
        address: String? = nil, phone: String? = nil, archivedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.isDefault = isDefault
        self.active = active
        self.city = city
        self.address = address
        self.phone = phone
        self.hours = nil
        self.position = nil
        self.archivedAt = archivedAt
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case active, address
        case archivedAt = "archived_at"
        case city, hours, id
        case isDefault = "is_default"
        case name, phone, position
    }
}

public enum BranchDeleteOutcome: String, OpenEnum, CaseIterable {
    case deleted, archived
    case unknown
    public static var unknownValue: BranchDeleteOutcome { .unknown }
}

/// `DELETE /v1/shop/branches/{id}`: gone (no history) or archived (kept for the reports).
/// spec: BranchDeleteOut
public struct BranchDeleteOut: Codable, Sendable, Hashable {
    public let branch: BranchOut?
    public let outcome: BranchDeleteOutcome

    enum CodingKeys: String, CodingKey, CaseIterable { case branch, outcome }
}

public enum OrderStatus: String, OpenEnum, CaseIterable {
    case awaitingPayment = "awaiting_payment"
    case new, confirmed, preparing, ready
    case outForDelivery = "out_for_delivery"
    case completed, cancelled
    case noShow = "no_show"
    case unknown
    public static var unknownValue: OrderStatus { .unknown }
}

/// spec: ShopOrderOut
public struct ShopOrderOut: Codable, Sendable, Hashable, Identifiable {
    public let address: String?
    public let branchId: UUID
    public let cardMessage: String?
    public let city: String?
    public let createdAt: Date
    public let customerName: String
    public let customerPhone: String?
    public let fulfilDate: LocalDate
    public let fulfilment: String
    public let gift: Bool
    public let id: UUID
    public let items: [ShopOrderItemOut]
    public let notes: String?
    public let number: Int
    public let paymentStatus: String
    public let recipientName: String?
    public var status: OrderStatus
    public let totalAgorot: Int
    public let windowEnd: Int?
    public let windowStart: Int?
    // The order sheet's details (read tolerantly; the screens hide what is absent).
    public let deliveryFeeAgorot: Int?
    public let discountAgorot: Int?
    /// Content edits are still allowed (before the sale day's cutoff, not paid online).
    public let editable: Bool?
    public let events: [ShopOrderEventOut]?
    public let locationNameEn: String?
    public let locationNameHe: String?
    /// `cash`, `bit`, `card`, `online`, …; nil while unpaid.
    public let paymentMethod: String?
    public let recipientPhone: String?
    /// The staff's internal note (`PATCH /v1/shop/orders/{id}`).
    public let staffNote: String?
    public let subtotalAgorot: Int?
    public let zoneNameEn: String?
    public let zoneNameHe: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case address
        case branchId = "branch_id"
        case cardMessage = "card_message"
        case city
        case createdAt = "created_at"
        case customerName = "customer_name"
        case customerPhone = "customer_phone"
        case fulfilDate = "fulfil_date"
        case fulfilment, gift, id, items, notes, number
        case paymentStatus = "payment_status"
        case recipientName = "recipient_name"
        case status
        case totalAgorot = "total_agorot"
        case windowEnd = "window_end"
        case windowStart = "window_start"
        case deliveryFeeAgorot = "delivery_fee_agorot"
        case discountAgorot = "discount_agorot"
        case editable, events
        case locationNameEn = "location_name_en"
        case locationNameHe = "location_name_he"
        case paymentMethod = "payment_method"
        case recipientPhone = "recipient_phone"
        case staffNote = "staff_note"
        case subtotalAgorot = "subtotal_agorot"
        case zoneNameEn = "zone_name_en"
        case zoneNameHe = "zone_name_he"
    }

    /// The pickup place or delivery zone's name in the app's language.
    public func placeName(locale: String) -> String? {
        let he = locationNameHe ?? zoneNameHe
        let en = locationNameEn ?? zoneNameEn
        if locale == "en", let en, !en.isEmpty { return en }
        return (he?.isEmpty == false) ? he : nil
    }
}

/// spec: ShopOrderItemOut
public struct ShopOrderItemOut: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public let lineTotalAgorot: Int
    public let name: String
    public let optionsLabelEn: String
    public let optionsLabelHe: String
    public let quantity: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id
        case lineTotalAgorot = "line_total_agorot"
        case name
        case optionsLabelEn = "options_label_en"
        case optionsLabelHe = "options_label_he"
        case quantity
    }
}

/// spec: ShopStatusIn
public struct ShopStatusIn: Codable, Sendable, Hashable {
    public let note: String?
    public let status: OrderStatus

    public init(status: OrderStatus, note: String? = nil) {
        self.status = status
        self.note = note
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case note, status }
}

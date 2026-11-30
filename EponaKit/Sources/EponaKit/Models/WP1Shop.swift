import Foundation

// The shop's back office from the web's `/shop`, `/shop/catalog` and `/shop/setup`: an order's
// actions (staff note, paid, refund, a message to a gift's recipient, several orders at once),
// the full product (`GET`/`PUT /v1/shop/products/{id}`, the photo draft), and the shop's setup
// (settings, sale days with pickup and delivery, the punch card). Money is integer agorot.

// MARK: orders (`shop/router.py`)

/// One step in an order's history: a move, paid, refunded, a message, an edit.
/// spec: ShopOrderEventOut
public struct ShopOrderEventOut: Codable, Sendable, Hashable {
    public let actorId: UUID?
    public let at: Date
    /// `status`, `paid`, `refunded`, `collected`, `assigned`, `edited`, `recipient_message`.
    public let kind: String
    public let note: String?
    /// The status it moved to (`kind == "status"`).
    public let status: String?
    public let workerId: UUID?
    public let workerName: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case actorId = "actor_id"
        case at, kind, note, status
        case workerId = "worker_id"
        case workerName = "worker_name"
    }
}

/// `PATCH /v1/shop/orders/{id}` (`shop:manage`): the staff's own note on the order. Only the
/// note goes out; an empty note clears it.
/// spec: ShopOrderPatch
public struct ShopOrderPatch: Codable, Sendable, Hashable {
    public let staffNote: String?

    public init(staffNote: String) {
        self.staffNote = staffNote
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case staffNote = "staff_note"
    }
}

/// Paid at the stall or on delivery (`POST /v1/shop/orders/{id}/paid`).
/// spec: ShopMarkPaidIn
public struct ShopMarkPaidIn: Codable, Sendable, Hashable {
    public let method: PayMethod

    public init(method: PayMethod) {
        self.method = method
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case method }
}

/// One text to a gift's recipient, only when the business presses send.
/// spec: ShopRecipientMessageIn
public struct ShopRecipientMessageIn: Codable, Sendable, Hashable {
    public let text: String

    public init(text: String) {
        self.text = text
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case text }
}

/// spec: ShopRecipientMessageOut
public struct ShopRecipientMessageOut: Codable, Sendable, Hashable {
    /// How it went out (`sms`), nil when nothing was sent.
    public let channel: String?

    enum CodingKeys: String, CodingKey, CaseIterable { case channel }
}

/// Several orders to one status ("everything for 08:00 is ready"); each buyer gets their notice.
/// spec: ShopBulkStatusIn
public struct ShopBulkStatusIn: Codable, Sendable, Hashable {
    public let orderIds: [UUID]
    public let status: OrderStatus

    public init(orderIds: [UUID], status: OrderStatus) {
        self.orderIds = orderIds
        self.status = status
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case orderIds = "order_ids"
        case status
    }
}

/// spec: ShopBulkStatusOut
public struct ShopBulkStatusOut: Codable, Sendable, Hashable {
    public let changed: [UUID]
    /// Not allowed from their status, at a stand the caller doesn't manage, or gone.
    public let skipped: [UUID]

    enum CodingKeys: String, CodingKey, CaseIterable { case changed, skipped }
}

// MARK: the full product (`shop/router.py`, `CatalogScreen.tsx`)

public enum ShopAvailabilityKind: String, OpenEnum, CaseIterable {
    case always, weekdays, dates
    case unknown
    public static var unknownValue: ShopAvailabilityKind { .unknown }
}

/// spec: ShopDateRange
public struct ShopDateRange: Codable, Sendable, Hashable {
    public var start: LocalDate
    public var end: LocalDate

    public init(start: LocalDate, end: LocalDate) {
        self.start = start
        self.end = end
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case end, start }
}

/// When the product is sold: always, on some weekdays (0 = Sunday), or in date ranges.
/// spec: ShopAvailabilityIn
public struct ShopAvailabilityIn: Codable, Sendable, Hashable {
    public var kind: ShopAvailabilityKind?
    public var ranges: [ShopDateRange]?
    public var weekdays: [Int]?

    public init(kind: ShopAvailabilityKind = .always, weekdays: [Int] = [], ranges: [ShopDateRange] = []) {
        self.kind = kind
        self.weekdays = weekdays
        self.ranges = ranges
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case kind, ranges, weekdays }
}

/// Everything the owner set on a product (`GET /v1/shop/products[/{id}]`).
/// spec: ShopProductOut
public struct ShopProductDetailOut: Codable, Sendable, Hashable, Identifiable {
    public let active: Bool?
    public let allergens: String?
    public let archived: Bool
    public let availability: ShopAvailabilityIn
    public let barcode: String?
    public let categoryId: UUID?
    /// nil = no limit (per branch and day).
    public let dailyStock: Int?
    public let descriptionEn: String?
    public let descriptionHe: String?
    public let hidden: Bool
    public let id: UUID
    public let kind: String?
    public let leadMinutes: Int
    public let loyalty: Bool
    public let maxPerOrder: Int?
    public let nameEn: String
    public let nameHe: String
    public let options: [ShopOptionGroupIn]
    public let photos: [ShopPhotoOut]
    public let posSectionId: UUID?
    public let posSoldOut: Bool?
    public let position: Int
    public let priceAgorot: Int
    public let sku: String?
    public let tags: String?

    public func name(locale: String) -> String {
        locale == "en" && !nameEn.isEmpty ? nameEn : nameHe
    }

    /// The first photo once it is clean (its signed link), for a thumbnail.
    public var photoUrl: String? { photos.first(where: { $0.url != nil })?.url }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case active, allergens, archived, availability, barcode
        case categoryId = "category_id"
        case dailyStock = "daily_stock"
        case descriptionEn = "description_en"
        case descriptionHe = "description_he"
        case hidden, id, kind
        case leadMinutes = "lead_minutes"
        case loyalty
        case maxPerOrder = "max_per_order"
        case nameEn = "name_en"
        case nameHe = "name_he"
        case options, photos
        case posSectionId = "pos_section_id"
        case posSoldOut = "pos_sold_out"
        case position
        case priceAgorot = "price_agorot"
        case sku, tags
    }
}

/// The whole product for `POST /v1/shop/products` and `PUT /v1/shop/products/{id}` (which
/// replaces every field, so an edit sends the SKU, barcode, kind and position it read back).
/// Unset (nil) fields are left out of the JSON and take the API's default.
/// spec: ShopProductIn
public struct ShopProductEditIn: Codable, Sendable, Hashable {
    public var allergens: String?
    public var availability: ShopAvailabilityIn?
    public var barcode: String?
    public var categoryId: UUID?
    public var dailyStock: Int?
    public var descriptionEn: String?
    public var descriptionHe: String?
    public var hidden: Bool?
    public var kind: String?
    public var leadMinutes: Int?
    public var loyalty: Bool?
    public var maxPerOrder: Int?
    public var nameEn: String?
    public var nameHe: String
    public var options: [ShopOptionGroupIn]?
    public var photoIds: [UUID]?
    public var position: Int?
    public var priceAgorot: Int
    public var sku: String?
    public var tags: String?

    public init(nameHe: String, priceAgorot: Int) {
        self.nameHe = nameHe
        self.priceAgorot = priceAgorot
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case allergens, availability, barcode
        case categoryId = "category_id"
        case dailyStock = "daily_stock"
        case descriptionEn = "description_en"
        case descriptionHe = "description_he"
        case hidden, kind
        case leadMinutes = "lead_minutes"
        case loyalty
        case maxPerOrder = "max_per_order"
        case nameEn = "name_en"
        case nameHe = "name_he"
        case options
        case photoIds = "photo_ids"
        case position
        case priceAgorot = "price_agorot"
        case sku, tags
    }
}

/// "צילום מוצר": the photo (uploaded as `product_photo`) becomes a suggested name, description
/// and category. Paid in AI credits; never a price.
/// spec: ProductDraftIn
public struct ProductDraftIn: Codable, Sendable, Hashable {
    public let fileId: UUID
    public let locale: String?

    public init(fileId: UUID, locale: String) {
        self.fileId = fileId
        self.locale = locale == "en" ? "en" : "he"
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case fileId = "file_id"
        case locale
    }
}

/// spec: ProductDraftOut
public struct ProductDraftOut: Codable, Sendable, Hashable {
    public let categoryId: UUID?
    public let categoryName: String?
    public let descriptionEn: String
    public let descriptionHe: String
    public let nameEn: String
    public let nameHe: String
    public let tags: String?

    public init(
        nameHe: String, nameEn: String = "", descriptionHe: String = "", descriptionEn: String = "",
        categoryId: UUID? = nil, categoryName: String? = nil, tags: String? = nil
    ) {
        self.nameHe = nameHe
        self.nameEn = nameEn
        self.descriptionHe = descriptionHe
        self.descriptionEn = descriptionEn
        self.categoryId = categoryId
        self.categoryName = categoryName
        self.tags = tags
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case categoryId = "category_id"
        case categoryName = "category_name"
        case descriptionEn = "description_en"
        case descriptionHe = "description_he"
        case nameEn = "name_en"
        case nameHe = "name_he"
        case tags
    }
}

// MARK: shop setup: orders and payment (`GET`/`PUT /v1/shop/settings`)

/// spec: ShopSettingsOut
public struct ShopSettingsOut: Codable, Sendable, Hashable {
    public let acceptingOrders: Bool?
    public let autoConfirm: Bool?
    public let daysAhead: Int?
    public let introEn: String?
    public let introHe: String?
    public let payLater: Bool?
    /// `cash`, `bit`, `card`, `paybox` (read as text so a new method never breaks the screen).
    public let payLaterMethods: [String]?
    public let payNow: Bool?
    public let voidWindowMinutes: Int?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case acceptingOrders = "accepting_orders"
        case autoConfirm = "auto_confirm"
        case daysAhead = "days_ahead"
        case introEn = "intro_en"
        case introHe = "intro_he"
        case payLater = "pay_later"
        case payLaterMethods = "pay_later_methods"
        case payNow = "pay_now"
        case voidWindowMinutes = "void_window_minutes"
    }
}

/// The settings form. `PUT` replaces every field, so the form always sends all of them.
/// spec: ShopSettingsIn
public struct ShopSettingsIn: Codable, Sendable, Hashable {
    public var acceptingOrders: Bool?
    public var autoConfirm: Bool?
    public var daysAhead: Int?
    public var introEn: String?
    public var introHe: String?
    public var payLater: Bool?
    public var payLaterMethods: [String]?
    public var payNow: Bool?
    public var voidWindowMinutes: Int?

    /// The form's starting point: what the API has, its defaults for anything missing.
    public init(_ out: ShopSettingsOut? = nil) {
        acceptingOrders = out?.acceptingOrders ?? true
        autoConfirm = out?.autoConfirm ?? true
        daysAhead = out?.daysAhead ?? 14
        introEn = out?.introEn ?? ""
        introHe = out?.introHe ?? ""
        payLater = out?.payLater ?? true
        payLaterMethods = out?.payLaterMethods ?? ["cash", "bit"]
        payNow = out?.payNow ?? true
        voidWindowMinutes = out?.voidWindowMinutes ?? 10
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case acceptingOrders = "accepting_orders"
        case autoConfirm = "auto_confirm"
        case daysAhead = "days_ahead"
        case introEn = "intro_en"
        case introHe = "intro_he"
        case payLater = "pay_later"
        case payLaterMethods = "pay_later_methods"
        case payNow = "pay_now"
        case voidWindowMinutes = "void_window_minutes"
    }
}

// MARK: shop setup: sale days, pickup places, delivery zones (`GET`/`PUT /v1/shop/fulfilment`)

/// spec: ShopSlotOut
public struct ShopSlotOut: Codable, Sendable, Hashable, Identifiable {
    public let active: Bool?
    /// Orders the slot takes; nil = no limit.
    public let capacity: Int?
    public let endMinute: Int
    public let id: UUID
    public let startMinute: Int
    public let weekdays: [Int]?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case active, capacity
        case endMinute = "end_minute"
        case id
        case startMinute = "start_minute"
        case weekdays
    }
}

/// spec: ShopSlotIn
public struct ShopSlotIn: Codable, Sendable, Hashable {
    public var active: Bool?
    public var capacity: Int?
    public var endMinute: Int
    public var id: UUID?
    public var startMinute: Int
    public var weekdays: [Int]?

    public init(id: UUID?, startMinute: Int, endMinute: Int, capacity: Int?, weekdays: [Int], active: Bool) {
        self.id = id
        self.startMinute = startMinute
        self.endMinute = endMinute
        self.capacity = capacity
        self.weekdays = weekdays
        self.active = active
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case active, capacity
        case endMinute = "end_minute"
        case id
        case startMinute = "start_minute"
        case weekdays
    }
}

/// spec: ShopSaleDayOut
public struct ShopSaleDayOut: Codable, Sendable, Hashable, Identifiable {
    public let closed: Bool?
    public let cutoffDaysBefore: Int?
    /// Minutes after midnight on the cutoff day (1320 = 22:00).
    public let cutoffMinute: Int?
    public let id: UUID
    public let labelEn: String?
    public let labelHe: String?
    /// A one-off date instead of a weekday.
    public let onDate: LocalDate?
    /// 0 = Sunday.
    public let weekday: Int?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case closed
        case cutoffDaysBefore = "cutoff_days_before"
        case cutoffMinute = "cutoff_minute"
        case id
        case labelEn = "label_en"
        case labelHe = "label_he"
        case onDate = "on_date"
        case weekday
    }
}

/// spec: ShopSaleDayIn
public struct ShopSaleDayIn: Codable, Sendable, Hashable {
    public var closed: Bool?
    public var cutoffDaysBefore: Int?
    public var cutoffMinute: Int?
    public var id: UUID?
    public var labelEn: String?
    public var labelHe: String?
    public var onDate: LocalDate?
    public var weekday: Int?

    public init(
        id: UUID?, weekday: Int?, onDate: LocalDate?, cutoffDaysBefore: Int, cutoffMinute: Int,
        closed: Bool, labelHe: String?, labelEn: String?
    ) {
        self.id = id
        self.weekday = weekday
        self.onDate = onDate
        self.cutoffDaysBefore = cutoffDaysBefore
        self.cutoffMinute = cutoffMinute
        self.closed = closed
        self.labelHe = labelHe
        self.labelEn = labelEn
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case closed
        case cutoffDaysBefore = "cutoff_days_before"
        case cutoffMinute = "cutoff_minute"
        case id
        case labelEn = "label_en"
        case labelHe = "label_he"
        case onDate = "on_date"
        case weekday
    }
}

/// spec: ShopLocationOut
public struct ShopLocationOut: Codable, Sendable, Hashable, Identifiable {
    public let active: Bool?
    public let address: String?
    public let branchId: UUID?
    public let id: UUID
    public let nameEn: String?
    public let nameHe: String
    public let notes: String?
    public let slots: [ShopSlotOut]

    enum CodingKeys: String, CodingKey, CaseIterable {
        case active, address
        case branchId = "branch_id"
        case id
        case nameEn = "name_en"
        case nameHe = "name_he"
        case notes, slots
    }
}

/// spec: ShopLocationIn
public struct ShopLocationIn: Codable, Sendable, Hashable {
    public var active: Bool?
    public var address: String?
    public var branchId: UUID?
    public var id: UUID?
    public var nameEn: String?
    public var nameHe: String
    public var notes: String?
    public var slots: [ShopSlotIn]?

    public init(
        id: UUID?, nameHe: String, nameEn: String, address: String?, notes: String?, branchId: UUID?,
        active: Bool, slots: [ShopSlotIn]
    ) {
        self.id = id
        self.nameHe = nameHe
        self.nameEn = nameEn
        self.address = address
        self.notes = notes
        self.branchId = branchId
        self.active = active
        self.slots = slots
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case active, address
        case branchId = "branch_id"
        case id
        case nameEn = "name_en"
        case nameHe = "name_he"
        case notes, slots
    }
}

/// spec: ShopZoneOut
public struct ShopZoneOut: Codable, Sendable, Hashable, Identifiable {
    public let active: Bool?
    /// Cities and neighbourhoods the zone delivers to.
    public let areas: [String]?
    public let branchId: UUID?
    public let feeAgorot: Int?
    /// Free delivery from this order total; nil = never free.
    public let freeOverAgorot: Int?
    public let id: UUID
    public let minOrderAgorot: Int?
    public let nameEn: String?
    public let nameHe: String
    public let slots: [ShopSlotOut]
    public let weekdays: [Int]?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case active, areas
        case branchId = "branch_id"
        case feeAgorot = "fee_agorot"
        case freeOverAgorot = "free_over_agorot"
        case id
        case minOrderAgorot = "min_order_agorot"
        case nameEn = "name_en"
        case nameHe = "name_he"
        case slots, weekdays
    }
}

/// spec: ShopZoneIn
public struct ShopZoneIn: Codable, Sendable, Hashable {
    public var active: Bool?
    public var areas: [String]?
    public var branchId: UUID?
    public var feeAgorot: Int?
    public var freeOverAgorot: Int?
    public var id: UUID?
    public var minOrderAgorot: Int?
    public var nameEn: String?
    public var nameHe: String
    public var slots: [ShopSlotIn]?
    public var weekdays: [Int]?

    public init(
        id: UUID?, nameHe: String, nameEn: String, areas: [String], feeAgorot: Int, minOrderAgorot: Int,
        freeOverAgorot: Int?, branchId: UUID?, weekdays: [Int], active: Bool, slots: [ShopSlotIn]
    ) {
        self.id = id
        self.nameHe = nameHe
        self.nameEn = nameEn
        self.areas = areas
        self.feeAgorot = feeAgorot
        self.minOrderAgorot = minOrderAgorot
        self.freeOverAgorot = freeOverAgorot
        self.branchId = branchId
        self.weekdays = weekdays
        self.active = active
        self.slots = slots
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case active, areas
        case branchId = "branch_id"
        case feeAgorot = "fee_agorot"
        case freeOverAgorot = "free_over_agorot"
        case id
        case minOrderAgorot = "min_order_agorot"
        case nameEn = "name_en"
        case nameHe = "name_he"
        case slots, weekdays
    }
}

/// spec: ShopFulfilmentOut
public struct ShopFulfilmentOut: Codable, Sendable, Hashable {
    public let locations: [ShopLocationOut]
    public let saleDays: [ShopSaleDayOut]
    public let zones: [ShopZoneOut]

    enum CodingKeys: String, CodingKey, CaseIterable {
        case locations
        case saleDays = "sale_days"
        case zones
    }
}

/// Sale days, pickup places and delivery zones as one document: rows keep their ids, rows left
/// out are removed (orders keep their own copy of the window).
/// spec: ShopFulfilmentIn
public struct ShopFulfilmentIn: Codable, Sendable, Hashable {
    public var locations: [ShopLocationIn]?
    public var saleDays: [ShopSaleDayIn]?
    public var zones: [ShopZoneIn]?

    public init(saleDays: [ShopSaleDayIn], locations: [ShopLocationIn], zones: [ShopZoneIn]) {
        self.saleDays = saleDays
        self.locations = locations
        self.zones = zones
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case locations
        case saleDays = "sale_days"
        case zones
    }
}

// MARK: shop setup: the punch card (`GET`/`PUT /v1/loyalty/program`)

/// spec: LoyaltyProgramOut
public struct LoyaltyProgramOut: Codable, Sendable, Hashable {
    /// `item` (each item) or `order` (each purchase).
    public let countBy: String?
    public let enabled: Bool?
    public let punchesNeeded: Int?
    public let rewardAmountAgorot: Int?
    /// `free_item` (the cheapest in the purchase) or `amount` (an amount off).
    public let rewardKind: String?
    public let titleEn: String?
    public let titleHe: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case countBy = "count_by"
        case enabled
        case punchesNeeded = "punches_needed"
        case rewardAmountAgorot = "reward_amount_agorot"
        case rewardKind = "reward_kind"
        case titleEn = "title_en"
        case titleHe = "title_he"
    }
}

/// spec: LoyaltyProgramIn
public struct LoyaltyProgramIn: Codable, Sendable, Hashable {
    public var countBy: String?
    public var enabled: Bool?
    public var punchesNeeded: Int?
    public var rewardAmountAgorot: Int?
    public var rewardKind: String?
    public var titleEn: String?
    public var titleHe: String?

    /// The form's starting point: what the API has, its defaults for anything missing.
    public init(_ out: LoyaltyProgramOut? = nil) {
        countBy = out?.countBy ?? "item"
        enabled = out?.enabled ?? false
        punchesNeeded = out?.punchesNeeded ?? 10
        rewardAmountAgorot = out?.rewardAmountAgorot
        rewardKind = out?.rewardKind ?? "free_item"
        titleEn = out?.titleEn ?? ""
        titleHe = out?.titleHe ?? ""
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case countBy = "count_by"
        case enabled
        case punchesNeeded = "punches_needed"
        case rewardAmountAgorot = "reward_amount_agorot"
        case rewardKind = "reward_kind"
        case titleEn = "title_en"
        case titleHe = "title_he"
    }
}

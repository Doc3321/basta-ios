import Foundation

// The shop's back-room screens on the web office (`/shop/deliveries`, `/shop/production`,
// `/shop/shifts`, `/shop/workers`, `/shop/setup`): the day's delivery run, what to prepare,
// clock shifts with their fixes, the workers' sales report and the ready-made products.

/// spec: ShopDeliveryOut
public struct ShopDeliveryOut: Codable, Sendable, Hashable, Identifiable {
    public let address: String?
    public let cardMessage: String?
    public let city: String?
    public let courierName: String?
    public let courierWorkerId: UUID?
    public let gift: Bool
    /// "2 × ורד אדום, 1 × זר חורף" (worded by the API in the requested locale).
    public let items: String
    public let name: String
    public let notes: String?
    public let number: Int
    public let orderId: UUID
    public let paymentMethod: String?
    public let paymentStatus: String
    public let phone: String?
    public let recipientName: String?
    public let recipientPhone: String?
    public let status: String
    public let totalAgorot: Int
    public let windowEnd: Int?
    public let windowStart: Int?
    public let zoneName: String?

    public var id: UUID { orderId }

    /// Who the courier hands it to: the recipient of a gift, else the buyer.
    public var toName: String { gift ? (recipientName ?? name) : name }
    public var toPhone: String? { gift ? recipientPhone : phone }
    public var fullAddress: String {
        [address, city].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: ", ")
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case address
        case cardMessage = "card_message"
        case city
        case courierName = "courier_name"
        case courierWorkerId = "courier_worker_id"
        case gift, items, name, notes, number
        case orderId = "order_id"
        case paymentMethod = "payment_method"
        case paymentStatus = "payment_status"
        case phone
        case recipientName = "recipient_name"
        case recipientPhone = "recipient_phone"
        case status
        case totalAgorot = "total_agorot"
        case windowEnd = "window_end"
        case windowStart = "window_start"
        case zoneName = "zone_name"
    }
}

/// spec: ProductionRowOut
public struct ProductionRowOut: Codable, Sendable, Hashable, Identifiable {
    public let name: String
    public let optionsLabel: String
    public let orders: Int
    public let productId: String
    public let quantity: Int

    public var id: String { "\(productId)|\(optionsLabel)" }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case name
        case optionsLabel = "options_label"
        case orders
        case productId = "product_id"
        case quantity
    }
}

/// spec: ProductionGroupOut
public struct ProductionGroupOut: Codable, Sendable, Hashable, Identifiable {
    public let place: String
    public let rows: [ProductionRowOut]
    public let slotKey: String
    public let total: Int
    public let windowEnd: Int?
    public let windowStart: Int?

    public var id: String { slotKey }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case place, rows
        case slotKey = "slot_key"
        case total
        case windowEnd = "window_end"
        case windowStart = "window_start"
    }
}

/// spec: ProductionOut
public struct ProductionOut: Codable, Sendable, Hashable {
    public let day: LocalDate
    public let groups: [ProductionGroupOut]
    public let orders: Int
    public let totals: [ProductionRowOut]

    enum CodingKeys: String, CodingKey, CaseIterable {
        case day, groups, orders, totals
    }
}

/// spec: PosShiftFixIn
public struct PosShiftFixIn: Codable, Sendable, Hashable {
    public let closedAt: Date
    public let countedCashAgorot: Int?
    public let note: String
    public let openedAt: Date?

    public init(closedAt: Date, note: String, countedCashAgorot: Int? = nil, openedAt: Date? = nil) {
        self.closedAt = closedAt
        self.note = note
        self.countedCashAgorot = countedCashAgorot
        self.openedAt = openedAt
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case closedAt = "closed_at"
        case countedCashAgorot = "counted_cash_agorot"
        case note
        case openedAt = "opened_at"
    }
}

/// spec: WorkerStatsOut
public struct WorkerStatsOut: Codable, Sendable, Hashable, Identifiable {
    public let averageAgorot: Int
    public let cashDifferenceAgorot: Int
    public let commissionEstimateAgorot: Int?
    public let hours: Double
    public let id: UUID
    public let items: Int
    /// `worker` (a stall worker) or `member` (an office member who sold).
    public let kind: String
    public let name: String
    public let perHourAgorot: Int?
    public let refundsDone: Int
    public let revenueAgorot: Int
    public let sales: Int
    public let tipsAgorot: Int
    public let voidedAgorot: Int
    public let voids: Int
    public let voidsDone: Int
    public let wageEstimateAgorot: Int?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case averageAgorot = "average_agorot"
        case cashDifferenceAgorot = "cash_difference_agorot"
        case commissionEstimateAgorot = "commission_estimate_agorot"
        case hours, id, items, kind, name
        case perHourAgorot = "per_hour_agorot"
        case refundsDone = "refunds_done"
        case revenueAgorot = "revenue_agorot"
        case sales
        case tipsAgorot = "tips_agorot"
        case voidedAgorot = "voided_agorot"
        case voids
        case voidsDone = "voids_done"
        case wageEstimateAgorot = "wage_estimate_agorot"
    }
}

/// spec: WorkerLeaderboardOut
public struct WorkerLeaderboardOut: Codable, Sendable, Hashable {
    public let end: LocalDate
    public let rows: [WorkerStatsOut]
    public let start: LocalDate

    enum CodingKeys: String, CodingKey, CaseIterable {
        case end, rows, start
    }
}

/// spec: WorkerDetailOut
public struct WorkerDetailOut: Codable, Sendable, Hashable {
    public let averageAgorot: Int
    public let byDay: [ShopAmountCount]
    public let byProduct: [ShopTopProduct]
    public let cashDifferenceAgorot: Int
    public let commissionEstimateAgorot: Int?
    public let end: LocalDate
    public let hours: Double
    public let id: UUID
    public let items: Int
    public let kind: String
    public let name: String
    public let perHourAgorot: Int?
    public let refundsDone: Int
    public let revenueAgorot: Int
    public let sales: Int
    public let shifts: [PosShiftOut]
    public let start: LocalDate
    public let tipsAgorot: Int
    public let voidedAgorot: Int
    public let voids: Int
    public let voidsDone: Int
    public let wageEstimateAgorot: Int?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case averageAgorot = "average_agorot"
        case byDay = "by_day"
        case byProduct = "by_product"
        case cashDifferenceAgorot = "cash_difference_agorot"
        case commissionEstimateAgorot = "commission_estimate_agorot"
        case end, hours, id, items, kind, name
        case perHourAgorot = "per_hour_agorot"
        case refundsDone = "refunds_done"
        case revenueAgorot = "revenue_agorot"
        case sales, shifts, start
        case tipsAgorot = "tips_agorot"
        case voidedAgorot = "voided_agorot"
        case voids
        case voidsDone = "voids_done"
        case wageEstimateAgorot = "wage_estimate_agorot"
    }
}

/// spec: ShopTemplateOut
public struct ShopTemplateOut: Codable, Sendable, Hashable, Identifiable {
    public let categoryEn: String
    public let categoryHe: String
    public let descriptionEn: String
    public let descriptionHe: String
    public let key: String
    public let kind: String
    public let nameEn: String
    public let nameHe: String
    public let options: Int
    public let preorder: Bool
    /// This business type's own ("מתאים לכם").
    public let recommended: Bool

    public var id: String { key }

    public func name(locale: String) -> String { locale == "en" ? nameEn : nameHe }
    public func description(locale: String) -> String { locale == "en" ? descriptionEn : descriptionHe }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case categoryEn = "category_en"
        case categoryHe = "category_he"
        case descriptionEn = "description_en"
        case descriptionHe = "description_he"
        case key, kind
        case nameEn = "name_en"
        case nameHe = "name_he"
        case options, preorder, recommended
    }
}

/// spec: TemplateInstallOut
public struct TemplateInstallOut: Codable, Sendable, Hashable {
    public let key: String
    public let productId: UUID

    enum CodingKeys: String, CodingKey, CaseIterable {
        case key
        case productId = "product_id"
    }
}

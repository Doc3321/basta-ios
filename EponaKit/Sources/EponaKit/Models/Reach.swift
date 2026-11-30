import Foundation

// Customer reach for stands (`app/modules/reach`, `docs/runbooks/customer-reach.md`): the
// "loved it?" QR card per stand and Friday / holiday pre-orders picked up at a stand.

/// `open` or `closed` (stopped by the owner).
public enum PreorderStatus: String, OpenEnum, CaseIterable {
    case open, closed
    case unknown
    public static var unknownValue: PreorderStatus { .unknown }
}

/// spec: PreorderLineOut
public struct PreorderLineOut: Codable, Sendable, Hashable {
    public let name: String
    public let productId: UUID?
    public let quantity: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case name
        case productId = "product_id"
        case quantity
    }
}

// MARK: the station: pre-orders to hand over today

/// spec: StationPreorderOut
public struct StationPreorderOut: Codable, Sendable, Hashable, Identifiable {
    public let branchId: UUID
    public let branchName: String
    public let collectedAt: Date?
    public let customerName: String
    public let lines: [PreorderLineOut]
    public let number: Int
    public let orderId: UUID
    /// The last four digits only, to check with the customer.
    public let phoneLast4: String?
    public let totalAgorot: Int
    /// The pickup slot, minutes after midnight.
    public let windowEnd: Int?
    public let windowStart: Int?

    public var id: UUID { orderId }
    public var collected: Bool { collectedAt != nil }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case branchName = "branch_name"
        case collectedAt = "collected_at"
        case customerName = "customer_name"
        case lines, number
        case orderId = "order_id"
        case phoneLast4 = "phone_last4"
        case totalAgorot = "total_agorot"
        case windowEnd = "window_end"
        case windowStart = "window_start"
    }
}

/// spec: StationPreordersOut
public struct StationPreordersOut: Codable, Sendable, Hashable {
    public let day: LocalDate
    public let orders: [StationPreorderOut]

    enum CodingKeys: String, CodingKey, CaseIterable { case day, orders }
}

// MARK: "loved it?" QR per stand

/// spec: StandReachOut
public struct StandReachOut: Codable, Sendable, Hashable, Identifiable {
    public let branchId: UUID
    public let city: String?
    /// Customers still opted in through this stand.
    public let fans: Int
    /// Everyone who ever said yes here.
    public let fansTotal: Int
    public let name: String
    /// `https://<business host>/love/<token>`; nil until the card is made.
    public let url: String?

    public var id: UUID { branchId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case city, fans
        case fansTotal = "fans_total"
        case name, url
    }
}

/// spec: StandsReachOut
public struct StandsReachOut: Codable, Sendable, Hashable {
    public let broadcastsOn: Bool
    public let business: String
    public let logoUrl: String?
    public let stands: [StandReachOut]

    enum CodingKeys: String, CodingKey, CaseIterable {
        case broadcastsOn = "broadcasts_on"
        case business
        case logoUrl = "logo_url"
        case stands
    }
}

/// spec: LoveLinkIn
public struct LoveLinkIn: Codable, Sendable, Hashable {
    /// Retires the old card (lost or copied).
    public let rotate: Bool?

    public init(rotate: Bool) { self.rotate = rotate }

    enum CodingKeys: String, CodingKey, CaseIterable { case rotate }
}

// MARK: pre-order campaigns

/// spec: PickupSuggestionOut
public struct PickupSuggestionOut: Codable, Sendable, Hashable, Identifiable {
    public let date: LocalDate
    /// The day is a holiday's eve.
    public let eve: Bool
    public let key: String
    public let nameEn: String
    public let nameHe: String

    public var id: String { "\(key)-\(date)" }

    public func name(locale: String) -> String {
        locale == "en" && !nameEn.isEmpty ? nameEn : nameHe
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case date, eve, key
        case nameEn = "name_en"
        case nameHe = "name_he"
    }
}

/// spec: PreorderSummaryOut
public struct PreorderSummaryOut: Codable, Sendable, Hashable, Identifiable {
    public let accepting: Bool
    public let collected: Int
    public let cutoffAt: Date
    public let id: UUID
    public let note: String?
    public let occasionKey: String?
    public let orders: Int
    public let paidAgorot: Int
    public let pickupDate: LocalDate
    public let status: PreorderStatus
    public let title: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case accepting, collected
        case cutoffAt = "cutoff_at"
        case id, note
        case occasionKey = "occasion_key"
        case orders
        case paidAgorot = "paid_agorot"
        case pickupDate = "pickup_date"
        case status, title
    }
}

/// spec: PreordersOut
public struct PreordersOut: Codable, Sendable, Hashable {
    public let campaigns: [PreorderSummaryOut]
    /// Pre-orders go through the shop; off = nothing to open.
    public let shopOn: Bool
    public let suggestions: [PickupSuggestionOut]

    enum CodingKeys: String, CodingKey, CaseIterable {
        case campaigns
        case shopOn = "shop_on"
        case suggestions
    }
}

/// spec: PreorderItemOut
public struct PreorderItemOut: Codable, Sendable, Hashable, Identifiable {
    public let cap: Int
    public let nameEn: String
    public let nameHe: String
    public let priceAgorot: Int
    public let productId: UUID
    public let reserved: Int

    public var id: UUID { productId }

    public func name(locale: String) -> String {
        locale == "en" && !nameEn.isEmpty ? nameEn : nameHe
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case cap
        case nameEn = "name_en"
        case nameHe = "name_he"
        case priceAgorot = "price_agorot"
        case productId = "product_id"
        case reserved
    }
}

/// spec: PreorderStandOut
public struct PreorderStandOut: Codable, Sendable, Hashable, Identifiable {
    public let branchId: UUID
    public let collected: Int
    public let endMinute: Int
    public let items: [PreorderItemOut]
    public let name: String
    public let orders: Int
    public let startMinute: Int

    public var id: UUID { branchId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case collected
        case endMinute = "end_minute"
        case items, name, orders
        case startMinute = "start_minute"
    }
}

/// spec: PreorderOrderOut
public struct PreorderOrderOut: Codable, Sendable, Hashable, Identifiable {
    public let branchId: UUID
    public let branchName: String
    public let collectedAt: Date?
    /// Who marked it ("נאסף אצל דנה").
    public let collectedBy: String?
    public let customerName: String
    public let customerPhone: String?
    public let lines: [PreorderLineOut]
    public let number: Int
    public let orderId: UUID
    public let paymentStatus: String
    public let pickupDate: LocalDate
    public let status: String
    public let totalAgorot: Int
    public let windowEnd: Int?
    public let windowStart: Int?

    public var id: UUID { orderId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case branchName = "branch_name"
        case collectedAt = "collected_at"
        case collectedBy = "collected_by"
        case customerName = "customer_name"
        case customerPhone = "customer_phone"
        case lines, number
        case orderId = "order_id"
        case paymentStatus = "payment_status"
        case pickupDate = "pickup_date"
        case status
        case totalAgorot = "total_agorot"
        case windowEnd = "window_end"
        case windowStart = "window_start"
    }
}

/// spec: PreorderOut
public struct PreorderOut: Codable, Sendable, Hashable, Identifiable {
    public let accepting: Bool
    public let collected: Int
    public let cutoffAt: Date
    public let id: UUID
    /// The customers' page (`/preorder` on the business's host).
    public let link: String
    public let note: String?
    public let occasionKey: String?
    public let orderList: [PreorderOrderOut]
    public let orders: Int
    public let paidAgorot: Int
    public let pickupDate: LocalDate
    public let stands: [PreorderStandOut]
    public let status: PreorderStatus
    public let title: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case accepting, collected
        case cutoffAt = "cutoff_at"
        case id, link, note
        case occasionKey = "occasion_key"
        case orderList = "order_list"
        case orders
        case paidAgorot = "paid_agorot"
        case pickupDate = "pickup_date"
        case stands, status, title
    }
}

/// spec: PreorderItemIn
public struct PreorderItemIn: Codable, Sendable, Hashable {
    public let cap: Int
    /// nil: the product's own price.
    public let priceAgorot: Int?
    public let productId: UUID

    public init(productId: UUID, cap: Int, priceAgorot: Int? = nil) {
        self.productId = productId
        self.cap = cap
        self.priceAgorot = priceAgorot
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case cap
        case priceAgorot = "price_agorot"
        case productId = "product_id"
    }
}

/// spec: PreorderStandIn
public struct PreorderStandIn: Codable, Sendable, Hashable {
    public let branchId: UUID
    public let endMinute: Int
    public let items: [PreorderItemIn]
    public let startMinute: Int

    public init(branchId: UUID, startMinute: Int, endMinute: Int, items: [PreorderItemIn]) {
        self.branchId = branchId
        self.startMinute = startMinute
        self.endMinute = endMinute
        self.items = items
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case endMinute = "end_minute"
        case items
        case startMinute = "start_minute"
    }
}

/// spec: PreorderIn
public struct PreorderIn: Codable, Sendable, Hashable {
    public let cutoffAt: Date?
    public let note: String?
    public let occasionKey: String?
    public let pickupDate: LocalDate
    public let stands: [PreorderStandIn]
    public let title: String

    public init(
        title: String, pickupDate: LocalDate, cutoffAt: Date?, stands: [PreorderStandIn],
        occasionKey: String? = nil, note: String? = nil
    ) {
        self.title = title
        self.pickupDate = pickupDate
        self.cutoffAt = cutoffAt
        self.stands = stands
        self.occasionKey = occasionKey
        self.note = note
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case cutoffAt = "cutoff_at"
        case note
        case occasionKey = "occasion_key"
        case pickupDate = "pickup_date"
        case stands, title
    }
}

/// spec: PreorderStatusIn
public struct PreorderStatusIn: Codable, Sendable, Hashable {
    public let status: String

    public init(open: Bool) { status = open ? "open" : "closed" }

    enum CodingKeys: String, CodingKey, CaseIterable { case status }
}

/// spec: CollectIn
public struct CollectIn: Codable, Sendable, Hashable {
    public let branchId: UUID?

    public init(branchId: UUID? = nil) { self.branchId = branchId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
    }
}

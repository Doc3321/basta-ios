import Foundation

// Stands, the stall's week and the chain's configuration (WP3): the stand's map point, opening
// hours and managers (`chain/router.py`, `shop/branches_router.py`), the stall's weekly
// schedule, places and holiday setting (`stall/router.py`), the chain alerts' thresholds, the
// demo chain and one employee's station of the day (`stall_ops`).

// MARK: the stands (`/v1/chain/branches`, `/v1/chain/cities`)

/// Someone who can be made a stand's manager (`BranchesOut.members`).
/// spec: MemberOptionOut
public struct MemberOptionOut: Codable, Sendable, Hashable, Identifiable {
    public let name: String
    public let role: String
    public let userId: UUID

    public var id: UUID { userId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case name, role
        case userId = "user_id"
    }
}

/// A built-in city: its centre is the stand's map point when picked by city.
/// spec: CityOut
public struct CityOut: Codable, Sendable, Hashable, Identifiable {
    public let en: String
    public let he: String
    public let key: String
    public let lat: Double
    public let lng: Double

    public var id: String { key }

    enum CodingKeys: String, CodingKey, CaseIterable { case en, he, key, lat, lng }
}

/// `PUT /v1/chain/branches/{id}/place`: a city's centre (`cityKey`) or typed coordinates, the
/// stand's short code, and its own presence radius (nil: the business's). The radius is always
/// sent (null clears it), like the web; the API leaves it as it is only when absent.
/// spec: BranchPlaceIn
public struct BranchPlaceIn: Codable, Sendable, Hashable {
    public var cityKey: String?
    public var code: String?
    public var lat: Double?
    public var lng: Double?
    public var presenceRadiusM: Int?

    public init(cityKey: String? = nil, code: String? = nil, lat: Double? = nil, lng: Double? = nil, presenceRadiusM: Int? = nil) {
        self.cityKey = cityKey
        self.code = code
        self.lat = lat
        self.lng = lng
        self.presenceRadiusM = presenceRadiusM
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case cityKey = "city_key"
        case code, lat, lng
        case presenceRadiusM = "presence_radius_m"
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(cityKey, forKey: .cityKey)
        try c.encodeIfPresent(lat, forKey: .lat)
        try c.encodeIfPresent(lng, forKey: .lng)
        // Always sent: null = "no code" / "the business's radius".
        if let code { try c.encode(code, forKey: .code) } else { try c.encodeNil(forKey: .code) }
        if let presenceRadiusM {
            try c.encode(presenceRadiusM, forKey: .presenceRadiusM)
        } else {
            try c.encodeNil(forKey: .presenceRadiusM)
        }
    }
}

/// `PUT /v1/shop/branches/{id}/managers`: the stand's managers (replaces the list).
/// spec: BranchManagersIn
public struct BranchManagersIn: Codable, Sendable, Hashable {
    public var userIds: [UUID]?

    public init(userIds: [UUID]) { self.userIds = userIds }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case userIds = "user_ids"
    }
}

// MARK: chain alerts and the demo chain

/// The chain alerts' switches and thresholds (`GET`/`PUT /v1/chain/alerts/settings`). Every
/// field is optional in the spec; the API answers with its defaults filled in.
/// spec: AlertSettingsIO
public struct AlertSettingsIO: Codable, Sendable, Hashable {
    public var cashThresholdAgorot: Int?
    public var disabledRules: [String]?
    public var openGraceMinutes: Int?
    public var orderLeadMinutes: Int?
    public var push: Bool?
    public var salesCheckMinute: Int?
    public var salesDropPct: Int?
    public var soldOutBeforeMinute: Int?
    public var voidsThreshold: Int?

    public init(
        cashThresholdAgorot: Int? = nil, disabledRules: [String]? = nil, openGraceMinutes: Int? = nil,
        orderLeadMinutes: Int? = nil, push: Bool? = nil, salesCheckMinute: Int? = nil,
        salesDropPct: Int? = nil, soldOutBeforeMinute: Int? = nil, voidsThreshold: Int? = nil
    ) {
        self.cashThresholdAgorot = cashThresholdAgorot
        self.disabledRules = disabledRules
        self.openGraceMinutes = openGraceMinutes
        self.orderLeadMinutes = orderLeadMinutes
        self.push = push
        self.salesCheckMinute = salesCheckMinute
        self.salesDropPct = salesDropPct
        self.soldOutBeforeMinute = soldOutBeforeMinute
        self.voidsThreshold = voidsThreshold
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case cashThresholdAgorot = "cash_threshold_agorot"
        case disabledRules = "disabled_rules"
        case openGraceMinutes = "open_grace_minutes"
        case orderLeadMinutes = "order_lead_minutes"
        case push
        case salesCheckMinute = "sales_check_minute"
        case salesDropPct = "sales_drop_pct"
        case soldOutBeforeMinute = "sold_out_before_minute"
        case voidsThreshold = "voids_threshold"
    }
}

/// What the demo chain holds after a load or a refresh (`POST /v1/chain/demo[/reset]`).
/// spec: DemoChainOut
public struct DemoChainOut: Codable, Sendable, Hashable {
    public let alerts: Int
    public let branches: Int
    public let orders: Int
    public let sales: Int
    public let workers: Int

    enum CodingKeys: String, CodingKey, CaseIterable { case alerts, branches, orders, sales, workers }
}

// MARK: one employee's station of the day (`GET /v1/stall-ops/stations/{id}`)

/// The live board's drawer: the station's supplied / sold / left per product and its ledger.
/// spec: StationDetailOut
public struct StationDetailOut: Codable, Sendable, Hashable {
    public let branchId: UUID
    public let branchName: String
    public let byMethod: [String: Int]
    public let day: LocalDate
    public let discountsCount: Int
    public let lastSaleAt: Date?
    public let ledger: [LedgerEntryOut]
    public let left: Int
    public let openingFloatAgorot: Int
    public let products: [StationProductOut]
    public let salesAgorot: Int
    public let salesCount: Int
    public let shiftOpen: Bool
    public let sold: Int
    public let stationId: UUID?
    public let status: String
    public let supplied: Int
    public let workerId: UUID
    public let workerName: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case branchName = "branch_name"
        case byMethod = "by_method"
        case day
        case discountsCount = "discounts_count"
        case lastSaleAt = "last_sale_at"
        case ledger, left
        case openingFloatAgorot = "opening_float_agorot"
        case products
        case salesAgorot = "sales_agorot"
        case salesCount = "sales_count"
        case shiftOpen = "shift_open"
        case sold
        case stationId = "station_id"
        case status, supplied
        case workerId = "worker_id"
        case workerName = "worker_name"
    }
}

/// One stock movement on a station (issued, received, sold, waste, returned, transfers, …).
/// spec: LedgerEntryOut
public struct LedgerEntryOut: Codable, Sendable, Hashable, Identifiable {
    public let createdAt: Date
    public let hasPhoto: Bool
    public let id: UUID
    public let kind: String
    public let note: String?
    public let productId: UUID
    public let productName: String
    public let quantity: Int
    public let reason: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case createdAt = "created_at"
        case hasPhoto = "has_photo"
        case id, kind, note
        case productId = "product_id"
        case productName = "product_name"
        case quantity, reason
    }
}

// MARK: the stall's week (`/v1/stall/schedule`, `/v1/stall/places`, `/v1/stall/settings`)

/// One weekly opening: a place on a weekday from `start` to `end` ("HH:MM"; an end at or before
/// the start runs past midnight).
/// spec: StallSlotOut
public struct StallSlotOut: Codable, Sendable, Hashable, Identifiable {
    public let end: String
    public let id: UUID
    public let overnight: Bool
    public let placeId: UUID
    public let start: String
    public let weekday: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case end, id, overnight
        case placeId = "place_id"
        case start, weekday
    }
}

/// spec: SlotIn
public struct SlotIn: Codable, Sendable, Hashable {
    public var end: String
    public var placeId: UUID
    public var start: String
    public var weekday: Int

    public init(placeId: UUID, weekday: Int, start: String, end: String) {
        self.placeId = placeId
        self.weekday = weekday
        self.start = start
        self.end = end
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case end
        case placeId = "place_id"
        case start, weekday
    }
}

/// The whole week, saved at once (60 slots at most).
/// spec: ScheduleIn
public struct ScheduleIn: Codable, Sendable, Hashable {
    public var slots: [SlotIn]

    public init(slots: [SlotIn]) { self.slots = slots }

    enum CodingKeys: String, CodingKey, CaseIterable { case slots }
}

/// A saved place (name 80, address and note 200 characters at most).
/// spec: PlaceIn
public struct PlaceIn: Codable, Sendable, Hashable {
    public var address: String?
    public var name: String
    public var note: String?

    public init(name: String, address: String?, note: String?) {
        self.name = name
        self.address = address
        self.note = note
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case address, name, note }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        // An emptied field clears it (null), like the web.
        if let address { try c.encode(address, forKey: .address) } else { try c.encodeNil(forKey: .address) }
        if let note { try c.encode(note, forKey: .note) } else { try c.encodeNil(forKey: .note) }
    }
}

/// spec: StallSettingsIn
public struct StallSettingsIn: Codable, Sendable, Hashable {
    public var closedOnHolidays: Bool

    public init(closedOnHolidays: Bool) { self.closedOnHolidays = closedOnHolidays }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case closedOnHolidays = "closed_on_holidays"
    }
}

/// An upcoming Israeli holiday and whether the stall is closed then.
/// spec: HolidayOut
public struct HolidayOut: Codable, Sendable, Hashable {
    public let closed: Bool
    public let date: LocalDate
    public let nameEn: String
    public let nameHe: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case closed, date
        case nameEn = "name_en"
        case nameHe = "name_he"
    }
}

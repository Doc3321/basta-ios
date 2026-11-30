import Foundation

// The stand app's layout (tabs בית · עובדים · רישום מכירה · מלאי · עוד): adding a product from
// the Stock tab or the menu editor (`POST /v1/shop/products`, its photo through the menu tile),
// adding a worker (`POST /v1/shop/workers`) and inviting them to the employee app
// (`POST|DELETE /v1/stall-ops/workers/{id}/invite`), and the optional fields the web may add to
// the control center's answers (read tolerantly, the screens hide what is absent).

/// spec: ShopProductIn
public struct ShopProductIn: Codable, Sendable, Hashable {
    public let categoryId: UUID?
    public let nameEn: String?
    public let nameHe: String
    public let photoIds: [UUID]?
    public let priceAgorot: Int

    public init(nameHe: String, priceAgorot: Int, nameEn: String? = nil, categoryId: UUID? = nil, photoIds: [UUID] = []) {
        self.nameHe = nameHe
        self.priceAgorot = priceAgorot
        self.nameEn = nameEn
        self.categoryId = categoryId
        self.photoIds = photoIds.isEmpty ? nil : photoIds
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case categoryId = "category_id"
        case nameEn = "name_en"
        case nameHe = "name_he"
        case photoIds = "photo_ids"
        case priceAgorot = "price_agorot"
    }
}

/// What the app reads back from a product (`ShopProductOut`): a created or edited one, a
/// restored one, and the rows of "מוצרים בארכיון" (`GET /v1/shop/products?archived=true`).
/// spec: ShopProductOut
public struct ShopProductCreatedOut: Codable, Sendable, Hashable, Identifiable {
    public let archived: Bool
    public let id: UUID
    public let nameEn: String
    public let nameHe: String
    public let photos: [ShopPhotoOut]
    public let priceAgorot: Int

    public var productID: UUID? { id }

    public func name(locale: String) -> String {
        locale == "en" && !nameEn.isEmpty ? nameEn : nameHe
    }

    /// The first photo once it is clean (its signed link), for a thumbnail.
    public var photoUrl: String? { photos.first(where: { $0.url != nil })?.url }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case archived, id
        case nameEn = "name_en"
        case nameHe = "name_he"
        case photos
        case priceAgorot = "price_agorot"
    }
}

/// A product photo: the file id, its signed link once the scan passed, `processing` / `ready`.
/// spec: ShopPhotoOut
public struct ShopPhotoOut: Codable, Sendable, Hashable {
    public let id: UUID
    public let status: String
    public let url: String?

    enum CodingKeys: String, CodingKey, CaseIterable { case id, status, url }
}

/// A new stand worker (`POST /v1/shop/workers`, `shop:manage`): the till PIN is required.
/// spec: WorkerCreateIn
public struct WorkerCreateIn: Codable, Sendable, Hashable {
    public let active: Bool?
    public let branchIds: [UUID]?
    /// Their Gmail for "Continue with Google" (optional).
    public let googleEmail: String?
    public let name: String
    public let phone: String?
    public let pin: String

    public init(name: String, pin: String, phone: String?, branchIds: [UUID], googleEmail: String? = nil) {
        self.name = name
        self.pin = pin
        self.phone = phone
        self.branchIds = branchIds
        self.googleEmail = googleEmail
        self.active = true
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case active
        case branchIds = "branch_ids"
        case googleEmail = "google_email"
        case name, phone, pin
    }
}

/// A new stand from the new-worker sheet ("+ דוכן חדש", `POST /v1/shop/branches`), or a stand
/// edited in "דוכנים" (`PUT /v1/shop/branches/{id}` replaces every field, so an edit sends the
/// hours and position it read back unchanged).
/// spec: BranchIn
public struct BranchIn: Codable, Sendable, Hashable {
    public let active: Bool?
    public let address: String?
    public let city: String?
    public let hours: [String: JSONValue]?
    public let isDefault: Bool?
    public let name: String
    public let phone: String?
    public let position: Int?

    public init(name: String) {
        self.name = name
        self.active = true
        self.isDefault = false
        self.position = 0
        self.address = nil
        self.city = nil
        self.phone = nil
        self.hours = nil
    }

    public init(
        name: String, address: String?, city: String?, phone: String?, active: Bool,
        hours: [String: JSONValue]?, position: Int, isDefault: Bool
    ) {
        self.name = name
        self.address = address
        self.city = city
        self.phone = phone
        self.active = active
        self.hours = hours
        self.position = position
        self.isDefault = isDefault
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case active, address, city, hours
        case isDefault = "is_default"
        case name, phone, position
    }
}

/// The employee app invite (`POST /v1/stall-ops/workers/{worker_id}/invite`). Not in
/// openapi.json yet (the web is adding it): written by hand, outside the spec check until it
/// lands. `bundle` is a role bundle (`permissions.ROLE_BUNDLES`).
public struct EmployeeInviteIn: Codable, Sendable, Hashable {
    public let bundle: String
    public let phone: String?
    public let sendSms: Bool

    public init(bundle: String, phone: String?, sendSms: Bool) {
        self.bundle = bundle
        self.phone = phone
        self.sendSms = sendSms
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case bundle, phone
        case sendSms = "send_sms"
    }
}

/// The invite link, when it stops working, and whether the SMS went out.
public struct EmployeeInviteOut: Codable, Sendable, Hashable {
    public let expiresAt: Date
    public let smsSent: Bool
    public let url: String

    public init(url: String, expiresAt: Date, smsSent: Bool) {
        self.url = url
        self.expiresAt = expiresAt
        self.smsSent = smsSent
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case expiresAt = "expires_at"
        case smsSent = "sms_sent"
        case url
    }
}

// MARK: optional fields, read tolerantly

/// One answer decoded twice: the spec model and the optional extras next to it (fields another
/// team may add to the same JSON). The extras never fail the decode.
public struct Extended<Base: Decodable & Sendable, Extra: Decodable & Sendable>: Decodable, Sendable {
    public let base: Base
    public let extra: Extra

    public init(base: Base, extra: Extra) {
        self.base = base
        self.extra = extra
    }

    public init(from decoder: any Decoder) throws {
        base = try Base(from: decoder)
        extra = try Extra(from: decoder)
    }
}

/// A JSON key by name, for fields that may or may not be there.
struct LooseKey: CodingKey {
    let stringValue: String
    var intValue: Int? { nil }

    init(_ name: String) { stringValue = name }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}

extension KeyedDecodingContainer where Key == LooseKey {
    func firstInt(_ names: [String]) -> Int? {
        for name in names {
            if let value = try? decodeIfPresent(Int.self, forKey: LooseKey(name)) { return value }
        }
        return nil
    }

    func firstDouble(_ names: [String]) -> Double? {
        for name in names {
            if let value = try? decodeIfPresent(Double.self, forKey: LooseKey(name)) { return value }
        }
        return nil
    }

    func firstBool(_ names: [String]) -> Bool? {
        for name in names {
            if let value = try? decodeIfPresent(Bool.self, forKey: LooseKey(name)) { return value }
        }
        return nil
    }
}

/// What the control center may add (the forecast against the same weekday, the stock's value).
/// Absent today; the home hides the comparison and computes the value from prices.
public struct ControlExtras: Decodable, Sendable, Hashable {
    /// The same weekday's figure the forecast is compared with.
    public let forecastBaselineAgorot: Int?
    /// The change in percent, when the server sends it.
    public let forecastChangePct: Double?
    public let stockValueAgorot: Int?

    public init(forecastBaselineAgorot: Int? = nil, forecastChangePct: Double? = nil, stockValueAgorot: Int? = nil) {
        self.forecastBaselineAgorot = forecastBaselineAgorot
        self.forecastChangePct = forecastChangePct
        self.stockValueAgorot = stockValueAgorot
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        forecastBaselineAgorot = c.firstInt([
            "forecast_compare_agorot", "forecast_same_weekday_agorot", "forecast_baseline_agorot",
            "same_weekday_agorot", "forecast_last_week_agorot", "last_week_agorot",
        ])
        forecastChangePct = c.firstDouble(["forecast_change_pct", "forecast_vs_pct", "forecast_delta_pct"])
        stockValueAgorot = c.firstInt(["stock_value_agorot", "bunches_value_agorot"])
    }
}

/// What one worker's screen may add (the value of the stock they hold).
public struct EmployeeDetailExtras: Decodable, Sendable, Hashable {
    public let stockValueAgorot: Int?

    public init(stockValueAgorot: Int? = nil) { self.stockValueAgorot = stockValueAgorot }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        stockValueAgorot = c.firstInt(["stock_value_agorot", "value_agorot"])
    }
}

/// Whether a worker has an invite waiting (the web may add it to `WorkerOut`).
public struct WorkerInviteExtras: Decodable, Sendable, Hashable {
    public let invitePending: Bool?

    public init(invitePending: Bool? = nil) { self.invitePending = invitePending }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        if let flag = c.firstBool(["invite_pending", "invited"]) {
            invitePending = flag
        } else if (try? c.decodeIfPresent(String.self, forKey: LooseKey("invited_at"))) != nil {
            invitePending = true
        } else {
            invitePending = nil
        }
    }
}

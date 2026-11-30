import Foundation

// "בקשת מלאי" (`stall_ops/restock.py`, `GET`/`POST /v1/station/restock`): the employee picks
// several products and quantities at once; the server sources each from the nearest stands that
// can spare it (pending stand transfers) and the rest as an outside part for a manager. Mirrors
// the web's `components/stall-ops/Restock.tsx`.

/// spec: RestockProductOut
public struct RestockProductOut: Codable, Sendable, Hashable, Identifiable {
    public let category: String?
    /// What the employee holds at this stand today.
    public let held: Int
    public let nameEn: String
    public let nameHe: String
    public let nearbyBranchName: String?
    public let nearbyKm: Double?
    public let nearbySpare: Int?
    public let photoUrl: String?
    public let priceAgorot: Int
    public let productId: UUID
    public let soldToday: Int

    public var id: UUID { productId }

    public init(productId: UUID, nameHe: String, nameEn: String, photoUrl: String? = nil, priceAgorot: Int = 0,
                category: String? = nil, held: Int = 0, soldToday: Int = 0, nearbyBranchName: String? = nil,
                nearbyKm: Double? = nil, nearbySpare: Int? = 0) {
        self.productId = productId
        self.nameHe = nameHe
        self.nameEn = nameEn
        self.photoUrl = photoUrl
        self.priceAgorot = priceAgorot
        self.category = category
        self.held = held
        self.soldToday = soldToday
        self.nearbyBranchName = nearbyBranchName
        self.nearbyKm = nearbyKm
        self.nearbySpare = nearbySpare
    }

    /// `"en"` → the English name when there is one; otherwise Hebrew.
    public func name(locale: String) -> String {
        locale == "en" && !nameEn.isEmpty ? nameEn : nameHe
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case category, held
        case nameEn = "name_en"
        case nameHe = "name_he"
        case nearbyBranchName = "nearby_branch_name"
        case nearbyKm = "nearby_km"
        case nearbySpare = "nearby_spare"
        case photoUrl = "photo_url"
        case priceAgorot = "price_agorot"
        case productId = "product_id"
        case soldToday = "sold_today"
    }
}

/// spec: RestockOut
public struct RestockOut: Codable, Sendable, Hashable {
    public let branchId: UUID
    public let branchName: String
    public let products: [RestockProductOut]

    public init(branchId: UUID, branchName: String, products: [RestockProductOut]) {
        self.branchId = branchId
        self.branchName = branchName
        self.products = products
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case branchName = "branch_name"
        case products
    }
}

/// spec: RestockLineIn
public struct RestockLineIn: Codable, Sendable, Hashable {
    public let productId: UUID
    public let quantity: Int

    public init(productId: UUID, quantity: Int) {
        self.productId = productId
        self.quantity = quantity
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case productId = "product_id"
        case quantity
    }
}

/// spec: RestockIn
public struct RestockIn: Codable, Sendable, Hashable {
    public let branchId: UUID?
    public let clientUuid: String
    public let lines: [RestockLineIn]
    public let note: String?

    public init(lines: [RestockLineIn], clientUuid: String, branchId: UUID? = nil, note: String? = nil) {
        self.lines = lines
        self.clientUuid = clientUuid
        self.branchId = branchId
        self.note = note
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case clientUuid = "client_uuid"
        case lines, note
    }
}

/// spec: RestockSourceOut
public struct RestockSourceOut: Codable, Sendable, Hashable {
    public let branchId: UUID
    public let branchName: String
    public let km: Double?
    public let quantity: Int
    public let transferId: UUID?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case branchName = "branch_name"
        case km, quantity
        case transferId = "transfer_id"
    }
}

/// spec: RestockResultOut
public struct RestockResultOut: Codable, Sendable, Hashable {
    public let fromOutside: Int
    public let fromStands: Int
    public let requests: [SupplyRequestOut]

    enum CodingKeys: String, CodingKey, CaseIterable {
        case fromOutside = "from_outside"
        case fromStands = "from_stands"
        case requests
    }
}

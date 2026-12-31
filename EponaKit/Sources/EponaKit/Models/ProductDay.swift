import Foundation

// One product's day (`GET /v1/stall-ops/products/{id}/today`): units sold out of supplied, left,
// and its money by cash / Bit / PayBox, counted in the product's own word ("קופסאות" for
// strawberry boxes). And the home's units apart per counting word (`inventory.by_unit`).

/// spec: UnitTotalsOut
public struct UnitTotalsOut: Codable, Sendable, Hashable, Identifiable {
    public let added: Int?
    public let left: Int?
    public let movedNet: Int?
    public let opening: Int?
    public let removed: Int?
    public let sold: Int?
    /// opening + added + moved: the "out of how many" for `sold`.
    public let supplied: Int?
    public let unitEn: String
    public let unitHe: String

    public var id: String { unitHe }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case added, left
        case movedNet = "moved_net"
        case opening, removed, sold, supplied
        case unitEn = "unit_en"
        case unitHe = "unit_he"
    }

    public func unit(locale: String) -> String {
        locale == "en" && !unitEn.isEmpty ? unitEn : unitHe
    }
}

/// spec: InventoryOut
public struct InventoryOut: Codable, Sendable, Hashable {
    public let added: Int?
    /// The same figures apart per counting word, the business's word first.
    public let byUnit: [UnitTotalsOut]?
    public let left: Int?
    /// Transfers in minus out, for a viewer who sees only some of the stands.
    public var movedNet: Int? = nil
    public let opening: Int?
    /// Returned to the supplier or written off.
    public var removed: Int? = nil
    public let sold: Int?
    /// What the day's counts don't explain.
    public var unaccounted: Int? = nil

    enum CodingKeys: String, CodingKey, CaseIterable {
        case added
        case byUnit = "by_unit"
        case left
        case movedNet = "moved_net"
        case opening, removed, sold, unaccounted
    }
}

/// spec: ProductDayStandOut
public struct ProductDayStandOut: Codable, Sendable, Hashable, Identifiable {
    public let branchId: UUID
    public let byMethod: [String: Int]?
    public let left: Int?
    public let name: String
    public let revenueAgorot: Int?
    public let sold: Int?
    public let supplied: Int?

    public var id: UUID { branchId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case byMethod = "by_method"
        case left, name
        case revenueAgorot = "revenue_agorot"
        case sold, supplied
    }
}

/// spec: ProductDayOut
public struct ProductDayOut: Codable, Sendable, Hashable {
    public let businessUnitEn: String?
    /// The business's word ("זרים"): the "נספר ב־" picker's first choice.
    public let businessUnitHe: String?
    public let byMethod: [String: Int]?
    public let day: LocalDate
    /// Bit/PayBox whose receipt still waits or has a fault (part of `revenueAgorot`).
    public let heldAgorot: Int?
    public let left: Int?
    public let nameEn: String
    public let nameHe: String
    public let ownUnitEn: String?
    /// The product's own word as set (nil = the business's, or boxes for a carton).
    public let ownUnitHe: String?
    public let photoUrl: String?
    public let productId: UUID
    public let revenueAgorot: Int?
    public let salesCount: Int?
    public let sold: Int?
    public let stands: [ProductDayStandOut]?
    public let supplied: Int?
    public let unitEn: String
    public let unitHe: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case businessUnitEn = "business_unit_en"
        case businessUnitHe = "business_unit_he"
        case byMethod = "by_method"
        case day
        case heldAgorot = "held_agorot"
        case left
        case nameEn = "name_en"
        case nameHe = "name_he"
        case ownUnitEn = "own_unit_en"
        case ownUnitHe = "own_unit_he"
        case photoUrl = "photo_url"
        case productId = "product_id"
        case revenueAgorot = "revenue_agorot"
        case salesCount = "sales_count"
        case sold, stands, supplied
        case unitEn = "unit_en"
        case unitHe = "unit_he"
    }

    public func name(locale: String) -> String {
        locale == "en" && !nameEn.isEmpty ? nameEn : nameHe
    }

    public func unit(locale: String) -> String {
        locale == "en" && !unitEn.isEmpty ? unitEn : unitHe
    }
}

extension API {
    /// One product today (`ops:read`); `branch` limits it to one stand.
    public static func getProductDay(product: UUID, branch: UUID? = nil) -> Endpoint<ProductDayOut> {
        .init(.get, "/v1/stall-ops/products/\(id(product))/today",
              query: [branch.flatMap { q("branch_id", id($0)) }].compactMap { $0 })
    }
}

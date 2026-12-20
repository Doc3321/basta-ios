import Foundation

// Editing a product from the stand app (the Stock tab's list, the menu editor):
// `PATCH /v1/shop/products/{id}` with only the fields that changed, `DELETE` (archived when it has
// history, deleted when never used; 409 `product-in-combo`), `POST .../restore`. Pending in
// openapi.json (`check-models.py` → PENDING_SCHEMAS) while the API lands in parallel.

/// Only the fields that are set go out: nil fields are left out of the JSON, never sent as
/// null. The one exception is clearing a nullable link: `setCategory(nil)` / `setSection(nil)`
/// send `"category_id": null` / `"pos_section_id": null`, which the API reads as "remove it".
/// Build it with `ProductPatchDiff.patch` (only the changed fields).
/// spec: ShopProductPatch
public struct ShopProductPatch: Codable, Sendable, Hashable {
    public var active: Bool?
    public var categoryId: UUID?
    public var kind: String?
    public var nameEn: String?
    public var nameHe: String?
    public var photoIds: [UUID]?
    public var posSectionId: UUID?
    public var posSoldOut: Bool?
    public var priceAgorot: Int?
    /// The word the product is counted in ("קופסאות"); an empty string clears it.
    public var unitEn: String?
    public var unitHe: String?
    /// "Set to null" for `category_id` (not set: the key is left out).
    public private(set) var clearsCategory = false
    /// "Set to null" for `pos_section_id`.
    public private(set) var clearsSection = false

    public init() {}

    /// Nothing to send.
    public var isEmpty: Bool { self == ShopProductPatch() }

    /// A category, or nil to clear it (sent as null).
    public mutating func setCategory(_ id: UUID?) {
        categoryId = id
        clearsCategory = id == nil
    }

    /// A menu section, or nil for "no section" (sent as null).
    public mutating func setSection(_ id: UUID?) {
        posSectionId = id
        clearsSection = id == nil
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case active
        case categoryId = "category_id"
        case kind
        case nameEn = "name_en"
        case nameHe = "name_he"
        case photoIds = "photo_ids"
        case posSectionId = "pos_section_id"
        case posSoldOut = "pos_sold_out"
        case priceAgorot = "price_agorot"
        case unitEn = "unit_en"
        case unitHe = "unit_he"
    }
}

extension ShopProductPatch {
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        active = try c.decodeIfPresent(Bool.self, forKey: .active)
        categoryId = try c.decodeIfPresent(UUID.self, forKey: .categoryId)
        kind = try c.decodeIfPresent(String.self, forKey: .kind)
        nameEn = try c.decodeIfPresent(String.self, forKey: .nameEn)
        nameHe = try c.decodeIfPresent(String.self, forKey: .nameHe)
        photoIds = try c.decodeIfPresent([UUID].self, forKey: .photoIds)
        posSectionId = try c.decodeIfPresent(UUID.self, forKey: .posSectionId)
        posSoldOut = try c.decodeIfPresent(Bool.self, forKey: .posSoldOut)
        priceAgorot = try c.decodeIfPresent(Int.self, forKey: .priceAgorot)
        unitEn = try c.decodeIfPresent(String.self, forKey: .unitEn)
        unitHe = try c.decodeIfPresent(String.self, forKey: .unitHe)
        clearsCategory = c.contains(.categoryId) && categoryId == nil
        clearsSection = c.contains(.posSectionId) && posSectionId == nil
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(active, forKey: .active)
        if let categoryId {
            try c.encode(categoryId, forKey: .categoryId)
        } else if clearsCategory {
            try c.encodeNil(forKey: .categoryId)
        }
        try c.encodeIfPresent(kind, forKey: .kind)
        try c.encodeIfPresent(nameEn, forKey: .nameEn)
        try c.encodeIfPresent(nameHe, forKey: .nameHe)
        try c.encodeIfPresent(photoIds, forKey: .photoIds)
        if let posSectionId {
            try c.encode(posSectionId, forKey: .posSectionId)
        } else if clearsSection {
            try c.encodeNil(forKey: .posSectionId)
        }
        try c.encodeIfPresent(posSoldOut, forKey: .posSoldOut)
        try c.encodeIfPresent(priceAgorot, forKey: .priceAgorot)
        try c.encodeIfPresent(unitEn, forKey: .unitEn)
        try c.encodeIfPresent(unitHe, forKey: .unitHe)
    }
}

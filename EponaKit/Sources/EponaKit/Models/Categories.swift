import Foundation

// Product categories (`/v1/shop/categories`, `shop/router.py`; the web's `CatalogScreen`):
// listed with `shop:read`, added, renamed, hidden, reordered and deleted with `shop:manage`.
// Deleting one keeps its products, without a category. The read model is `ShopCategoryOut`
// (`Shop.swift`).

/// `POST` / `PUT /v1/shop/categories[/{id}]`: `PUT` replaces every field, so the screen sends
/// them all.
/// spec: ShopCategoryIn
public struct ShopCategoryIn: Codable, Sendable, Hashable {
    public var hidden: Bool?
    public var nameEn: String?
    public var nameHe: String
    public var position: Int?

    public init(nameHe: String, nameEn: String = "", position: Int = 0, hidden: Bool = false) {
        self.nameHe = nameHe
        self.nameEn = nameEn
        self.position = position
        self.hidden = hidden
    }

    /// The category as it is, to change one field and send it back.
    public init(_ category: ShopCategoryOut) {
        self.init(nameHe: category.nameHe, nameEn: category.nameEn ?? "", position: category.position ?? 0,
                  hidden: category.hidden ?? false)
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case hidden, position
        case nameEn = "name_en"
        case nameHe = "name_he"
    }
}

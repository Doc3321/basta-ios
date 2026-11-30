import Foundation

// The product sheet in edit mode (Stock tab, menu editor): what the owner sees, the price they
// type, and the patch that carries only what they changed. Pure, tested in `ProductEditTests`.

/// The sheet's fields as the owner sees them (names as typed, the price as text).
public struct ProductDraft: Sendable, Hashable {
    public var nameHe: String
    public var nameEn: String
    public var priceText: String
    public var categoryId: UUID?
    public var sectionId: UUID?
    public var soldOut: Bool
    /// The product's photos as they are (the sheet shows the first; changes go through
    /// `ProductPhotoChange`).
    public var photoIds: [UUID]

    public init(
        nameHe: String = "", nameEn: String = "", priceText: String = "", categoryId: UUID? = nil,
        sectionId: UUID? = nil, soldOut: Bool = false, photoIds: [UUID] = []
    ) {
        self.nameHe = nameHe
        self.nameEn = nameEn
        self.priceText = priceText
        self.categoryId = categoryId
        self.sectionId = sectionId
        self.soldOut = soldOut
        self.photoIds = photoIds
    }

    /// Pre-filled from the product's menu tile (`GET /v1/shop/menu`).
    public init(tile: MenuTileOut) {
        self.init(
            nameHe: tile.nameHe, nameEn: tile.nameEn, priceText: ProductPrice.text(tile.priceAgorot),
            categoryId: tile.categoryId, sectionId: tile.sectionId, soldOut: tile.soldOut,
            photoIds: tile.photoIds ?? [])
    }
}

/// What happens to the photo the sheet shows.
public enum ProductPhotoChange: Sendable, Hashable {
    case keep
    /// "הסרת תמונה": the product has no photo afterwards.
    case remove
    /// A new photo (already uploaded as `product_photo`) in front; the others stay behind it.
    case replace(UUID)
}

/// The price the owner types ("70", "12.5", "₪1,250.90") in agorot, within the API's range.
public enum ProductPrice {
    /// `ShopProductIn.price_agorot` maximum (₪100,000).
    public static let maxAgorot = 10_000_000

    public static func parse(_ text: String) -> Int? {
        guard let agorot = Money.parse(text), agorot >= 0, agorot <= maxAgorot else { return nil }
        return agorot
    }

    /// The text field's starting value ("70", "12.5"; no grouping, no symbol).
    public static func text(_ agorot: Int) -> String {
        HandoverMath.cashInput(agorot)
    }
}

public enum ProductEditError: Error, Sendable, Equatable {
    case nameRequired
    case priceInvalid
}

/// Builds `PATCH /v1/shop/products/{id}` from the sheet: only the fields that changed.
public enum ProductPatchDiff {
    /// Can the sheet save at all (a Hebrew name, a valid price)?
    public static func validate(_ edited: ProductDraft) -> ProductEditError? {
        if trimmed(edited.nameHe).isEmpty { return .nameRequired }
        if ProductPrice.parse(edited.priceText) == nil { return .priceInvalid }
        return nil
    }

    public static func patch(
        from original: ProductDraft, to edited: ProductDraft, photo: ProductPhotoChange = .keep
    ) -> Result<ShopProductPatch, ProductEditError> {
        if let failure = validate(edited) { return .failure(failure) }
        var patch = ShopProductPatch()
        let name = trimmed(edited.nameHe)
        if name != trimmed(original.nameHe) { patch.nameHe = name }
        let nameEn = trimmed(edited.nameEn)
        if nameEn != trimmed(original.nameEn) { patch.nameEn = nameEn }
        if let price = ProductPrice.parse(edited.priceText), price != ProductPrice.parse(original.priceText) {
            patch.priceAgorot = price
        }
        if edited.categoryId != original.categoryId { patch.setCategory(edited.categoryId) }
        if edited.sectionId != original.sectionId { patch.setSection(edited.sectionId) }
        if edited.soldOut != original.soldOut { patch.posSoldOut = edited.soldOut }
        if let photos = photoIds(original.photoIds, photo) { patch.photoIds = photos }
        return .success(patch)
    }

    /// The photo list after the change; nil when it stays as it is.
    public static func photoIds(_ current: [UUID], _ change: ProductPhotoChange) -> [UUID]? {
        switch change {
        case .keep:
            return nil
        case .remove:
            return current.isEmpty ? nil : []
        case .replace(let id):
            return Array(([id] + current.dropFirst().filter { $0 != id }).prefix(8))
        }
    }

    private static func trimmed(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

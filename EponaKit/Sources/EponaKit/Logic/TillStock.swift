import Foundation

/// The till's live stock (the web's `pos-logic.ts::afterSale` / `cartUnits`): after a sale, the
/// sold products drop at once (4 roses, sold 1 → 3) without waiting for the next read, and a
/// stand employee's till drops what they no longer hold. The API's next catalog replaces it with
/// its own numbers (`GET /v1/pos/catalog`).
public enum TillStock {
    /// Units per product the cart takes, combination components included.
    public static func units(_ cart: Cart) -> [UUID: Int] {
        var out: [UUID: Int] = [:]
        for line in cart.lines { out[line.item.productId, default: 0] += line.quantity }
        for combo in cart.combos {
            for c in combo.combo.components { out[c.productId, default: 0] += c.quantity * combo.quantity }
        }
        return out
    }

    /// The catalog after `sold` left the till. A seller's own stock (`sellerStock`) keeps only
    /// what they still hold; a stand's till keeps every tile (sold out shows as 0).
    public static func afterSale(_ catalog: PosCatalogOut, sold: [UUID: Int]) -> PosCatalogOut {
        guard !sold.isEmpty else { return catalog }
        let own = catalog.sellerStock == true
        var next = catalog
        next.items = catalog.items.compactMap { item in
            var item = item
            if let left = item.remaining, let n = sold[item.productId] {
                item.remaining = max(left - n, 0)
            }
            return own && (item.remaining ?? 0) <= 0 ? nil : item
        }
        let left = Dictionary(next.items.map { ($0.productId, $0.remaining) }, uniquingKeysWith: { a, _ in a })
        next.combos = catalog.combos?.compactMap { combo in
            var combo = combo
            let counts = combo.components.map { c -> Int? in
                guard let r = left[c.productId] else { return own ? 0 : nil }
                return r.map { $0 / max(c.quantity, 1) }
            }
            let known = counts.compactMap { $0 }
            if combo.remaining != nil || !known.isEmpty {
                combo.remaining = known.min()
            }
            return own && (combo.remaining ?? 0) <= 0 ? nil : combo
        }
        return next
    }

    /// "אין לך כרגע מלאי למכירה": the seller's own stock is loaded and empty.
    public static func noStock(_ catalog: PosCatalogOut?) -> Bool {
        guard let catalog, catalog.sellerStock == true else { return false }
        return catalog.items.isEmpty && (catalog.combos ?? []).isEmpty
    }
}

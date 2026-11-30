import Foundation

// The shop's back office (`shop/router.py`): order actions, the full product editor and the
// shop's setup. `shop:read` reads; writes need `shop:manage` (paid and moves also `pos:sell`).
extension API {
    // MARK: orders

    /// The board's day, optionally one stand and one fulfilment (`pickup` / `delivery`).
    public static func listShopOrdersFiltered(day: LocalDate?, branch: UUID?, fulfilment: String?) -> Endpoint<[ShopOrderOut]> {
        .init(.get, "/v1/shop/orders", query: [
            q("day", day), q("branch_id", branch.map(id)), q("fulfilment", fulfilment),
        ].compactMap { $0 })
    }

    /// One order with its history (`events`).
    public static func getShopOrder(_ order: UUID) -> Endpoint<ShopOrderOut> {
        .init(.get, "/v1/shop/orders/\(id(order))")
    }

    /// The staff note (`shop:manage`); 409 `shop-order-locked` only for content edits.
    public static func updateShopOrder(_ order: UUID, _ body: ShopOrderPatch) -> Endpoint<ShopOrderOut> {
        .json(.patch, "/v1/shop/orders/\(id(order))", body)
    }

    /// Paid at the stall or on delivery; 409 `shop-already-paid` / `shop-no-buyer`.
    public static func markShopOrderPaid(_ order: UUID, _ body: ShopMarkPaidIn) -> Endpoint<ShopOrderOut> {
        .json(.post, "/v1/shop/orders/\(id(order))/paid", body)
    }

    /// Managers only; 409 `shop-not-paid`, 502 when the payment provider refused.
    public static func refundShopOrder(_ order: UUID) -> Endpoint<ShopOrderOut> {
        .init(.post, "/v1/shop/orders/\(id(order))/refund")
    }

    /// One coordination text to a gift's recipient; 409 `shop-no-recipient`, 429 after five a day.
    public static func messageShopRecipient(_ order: UUID, _ body: ShopRecipientMessageIn) -> Endpoint<ShopRecipientMessageOut> {
        .json(.post, "/v1/shop/orders/\(id(order))/recipient-message", body)
    }

    public static func bulkShopOrderStatus(_ body: ShopBulkStatusIn) -> Endpoint<ShopBulkStatusOut> {
        .json(.post, "/v1/shop/orders/bulk-status", body)
    }

    // MARK: products

    /// Every product with all its fields (the catalog list).
    public static func listShopProductDetails() -> Endpoint<[ShopProductDetailOut]> {
        .init(.get, "/v1/shop/products")
    }

    public static func getShopProduct(_ product: UUID) -> Endpoint<ShopProductDetailOut> {
        .init(.get, "/v1/shop/products/\(id(product))")
    }

    public static func createShopProductFull(_ body: ShopProductEditIn) -> Endpoint<ShopProductDetailOut> {
        .json(.post, "/v1/shop/products", body)
    }

    /// Replaces every field (409 `product-code-taken` when the SKU or barcode is another's).
    public static func updateShopProduct(_ product: UUID, _ body: ShopProductEditIn) -> Endpoint<ShopProductDetailOut> {
        .json(.put, "/v1/shop/products/\(id(product))", body)
    }

    /// The AI draft from a `product_photo` upload (402 `credits-exhausted`).
    public static func draftShopProduct(_ body: ProductDraftIn) -> Endpoint<ProductDraftOut> {
        .json(.post, "/v1/shop/products/draft", body)
    }

    // MARK: setup

    public static func getShopSettings() -> Endpoint<ShopSettingsOut> { .init(.get, "/v1/shop/settings") }

    public static func updateShopSettings(_ body: ShopSettingsIn) -> Endpoint<ShopSettingsOut> {
        .json(.put, "/v1/shop/settings", body)
    }

    public static func getShopFulfilment() -> Endpoint<ShopFulfilmentOut> { .init(.get, "/v1/shop/fulfilment") }

    public static func updateShopFulfilment(_ body: ShopFulfilmentIn) -> Endpoint<ShopFulfilmentOut> {
        .json(.put, "/v1/shop/fulfilment", body)
    }

    public static func getLoyaltyProgram() -> Endpoint<LoyaltyProgramOut> { .init(.get, "/v1/loyalty/program") }

    public static func updateLoyaltyProgram(_ body: LoyaltyProgramIn) -> Endpoint<LoyaltyProgramOut> {
        .json(.put, "/v1/loyalty/program", body)
    }
}

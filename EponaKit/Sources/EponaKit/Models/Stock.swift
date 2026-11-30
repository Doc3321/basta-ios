import Foundation

// Today's stock per stand (`/v1/shop/stock`), end-of-day deals (`/v1/insights/markdowns`) and
// reopening a closed day (`/v1/stall-ops/closes/{id}/reopen`). Stock changes only through the
// shop's conditional update; a deal is today's price for one product at one stand.

/// spec: ShopStockOut
public struct ShopStockOut: Codable, Sendable, Hashable, Identifiable {
    public let branchId: UUID
    public let day: LocalDate
    public let nameHe: String
    public let productId: UUID
    /// nil: not counted (unlimited).
    public let quantity: Int?
    public let remaining: Int?
    public let sold: Int
    public let soldOut: Bool

    public var id: UUID { productId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case day
        case nameHe = "name_he"
        case productId = "product_id"
        case quantity, remaining, sold
        case soldOut = "sold_out"
    }
}

/// spec: ShopStockIn
public struct ShopStockIn: Codable, Sendable, Hashable {
    public let branchId: UUID?
    public let day: LocalDate
    public let quantity: Int?
    public let soldOut: Bool?

    public init(branchId: UUID?, day: LocalDate, quantity: Int?, soldOut: Bool) {
        self.branchId = branchId
        self.day = day
        self.quantity = quantity
        self.soldOut = soldOut
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case day, quantity
        case soldOut = "sold_out"
    }
}

/// spec: MarkdownsOut
public struct MarkdownsOut: Codable, Sendable, Hashable {
    public let active: [OverrideOut]
    public let branch: String
    public let branchId: UUID
    public let leadMinutes: Int
    public let minutesToClose: Int?
    public let suggestions: [MarkdownOut]

    enum CodingKeys: String, CodingKey, CaseIterable {
        case active, branch
        case branchId = "branch_id"
        case leadMinutes = "lead_minutes"
        case minutesToClose = "minutes_to_close"
        case suggestions
    }
}

/// spec: OverrideOut
public struct OverrideOut: Codable, Sendable, Hashable, Identifiable {
    public let branchId: UUID
    public let day: LocalDate
    public let id: UUID
    public let priceAgorot: Int
    public let product: String
    public let productId: UUID
    public let regularAgorot: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case day, id
        case priceAgorot = "price_agorot"
        case product
        case productId = "product_id"
        case regularAgorot = "regular_agorot"
    }
}

/// spec: MarkdownOut
public struct MarkdownOut: Codable, Sendable, Hashable, Identifiable {
    public let branchId: UUID
    public let cappedByCost: Bool
    public let discountPct: Int
    public let expectedLeft: Int
    public let floorAgorot: Int?
    public let left: Int
    public let name: String
    public let newPriceAgorot: Int
    public let priceAgorot: Int
    public let productId: UUID

    public var id: UUID { productId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case cappedByCost = "capped_by_cost"
        case discountPct = "discount_pct"
        case expectedLeft = "expected_left"
        case floorAgorot = "floor_agorot"
        case left, name
        case newPriceAgorot = "new_price_agorot"
        case priceAgorot = "price_agorot"
        case productId = "product_id"
    }
}

/// spec: ApplyMarkdownIn
public struct ApplyMarkdownIn: Codable, Sendable, Hashable {
    public let branchId: UUID
    public let broadcast: Bool?
    public let locale: String?
    public let priceAgorot: Int
    public let productId: UUID

    public init(branchId: UUID, productId: UUID, priceAgorot: Int, locale: AppLocale) {
        self.branchId = branchId
        self.productId = productId
        self.priceAgorot = priceAgorot
        self.locale = locale.rawValue
        self.broadcast = false
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case broadcast, locale
        case priceAgorot = "price_agorot"
        case productId = "product_id"
    }
}

/// spec: ApplyMarkdownOut
public struct ApplyMarkdownOut: Codable, Sendable, Hashable {
    public let broadcastId: UUID?
    public let applied: OverrideOut
    /// A ready text for the customers' WhatsApp group (the share sheet).
    public let shareText: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case broadcastId = "broadcast_id"
        case applied = "override"
        case shareText = "share_text"
    }
}

/// spec: ReopenIn
public struct ReopenIn: Codable, Sendable, Hashable {
    public let reason: String

    public init(reason: String) { self.reason = reason }

    enum CodingKeys: String, CodingKey, CaseIterable { case reason }
}

extension API {
    // MARK: stock (`shop/router.py`: reading `shop:read`, setting `shop:manage`)

    public static func listShopStock(day: LocalDate? = nil, branch: UUID? = nil) -> Endpoint<[ShopStockOut]> {
        .init(.get, "/v1/shop/stock", query: [q("day", day), q("branch_id", branch.map(id))].compactMap { $0 })
    }
    public static func setShopStock(_ product: UUID, _ body: ShopStockIn) -> Endpoint<ShopStockOut> {
        .json(.put, "/v1/shop/stock/\(id(product))", body)
    }

    // MARK: end-of-day deals (`insights/router.py`, `shop:manage`)

    public static func getMarkdowns(branch: UUID? = nil) -> Endpoint<MarkdownsOut> {
        .init(.get, "/v1/insights/markdowns", query: [q("branch_id", branch.map(id))].compactMap { $0 })
    }
    public static func applyMarkdown(_ body: ApplyMarkdownIn) -> Endpoint<ApplyMarkdownOut> {
        .json(.post, "/v1/insights/markdowns/apply", body)
    }
    public static func endMarkdown(_ deal: UUID) -> Endpoint<OverrideOut> {
        .init(.post, "/v1/insights/markdowns/\(id(deal))/end")
    }

    // MARK: managers' extras (`stall_ops/ops_router.py`)

    /// Rankings across the stands (`ops:read`).
    public static func getOpsLeaderboard(period: StallPeriod = .week, branch: UUID? = nil) -> Endpoint<StallLeaderboardOut> {
        .init(.get, "/v1/stall-ops/leaderboard",
              query: [q("period", period.rawValue), q("branch_id", branch.map(id))].compactMap { $0 })
    }
    /// Reopens a closed day (`ops:manage`, audited).
    public static func reopenClose(_ close: UUID, _ body: ReopenIn) -> Endpoint<CloseOut> {
        .json(.post, "/v1/stall-ops/closes/\(id(close))/reopen", body)
    }
}

import Foundation

// MARK: the profit calculator (`GET /v1/stall-ops/profit`, `PUT /v1/stall-ops/profit/costs`)

/// spec: ProfitTotalsOut
public struct ProfitTotalsOut: Codable, Sendable, Hashable {
    /// Competition cash bonuses won in the period (nil from older servers: none).
    public let bonusesAgorot: Int?
    public let expensesAgorot: Int
    public let goodsAgorot: Int
    /// Workers' pay from their shift hours × rate + commission.
    public let laborAgorot: Int
    /// Net over revenue without VAT, in percent (nil without sales).
    public let marginPct: Double?
    /// "נשאר בכיס": revenue − VAT − goods − waste − workers − expenses.
    public let netAgorot: Int
    public let netRevenueAgorot: Int
    /// What stays from each unit sold (nil without sales).
    public let perUnitAgorot: Int?
    /// Revenue including VAT.
    public let revenueAgorot: Int
    public let units: Int
    public let vatAgorot: Int
    public let wasteAgorot: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case bonusesAgorot = "bonuses_agorot"
        case expensesAgorot = "expenses_agorot"
        case goodsAgorot = "goods_agorot"
        case laborAgorot = "labor_agorot"
        case marginPct = "margin_pct"
        case netAgorot = "net_agorot"
        case netRevenueAgorot = "net_revenue_agorot"
        case perUnitAgorot = "per_unit_agorot"
        case revenueAgorot = "revenue_agorot"
        case units
        case vatAgorot = "vat_agorot"
        case wasteAgorot = "waste_agorot"
    }
}

/// "סיכום יום": the owner's simple view of the period, never with VAT: what came in, the flowers
/// added to stock × their cost, wages, competition bonuses, other expenses and the net.
/// spec: DaySummaryOut
public struct DaySummaryOut: Codable, Sendable, Hashable {
    public let bonusesAgorot: Int
    /// The business's daily wage per worker (the per-worker overrides aside).
    public let dailyWageAgorot: Int
    public let expensesAgorot: Int
    public let flowersAgorot: Int
    public let netAgorot: Int
    public let revenueAgorot: Int
    public let wagesAgorot: Int
    public let workerDays: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case bonusesAgorot = "bonuses_agorot"
        case dailyWageAgorot = "daily_wage_agorot"
        case expensesAgorot = "expenses_agorot"
        case flowersAgorot = "flowers_agorot"
        case netAgorot = "net_agorot"
        case revenueAgorot = "revenue_agorot"
        case wagesAgorot = "wages_agorot"
        case workerDays = "worker_days"
    }
}

/// spec: ProfitStandOut
public struct ProfitStandOut: Codable, Sendable, Hashable, Identifiable {
    public let branchId: UUID
    public let expensesAgorot: Int
    public let goodsAgorot: Int
    public let laborAgorot: Int
    public let marginPct: Double?
    public let name: String
    public let netAgorot: Int
    public let netRevenueAgorot: Int
    public let perUnitAgorot: Int?
    public let revenueAgorot: Int
    public let units: Int
    public let vatAgorot: Int
    public let wasteAgorot: Int

    public var id: UUID { branchId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case expensesAgorot = "expenses_agorot"
        case goodsAgorot = "goods_agorot"
        case laborAgorot = "labor_agorot"
        case marginPct = "margin_pct"
        case name
        case netAgorot = "net_agorot"
        case netRevenueAgorot = "net_revenue_agorot"
        case perUnitAgorot = "per_unit_agorot"
        case revenueAgorot = "revenue_agorot"
        case units
        case vatAgorot = "vat_agorot"
        case wasteAgorot = "waste_agorot"
    }
}

/// spec: ProfitProductOut
public struct ProfitProductOut: Codable, Sendable, Hashable, Identifiable {
    /// The average price it actually sold for (discounts, combos), nil without sales.
    public let avgPriceAgorot: Int?
    /// The owner's cost per unit (nil: not set, its goods count as 0).
    public let costAgorot: Int?
    public let goodsAgorot: Int
    public let nameEn: String
    public let nameHe: String
    public let netAgorot: Int
    public let netRevenueAgorot: Int
    public let perUnitAgorot: Int?
    /// The list price.
    public let priceAgorot: Int
    public let productId: UUID
    public let revenueAgorot: Int
    /// Its share of the workers and expenses.
    public let shareAgorot: Int
    public let units: Int
    public let wasteAgorot: Int
    public let wasteUnits: Int

    public var id: UUID { productId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case avgPriceAgorot = "avg_price_agorot"
        case costAgorot = "cost_agorot"
        case goodsAgorot = "goods_agorot"
        case nameEn = "name_en"
        case nameHe = "name_he"
        case netAgorot = "net_agorot"
        case netRevenueAgorot = "net_revenue_agorot"
        case perUnitAgorot = "per_unit_agorot"
        case priceAgorot = "price_agorot"
        case productId = "product_id"
        case revenueAgorot = "revenue_agorot"
        case shareAgorot = "share_agorot"
        case units
        case wasteAgorot = "waste_agorot"
        case wasteUnits = "waste_units"
    }

    public func name(locale: String) -> String {
        locale == "en" && !nameEn.isEmpty ? nameEn : nameHe
    }
}

/// spec: ProfitOut
public struct ProfitOut: Codable, Sendable, Hashable {
    public let end: LocalDate
    /// עוסק פטור: no VAT line.
    public let exempt: Bool
    /// Products sold in the period without a cost (their goods count as 0).
    public let missingCost: [UUID]
    public let products: [ProfitProductOut]
    /// "חישוב נוכחי" (`current=true`): where the running calculation starts (the last
    /// "אפס מחשבון", else the start of today).
    public let since: Date?
    public let stands: [ProfitStandOut]
    public let start: LocalDate
    /// "סיכום יום" (nil from older servers).
    public let summary: DaySummaryOut?
    public let totals: ProfitTotalsOut
    /// VAT in basis points (1800 = 18%).
    public let vatBps: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case end, exempt
        case missingCost = "missing_cost"
        case products, since, stands, start, summary, totals
        case vatBps = "vat_bps"
    }
}

/// spec: ProductCostIn
public struct ProductCostIn: Codable, Sendable, Hashable {
    /// Agorot per unit, or nil to clear it (sent as null).
    public let costAgorot: Int?
    public let productId: UUID

    public init(productId: UUID, costAgorot: Int?) {
        self.productId = productId
        self.costAgorot = costAgorot
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case costAgorot = "cost_agorot"
        case productId = "product_id"
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if let costAgorot { try c.encode(costAgorot, forKey: .costAgorot) } else { try c.encodeNil(forKey: .costAgorot) }
        try c.encode(productId, forKey: .productId)
    }
}

/// spec: ProductCostsIn
public struct ProductCostsIn: Codable, Sendable, Hashable {
    /// 1–500 products.
    public let costs: [ProductCostIn]

    public init(costs: [ProductCostIn]) { self.costs = costs }

    enum CodingKeys: String, CodingKey, CaseIterable { case costs }
}

/// spec: ProductCostsOut
public struct ProductCostsOut: Codable, Sendable, Hashable {
    public let updated: Int

    enum CodingKeys: String, CodingKey, CaseIterable { case updated }
}

// MARK: the price list and daily wages (`/v1/stall-ops/profit/setup`, `/price-list`, `/wages`)

/// spec: PriceListItemOut
public struct PriceListItemOut: Codable, Sendable, Hashable, Identifiable {
    /// The owner's cost per unit (nil: not set).
    public let costAgorot: Int?
    public let nameEn: String
    public let nameHe: String
    /// The sale price.
    public let priceAgorot: Int
    public let productId: UUID

    public var id: UUID { productId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case costAgorot = "cost_agorot"
        case nameEn = "name_en"
        case nameHe = "name_he"
        case priceAgorot = "price_agorot"
        case productId = "product_id"
    }

    public func name(locale: String) -> String {
        locale == "en" && !nameEn.isEmpty ? nameEn : nameHe
    }
}

/// spec: WageWorkerOut
public struct WageWorkerOut: Codable, Sendable, Hashable, Identifiable {
    /// Their own daily wage; nil = the business's.
    public let dailyWageAgorot: Int?
    public let name: String
    public let workerId: UUID

    public var id: UUID { workerId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case dailyWageAgorot = "daily_wage_agorot"
        case name
        case workerId = "worker_id"
    }
}

/// spec: ProfitSetupOut
public struct ProfitSetupOut: Codable, Sendable, Hashable {
    /// Managers of every stand (prices and wages are business-wide); branch managers read only.
    public let canSetPrices: Bool
    /// The business's daily wage per worker (0: not set).
    public let dailyWageAgorot: Int
    public let products: [PriceListItemOut]
    /// Empty for branch managers.
    public let workers: [WageWorkerOut]

    enum CodingKeys: String, CodingKey, CaseIterable {
        case canSetPrices = "can_set_prices"
        case dailyWageAgorot = "daily_wage_agorot"
        case products, workers
    }
}

/// spec: PriceListItemIn
public struct PriceListItemIn: Codable, Sendable, Hashable {
    /// nil: left as it is (unless `clearCost`).
    public let costAgorot: Int?
    public let clearCost: Bool?
    /// nil: left as it is.
    public let priceAgorot: Int?
    public let productId: UUID

    public init(productId: UUID, priceAgorot: Int?, costAgorot: Int?, clearCost: Bool = false) {
        self.productId = productId
        self.priceAgorot = priceAgorot
        self.costAgorot = costAgorot
        self.clearCost = clearCost
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case clearCost = "clear_cost"
        case costAgorot = "cost_agorot"
        case priceAgorot = "price_agorot"
        case productId = "product_id"
    }
}

/// spec: PriceListIn
public struct PriceListIn: Codable, Sendable, Hashable {
    /// 1–500 products.
    public let items: [PriceListItemIn]

    public init(items: [PriceListItemIn]) { self.items = items }

    enum CodingKeys: String, CodingKey, CaseIterable { case items }
}

/// spec: WageWorkerIn
public struct WageWorkerIn: Codable, Sendable, Hashable {
    /// nil (sent as null): the business's daily wage.
    public let dailyWageAgorot: Int?
    public let workerId: UUID

    public init(workerId: UUID, dailyWageAgorot: Int?) {
        self.workerId = workerId
        self.dailyWageAgorot = dailyWageAgorot
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case dailyWageAgorot = "daily_wage_agorot"
        case workerId = "worker_id"
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if let dailyWageAgorot { try c.encode(dailyWageAgorot, forKey: .dailyWageAgorot) } else { try c.encodeNil(forKey: .dailyWageAgorot) }
        try c.encode(workerId, forKey: .workerId)
    }
}

/// spec: WagesIn
public struct WagesIn: Codable, Sendable, Hashable {
    public let dailyWageAgorot: Int
    public let workers: [WageWorkerIn]?

    public init(dailyWageAgorot: Int, workers: [WageWorkerIn]) {
        self.dailyWageAgorot = dailyWageAgorot
        self.workers = workers
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case dailyWageAgorot = "daily_wage_agorot"
        case workers
    }
}

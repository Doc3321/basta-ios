import Foundation

// "Ask your business", the forecast, the supplier order sheet and the evening briefing
// (`app/modules/insights/router.py`, `docs/runbooks/insights.md`).

/// spec: app__modules__insights__schemas__AskIn
public struct AskIn: Codable, Sendable, Hashable {
    public let locale: String?
    public let question: String

    public init(question: String, locale: String) {
        self.question = question
        self.locale = locale == "en" ? "en" : "he"
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case locale, question }
}

public enum ChartKind: String, OpenEnum {
    case bar, line
    case unknown
    public static var unknownValue: ChartKind { .unknown }
}

public enum ChartUnit: String, OpenEnum {
    case ils, count, pct
    case unknown
    public static var unknownValue: ChartUnit { .unknown }
}

public enum AnswerSource: String, OpenEnum {
    case ai, template
    case unknown
    public static var unknownValue: AnswerSource { .unknown }
}

/// spec: AskOut
public struct AskOut: Codable, Sendable, Hashable, Identifiable {
    public let answer: String
    public let chart: ChartSpec?
    public let createdAt: Date
    public let id: UUID
    public let question: String
    public let source: AnswerSource
    public let tool: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case answer, chart
        case createdAt = "created_at"
        case id, question, source, tool
    }
}

/// spec: ChartSpec
public struct ChartSpec: Codable, Sendable, Hashable {
    public let series: [ChartSeries]
    public let type: ChartKind
    public let unit: ChartUnit

    enum CodingKeys: String, CodingKey, CaseIterable { case series, type, unit }
}

/// spec: ChartSeries
public struct ChartSeries: Codable, Sendable, Hashable {
    public let name: String
    public let points: [ChartPoint]

    enum CodingKeys: String, CodingKey, CaseIterable { case name, points }
}

/// spec: ChartPoint
public struct ChartPoint: Codable, Sendable, Hashable {
    public let label: String
    public let value: Double

    enum CodingKeys: String, CodingKey, CaseIterable { case label, value }
}

/// spec: BriefingOut
public struct BriefingOut: Codable, Sendable, Hashable, Identifiable {
    public let createdAt: Date
    public let day: LocalDate
    public let delivered: [String]
    public let id: UUID
    public let insight: String?
    public let textEn: String
    public let textHe: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case createdAt = "created_at"
        case day, delivered, id, insight
        case textEn = "text_en"
        case textHe = "text_he"
    }

    public func text(locale: String) -> String { locale == "en" ? textEn : textHe }
}

/// spec: ForecastOut
public struct ForecastOut: Codable, Sendable, Hashable {
    public let backtestDays: Int
    public let closed: Bool
    public let day: LocalDate
    public let mape: Double?
    public let occasion: OccasionOut?
    public let products: [ForecastProductOut]
    public let rows: [ForecastRowOut]
    public let total: Int
    public let upcoming: [OccasionOut]

    enum CodingKeys: String, CodingKey, CaseIterable {
        case backtestDays = "backtest_days"
        case closed, day, mape, occasion, products, rows, total, upcoming
    }
}

/// spec: OccasionOut
public struct OccasionOut: Codable, Sendable, Hashable {
    public let key: String
    public let multiplier: Double
    public let nameEn: String
    public let nameHe: String
    public let on: LocalDate

    enum CodingKeys: String, CodingKey, CaseIterable {
        case key, multiplier
        case nameEn = "name_en"
        case nameHe = "name_he"
        case on
    }

    public func name(locale: String) -> String { locale == "en" ? nameEn : nameHe }
}

/// spec: ForecastProductOut
public struct ForecastProductOut: Codable, Sendable, Hashable, Identifiable {
    public let branches: Int
    public let high: Int
    public let low: Int
    public let product: String
    public let productId: UUID
    public let recommended: Int

    public var id: UUID { productId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branches, high, low, product
        case productId = "product_id"
        case recommended
    }
}

/// spec: ForecastRowOut
public struct ForecastRowOut: Codable, Sendable, Hashable {
    public let branch: String
    public let branchId: UUID
    public let explainEn: String
    public let explainHe: String
    public let high: Int
    public let low: Int
    public let planned: Int?
    public let product: String
    public let productId: UUID
    public let recommended: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branch
        case branchId = "branch_id"
        case explainEn = "explain_en"
        case explainHe = "explain_he"
        case high, low, planned, product
        case productId = "product_id"
        case recommended
    }
}

/// spec: PurchasePlanOut
public struct PurchasePlanOut: Codable, Sendable, Hashable {
    public let business: String
    public let end: LocalDate
    public let start: LocalDate
    public let suppliers: [PurchaseSupplierOut]
    public let units: Int

    enum CodingKeys: String, CodingKey, CaseIterable { case business, end, start, suppliers, units }
}

/// spec: PurchaseSupplierOut
public struct PurchaseSupplierOut: Codable, Sendable, Hashable {
    public let lines: [PurchaseLineOut]
    public let name: String?
    public let phone: String?
    /// Ready to paste (the API writes it in the requested locale): what the share sheet sends.
    public let shareText: String
    public let supplierId: UUID?
    public let whatsappUrl: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case lines, name, phone
        case shareText = "share_text"
        case supplierId = "supplier_id"
        case whatsappUrl = "whatsapp_url"
    }
}

/// spec: PurchaseLineOut
public struct PurchaseLineOut: Codable, Sendable, Hashable {
    public let forProducts: [String]
    public let name: String
    public let needed: Double
    public let order: Int
    public let packSize: Int?
    public let unit: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case forProducts = "for_products"
        case name, needed, order
        case packSize = "pack_size"
        case unit
    }
}

/// The next order (`GET /v1/insights/order-recommendation`): every number computed by the API.
/// spec: OrderRecommendationOut
public struct OrderRecommendationOut: Codable, Sendable, Hashable {
    public let confidence: String
    public let days: Int
    public let end: LocalDate
    public let leftoverApplies: Bool
    public let occasions: [OccasionOut]
    public let previousPartial: Bool
    public let products: [OrderProductOut]
    public let start: LocalDate
    public let suppliers: [PurchaseSupplierOut]
    public let units: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case confidence, days, end
        case leftoverApplies = "leftover_applies"
        case occasions
        case previousPartial = "previous_partial"
        case products, start, suppliers, units
    }

    /// Every supplier's order, as the API wrote it, for the share sheet.
    public var shareText: String { suppliers.map(\.shareText).joined(separator: "\n\n") }
}

/// spec: OrderProductOut
public struct OrderProductOut: Codable, Sendable, Hashable, Identifiable {
    public let changePct: Int?
    public let confidence: String
    public let delta: Int?
    public let explainEn: String
    public let explainHe: String
    public let forecast: Int
    public let leftoverUsed: Int
    public let perishable: Bool
    public let previousSold: Int
    public let previousSupplied: Int?
    public let product: String
    public let productId: UUID
    public let recommended: Int
    public let stands: [OrderStandOut]

    public var id: UUID { productId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case changePct = "change_pct"
        case confidence, delta
        case explainEn = "explain_en"
        case explainHe = "explain_he"
        case forecast
        case leftoverUsed = "leftover_used"
        case perishable
        case previousSold = "previous_sold"
        case previousSupplied = "previous_supplied"
        case product
        case productId = "product_id"
        case recommended, stands
    }

    public func explain(locale: String) -> String { locale == "en" ? explainEn : explainHe }
    public var lowConfidence: Bool { confidence == "low" }
}

/// spec: OrderStandOut
public struct OrderStandOut: Codable, Sendable, Hashable, Identifiable {
    public let branch: String
    public let branchId: UUID
    public let forecast: Int
    public let leftoverUsed: Int
    public let previousSold: Int
    public let recommended: Int

    public var id: UUID { branchId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branch
        case branchId = "branch_id"
        case forecast
        case leftoverUsed = "leftover_used"
        case previousSold = "previous_sold"
        case recommended
    }
}

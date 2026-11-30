import Foundation

// MARK: salaries and expenses added by hand (`/v1/stall-ops/profit/entries`)

/// "משכורת" or "הוצאה".
public enum ProfitEntryKind: String, OpenEnum, CaseIterable {
    case wage, expense
    case unknown
    public static var unknownValue: ProfitEntryKind { .unknown }

    /// What the add sheet offers.
    public static let choices: [ProfitEntryKind] = [.wage, .expense]
}

/// spec: ProfitEntryOut
public struct ProfitEntryOut: Codable, Sendable, Hashable, Identifiable {
    public let amountAgorot: Int
    /// nil: the whole business's.
    public let branchId: UUID?
    public let createdAt: Date
    public let day: LocalDate
    public let id: UUID
    public let kind: ProfitEntryKind
    public let label: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case amountAgorot = "amount_agorot"
        case branchId = "branch_id"
        case createdAt = "created_at"
        case day, id, kind, label
    }
}

/// spec: ProfitEntryIn
public struct ProfitEntryIn: Codable, Sendable, Hashable {
    /// 1 – 100,000,000 agorot.
    public let amountAgorot: Int
    /// nil: the whole business's (a manager of some stands must name one of theirs).
    public let branchId: UUID?
    /// nil: today's business day.
    public let day: LocalDate?
    public let kind: ProfitEntryKind
    /// 1–80 characters.
    public let label: String

    public init(kind: ProfitEntryKind, label: String, amountAgorot: Int, day: LocalDate?, branchId: UUID?) {
        self.kind = kind
        self.label = label
        self.amountAgorot = amountAgorot
        self.day = day
        self.branchId = branchId
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case amountAgorot = "amount_agorot"
        case branchId = "branch_id"
        case day, kind, label
    }
}

// MARK: "אפס מחשבון" and earlier calculations (`/v1/stall-ops/profit/reset`, `/history`)

/// spec: ProfitResetOut
public struct ProfitResetOut: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public let resetAt: Date
    /// Where that calculation started (nil: the first one, from the start of its day).
    public let startedAt: Date?
    /// Its "סיכום יום" as it was when it was closed.
    public let summary: DaySummaryOut?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id
        case resetAt = "reset_at"
        case startedAt = "started_at"
        case summary
    }
}

// MARK: the smart assistant (`/v1/stall-ops/profit/assistant`, `/assistant/read`)

public enum AssistantQuestionKind: String, OpenEnum, CaseIterable {
    case productCost = "product_cost"
    case dailyWage = "daily_wage"
    case expense
    case unknown
    public static var unknownValue: AssistantQuestionKind { .unknown }
}

public enum CostOptionBasis: String, OpenEnum, CaseIterable {
    /// Like the business's other products (their median cost share).
    case similar
    /// A share of the sale price.
    case margin
    case unknown
    public static var unknownValue: CostOptionBasis { .unknown }
}

/// A ready answer for a product's cost, computed from the business's own records.
/// spec: CostOptionOut
public struct CostOptionOut: Codable, Sendable, Hashable {
    public let amountAgorot: Int
    public let basis: CostOptionBasis
    public let pct: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case amountAgorot = "amount_agorot"
        case basis, pct
    }
}

/// One thing the calculator still lacks: a product's cost, the daily wage, or today's expenses.
/// spec: AssistantQuestionOut
public struct AssistantQuestionOut: Codable, Sendable, Hashable, Identifiable {
    /// Daily wages already set on workers (ready answers for the daily wage).
    public let amounts: [Int]?
    public let key: String
    public let kind: AssistantQuestionKind
    /// Expense kinds to pick from (`rent`, `fuel`, `packaging`).
    public let labels: [String]?
    public let nameEn: String?
    public let nameHe: String?
    public let options: [CostOptionOut]?
    public let priceAgorot: Int?
    public let productId: UUID?
    /// Units sold in the last 30 days.
    public let soldUnits: Int?

    public var id: String { key }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case amounts, key, kind, labels
        case nameEn = "name_en"
        case nameHe = "name_he"
        case options
        case priceAgorot = "price_agorot"
        case productId = "product_id"
        case soldUnits = "sold_units"
    }

    public func name(locale: String) -> String {
        let en = nameEn ?? "", he = nameHe ?? ""
        return locale == "en" && !en.isEmpty ? en : he
    }
}

/// spec: ProfitAssistantOut
public struct ProfitAssistantOut: Codable, Sendable, Hashable {
    /// Only managers of every stand with `shop:manage` answer (the card hides otherwise).
    public let canAnswer: Bool
    /// Expenses already entered for today.
    public let expensesToday: Int
    public let productsTotal: Int
    public let productsWithCost: Int
    public let questions: [AssistantQuestionOut]
    public let wageSet: Bool

    enum CodingKeys: String, CodingKey, CaseIterable {
        case canAnswer = "can_answer"
        case expensesToday = "expenses_today"
        case productsTotal = "products_total"
        case productsWithCost = "products_with_cost"
        case questions
        case wageSet = "wage_set"
    }
}

/// spec: ProfitAssistantReadIn
public struct ProfitAssistantReadIn: Codable, Sendable, Hashable {
    /// The owner's own words, 2–2,000 characters.
    public let text: String

    public init(text: String) { self.text = text }

    enum CodingKeys: String, CodingKey, CaseIterable { case text }
}

/// spec: CostProposalOut
public struct CostProposalOut: Codable, Sendable, Hashable, Identifiable {
    public let costAgorot: Int
    public let nameEn: String
    public let nameHe: String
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

/// spec: ExpenseProposalOut
public struct ExpenseProposalOut: Codable, Sendable, Hashable {
    public let amountAgorot: Int
    public let label: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case amountAgorot = "amount_agorot"
        case label
    }
}

/// What the server read from the owner's words: proposals only, nothing is saved.
/// spec: ProfitAssistantReadOut
public struct ProfitAssistantReadOut: Codable, Sendable, Hashable {
    public let costs: [CostProposalOut]
    public let dailyWageAgorot: Int?
    public let expenses: [ExpenseProposalOut]
    /// Phrases with an amount that matched no product.
    public let unmatched: [String]

    enum CodingKeys: String, CodingKey, CaseIterable {
        case costs
        case dailyWageAgorot = "daily_wage_agorot"
        case expenses, unmatched
    }

    /// Nothing that could be saved.
    public var isEmpty: Bool { costs.isEmpty && (dailyWageAgorot ?? 0) <= 0 && expenses.isEmpty }
}

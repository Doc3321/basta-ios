import Foundation

// Employee tools at the stand (`app/modules/employee_tools`, `docs/runbooks/employee-tools.md`):
// "My goal today", the voice and photo sale on the till, the cash counted from a photo at the
// close, and the owner's daily goals. None of them records a sale or moves stock by itself.

/// What a goal counts: units, sales in agorot, or combinations.
public enum GoalMetric: String, OpenEnum, CaseIterable {
    case units, sales, combos
    case unknown
    public static var unknownValue: GoalMetric { .unknown }
}

/// Where today's goal comes from (`goals_logic.choose`, first that applies).
public enum GoalSource: String, OpenEnum, CaseIterable {
    case competition, worker, stand, business
    case unknown
    public static var unknownValue: GoalSource { .unknown }
}

/// spec: DailyGoalOut
public struct DailyGoalOut: Codable, Sendable, Hashable {
    public let competitionId: UUID?
    /// Today's (or the competition's) value so far: units, agorot or combinations.
    public let done: Int
    /// The competition's name (`source == competition`).
    public let label: String?
    public let metric: GoalMetric
    public let pct: Int
    /// `today` or `competition` (a competition's target counts until it ends).
    public let period: String
    public let productNameEn: String?
    public let productNameHe: String?
    public let reached: Bool
    public let remaining: Int
    /// The owner's reward, shown as written ("בונוס 50 ש״ח").
    public let reward: String?
    public let rewardAgorot: Int?
    public let source: GoalSource
    public let target: Int
    /// A team goal: everyone together.
    public let team: Bool

    public init(
        source: GoalSource, metric: GoalMetric, done: Int, target: Int, remaining: Int, reached: Bool,
        pct: Int = 0, period: String = "today", team: Bool = false, label: String? = nil,
        reward: String? = nil, rewardAgorot: Int? = nil, productNameHe: String? = nil,
        productNameEn: String? = nil, competitionId: UUID? = nil
    ) {
        self.source = source
        self.metric = metric
        self.done = done
        self.target = target
        self.remaining = remaining
        self.reached = reached
        self.pct = pct
        self.period = period
        self.team = team
        self.label = label
        self.reward = reward
        self.rewardAgorot = rewardAgorot
        self.productNameHe = productNameHe
        self.productNameEn = productNameEn
        self.competitionId = competitionId
    }

    public func productName(locale: String) -> String? {
        if locale == "en", let en = productNameEn, !en.isEmpty { return en }
        return productNameHe
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case competitionId = "competition_id"
        case done, label, metric, pct, period
        case productNameEn = "product_name_en"
        case productNameHe = "product_name_he"
        case reached, remaining, reward
        case rewardAgorot = "reward_agorot"
        case source, target, team
    }
}

/// `GET /v1/station/goal`, `GET /v1/pos/goal`: nil when nothing applies (no worker, no goal).
/// spec: MyGoalOut
public struct MyGoalOut: Codable, Sendable, Hashable {
    public let goal: DailyGoalOut?

    enum CodingKeys: String, CodingKey, CaseIterable { case goal }
}

// MARK: voice sale

/// spec: VoiceSaleIn
public struct VoiceSaleIn: Codable, Sendable, Hashable {
    public let allowAi: Bool?
    public let branchId: UUID?
    public let text: String

    public init(text: String, branchId: UUID?, allowAi: Bool = true) {
        self.text = String(text.prefix(400))
        self.branchId = branchId
        self.allowAi = allowAi
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case allowAi = "allow_ai"
        case branchId = "branch_id"
        case text
    }
}

/// One product line the voice sale proposes (only products this till sells now).
/// spec: ProposedLine
public struct ProposedLine: Codable, Sendable, Hashable, Identifiable {
    /// The quantity was cut to what the seller has (`left`).
    public let capped: Bool?
    public let left: Int?
    public let nameEn: String
    public let nameHe: String
    public let priceAgorot: Int
    public let productId: UUID
    public let quantity: Int
    /// The words it came from.
    public let said: String

    public var id: UUID { productId }

    public func name(locale: String) -> String {
        locale == "en" && !nameEn.isEmpty ? nameEn : nameHe
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case capped, left
        case nameEn = "name_en"
        case nameHe = "name_he"
        case priceAgorot = "price_agorot"
        case productId = "product_id"
        case quantity, said
    }
}

/// spec: VoiceSaleOut
public struct VoiceSaleOut: Codable, Sendable, Hashable {
    /// The rules found nothing and the AI couldn't help (no credits, limit, error).
    public let aiUnavailable: Bool?
    public let lines: [ProposedLine]
    /// The payment method said (`cash` / `bit` / `card` / `paybox`), the last one wins.
    public let method: String?
    /// Products of the business the seller doesn't have now: listed, never added.
    public let notHeld: [String]
    /// `rules`, `ai` or `none`.
    public let source: String
    public let unmatched: [String]

    /// The method as the till's own, when it is one.
    public var payMethod: PayMethod? { method.flatMap(PayMethod.init(rawValue:)) }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case aiUnavailable = "ai_unavailable"
        case lines, method
        case notHeld = "not_held"
        case source, unmatched
    }
}

// MARK: photo sale

/// spec: PhotoSaleIn
public struct PhotoSaleIn: Codable, Sendable, Hashable {
    public let branchId: UUID?
    public let fileId: UUID

    public init(fileId: UUID, branchId: UUID?) {
        self.fileId = fileId
        self.branchId = branchId
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case fileId = "file_id"
    }
}

/// One product the photo may show: name, price and a confidence, never a count.
/// spec: PhotoCandidate
public struct PhotoCandidate: Codable, Sendable, Hashable, Identifiable {
    public let confidence: Double
    public let left: Int?
    public let nameEn: String
    public let nameHe: String
    public let photoUrl: String?
    public let priceAgorot: Int
    public let productId: UUID

    public var id: UUID { productId }

    public func name(locale: String) -> String {
        locale == "en" && !nameEn.isEmpty ? nameEn : nameHe
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case confidence, left
        case nameEn = "name_en"
        case nameHe = "name_he"
        case photoUrl = "photo_url"
        case priceAgorot = "price_agorot"
        case productId = "product_id"
    }
}

/// spec: PhotoSaleOut
public struct PhotoSaleOut: Codable, Sendable, Hashable {
    public let candidates: [PhotoCandidate]

    enum CodingKeys: String, CodingKey, CaseIterable { case candidates }
}

// MARK: cash counted from a photo

/// spec: CashCountIn
public struct CashCountIn: Codable, Sendable, Hashable {
    public let branchId: UUID?
    /// Expenses typed in the close's form, not saved yet (paid from the till).
    public let pendingExpensesAgorot: Int?
    public let photoId: UUID

    public init(photoId: UUID, branchId: UUID?, pendingExpensesAgorot: Int) {
        self.photoId = photoId
        self.branchId = branchId
        self.pendingExpensesAgorot = max(0, pendingExpensesAgorot)
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case pendingExpensesAgorot = "pending_expenses_agorot"
        case photoId = "photo_id"
    }
}

/// One Israeli denomination the photo shows ("₪100 × 3").
/// spec: CashDenominationOut
public struct CashDenominationOut: Codable, Sendable, Hashable, Identifiable {
    public let count: Int
    public let denomination: String
    public let subtotalAgorot: Int
    public let valueAgorot: Int

    public var id: String { denomination }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case count, denomination
        case subtotalAgorot = "subtotal_agorot"
        case valueAgorot = "value_agorot"
    }
}

/// The server's sum of the counted notes and coins against the cash expected now.
/// spec: CashCountOut
public struct CashCountOut: Codable, Sendable, Hashable, Identifiable {
    public let confidence: Double
    public let createdAt: Date
    public let denominations: [CashDenominationOut]
    /// counted − expected: negative = missing.
    public let differenceAgorot: Int
    public let expectedCashAgorot: Int
    public let id: UUID
    /// `even`, `short` or `over`.
    public let kind: String
    /// Some cash is hidden in the photo.
    public let partial: Bool
    public let photoId: UUID
    public let totalAgorot: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case confidence
        case createdAt = "created_at"
        case denominations
        case differenceAgorot = "difference_agorot"
        case expectedCashAgorot = "expected_cash_agorot"
        case id, kind, partial
        case photoId = "photo_id"
        case totalAgorot = "total_agorot"
    }
}

// MARK: the owner's daily goals

/// spec: DailyGoalIn
public struct DailyGoalIn: Codable, Sendable, Hashable {
    public let branchId: UUID?
    /// `units` or `sales` (agorot).
    public let metric: String
    public let reward: String?
    public let target: Int
    public let workerId: UUID?

    /// One of `worker` / `branch`.
    public init(worker: UUID? = nil, branch: UUID? = nil, metric: GoalMetric, target: Int, reward: String?) {
        workerId = worker
        branchId = worker == nil ? branch : nil
        self.metric = metric == .sales ? "sales" : "units"
        self.target = target
        let text = reward?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.reward = text.isEmpty ? nil : String(text.prefix(120))
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case metric, reward, target
        case workerId = "worker_id"
    }
}

/// spec: DailyGoalSettingOut
public struct DailyGoalSettingOut: Codable, Sendable, Hashable, Identifiable {
    public let branchId: UUID?
    public let id: UUID
    public let metric: GoalMetric
    /// The worker's or the stand's name.
    public let name: String
    public let reward: String?
    public let target: Int
    public let updatedAt: Date
    public let workerId: UUID?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case id, metric, name, reward, target
        case updatedAt = "updated_at"
        case workerId = "worker_id"
    }
}

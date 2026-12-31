import Foundation

// The business's own Epona plan, bought in the app through the App Store
// (`apps/api/app/modules/billing/apple.py`).

/// spec: AppleProductOut
public struct AppleProductOut: Codable, Sendable, Hashable, Identifiable {
    public let interval: PlanInterval
    public let planKey: String
    public let productId: String

    public var id: String { productId }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case interval
        case planKey = "plan_key"
        case productId = "product_id"
    }
}

public enum PlanInterval: String, OpenEnum, CaseIterable {
    case month, year
    case unknown
    public static var unknownValue: PlanInterval { .unknown }
}

/// How the business pays for its plan now.
public enum PlanPayer: String, OpenEnum, CaseIterable {
    case none, apple, web, invoice, unlimited
    case unknown
    public static var unknownValue: PlanPayer { .unknown }
}

/// spec: AppleBillingOut
public struct AppleBillingOut: Codable, Sendable, Hashable {
    /// The business a purchase is for: it goes into the purchase itself (`appAccountToken`).
    public let accountToken: UUID
    /// Plans are on sale in the app.
    public let enabled: Bool
    /// The plan after this period, when a smaller one was chosen.
    public let nextPlanKey: String?
    public let paysWith: PlanPayer
    public let products: [AppleProductOut]
    /// The App Store charges a business that already pays another way.
    public let secondPayment: Bool
    /// "active", "grace" (a declined card, still on the plan) or "retry" (the plan stopped).
    public let state: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case accountToken = "account_token"
        case enabled
        case nextPlanKey = "next_plan_key"
        case paysWith = "pays_with"
        case products
        case secondPayment = "second_payment"
        case state
    }
}

/// spec: ApplePurchaseIn
public struct ApplePurchaseIn: Codable, Sendable, Hashable {
    public var renewal: String?
    public var transaction: String

    public init(transaction: String, renewal: String?) {
        self.transaction = transaction
        self.renewal = renewal
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case renewal, transaction
    }
}

/// A plan and what it includes. Its price in the app is always the App Store's.
/// spec: PlanOut
public struct BusinessPlanOut: Codable, Sendable, Hashable, Identifiable {
    public let aiCredits: Int?
    public let clients: Int?
    public let key: String
    public let mostPopular: Bool
    public let nameEn: String
    public let nameHe: String
    public let staffSeats: Int?

    public var id: String { key }

    public func name(_ locale: AppLocale) -> String { locale == .en ? nameEn : nameHe }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case aiCredits = "ai_credits"
        case clients, key
        case mostPopular = "most_popular"
        case nameEn = "name_en"
        case nameHe = "name_he"
        case staffSeats = "staff_seats"
    }
}

/// spec: PricingOut
public struct BusinessPlansOut: Codable, Sendable, Hashable {
    public let plans: [BusinessPlanOut]

    enum CodingKeys: String, CodingKey, CaseIterable { case plans }
}

/// The business's plan now.
/// spec: SubscriptionOut
public struct BusinessSubscriptionOut: Codable, Sendable, Hashable {
    public let billingInterval: PlanInterval
    public let cancelAtPeriodEnd: Bool
    public let periodEnd: LocalDate
    public let plan: BusinessPlanOut
    public let status: String
    public let trialEndsOn: LocalDate?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case billingInterval = "billing_interval"
        case cancelAtPeriodEnd = "cancel_at_period_end"
        case periodEnd = "period_end"
        case plan, status
        case trialEndsOn = "trial_ends_on"
    }
}

import Foundation
import Observation

/// A plan as the App Store sells it: its price, already in the buyer's currency with tax.
public struct StoreProduct: Sendable, Hashable, Identifiable {
    public let id: String
    public let displayPrice: String

    public init(id: String, displayPrice: String) {
        self.id = id
        self.displayPrice = displayPrice
    }
}

/// A purchase the App Store signed. `finish` tells it the business got what it paid for; until
/// then the App Store hands the purchase over again at the next launch.
public struct SignedPurchase: Sendable {
    public let business: UUID?
    public let transaction: String
    public let renewal: String?
    public let finish: @Sendable () async -> Void

    public init(business: UUID?, transaction: String, renewal: String?, finish: @escaping @Sendable () async -> Void) {
        self.business = business
        self.transaction = transaction
        self.renewal = renewal
        self.finish = finish
    }
}

public enum PurchaseResult: Sendable {
    case bought(SignedPurchase)
    /// Waiting for someone else (Ask to Buy, a bank's check): it arrives later by itself.
    case pending
    case cancelled
}

/// StoreKit, behind a protocol so the rules here are tested without the App Store
/// (`App/Platform/AppStorePlans.swift`).
@MainActor
public protocol PlanStore {
    func products(_ ids: [String]) async throws -> [StoreProduct]
    func purchase(_ id: String, business: UUID) async throws -> PurchaseResult
    /// What this Apple Account pays for now.
    func current() async -> [SignedPurchase]
    /// "Restore purchases": asks the App Store again (it may ask to sign in).
    func refresh() async throws
}

/// Sends the App Store's purchases to the server. The server decides; the app never opens a plan
/// by itself.
public enum PlanSync {
    /// Answers that sending again can't change.
    static let refused: Set<String> = ["apple-other-business", "apple-sandbox", "apple-unverified"]

    public static func send(_ purchase: SignedPurchase, api: APIClient) async throws -> BusinessSubscriptionOut {
        do {
            let out = try await api.send(API.syncApplePurchase(
                ApplePurchaseIn(transaction: purchase.transaction, renewal: purchase.renewal)))
            await purchase.finish()
            return out
        } catch {
            if let key = APIError.from(error).problem?.key, refused.contains(key) { await purchase.finish() }
            throw error
        }
    }

    /// At launch and after switching business: what this Apple Account pays for this business.
    @MainActor
    public static func refresh(_ store: any PlanStore, business: UUID, api: APIClient) async {
        for purchase in await store.current() where purchase.business == business {
            _ = try? await send(purchase, api: api)
        }
    }
}

/// "המסלול של העסק": the plan, buying or changing it through the App Store, restoring.
@MainActor
@Observable
public final class PlanModel {
    public enum Notice: Sendable, Hashable { case bought, pending, restored, nothingToRestore }

    public private(set) var billing: AppleBillingOut?
    public private(set) var subscription: BusinessSubscriptionOut?
    public private(set) var plans: [BusinessPlanOut] = []
    public private(set) var prices: [String: StoreProduct] = [:]
    public var interval: PlanInterval = .month
    /// The product being bought, or "restore".
    public private(set) var busy: String?
    public var notice: Notice?
    public var problem: APIError?
    /// The App Store itself failed (no connection to it, purchases not allowed).
    public var storeFailed = false
    /// Paid, but our server hasn't confirmed yet: "try again" sends it, never charges again.
    public private(set) var unconfirmed: SignedPurchase?

    private let api: APIClient
    private let store: any PlanStore

    public init(api: APIClient, store: any PlanStore) {
        self.api = api
        self.store = store
    }

    public func load() async {
        do {
            let billing = try await api.send(API.getAppleBilling())
            async let plans = api.send(API.getBusinessPlans())
            async let subscription = api.send(API.getBusinessSubscription())
            let sub = try await subscription
            self.plans = try await plans.plans
            if self.subscription == nil, sub.billingInterval == .year { interval = .year }
            self.subscription = sub
            self.billing = billing
            problem = nil
        } catch {
            problem = APIError.from(error)
            return
        }
        await loadPrices()
    }

    public func loadPrices() async {
        guard let billing, canBuy else { return }
        do {
            let found = try await store.products(billing.products.map(\.productId))
            prices = Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            storeFailed = prices.isEmpty
        } catch {
            storeFailed = true
        }
    }

    /// Only a business that pays nobody else may buy here, so it never pays twice.
    public var canBuy: Bool {
        guard let billing, billing.enabled else { return false }
        return billing.paysWith == .none || billing.paysWith == .apple
    }

    public struct Offer: Identifiable, Hashable, Sendable {
        public let plan: BusinessPlanOut
        public let product: StoreProduct
        public let current: Bool
        public var id: String { product.id }
    }

    /// What is on sale for the chosen period, in the server's order. A plan the App Store doesn't
    /// return isn't shown: never a price of our own.
    public var offers: [Offer] {
        guard let billing, canBuy else { return [] }
        return plans.compactMap { plan in
            guard let entry = billing.products.first(where: { $0.planKey == plan.key && $0.interval == interval }),
                  let product = prices[entry.productId]
            else { return nil }
            let current = billing.paysWith == .apple && subscription?.plan.key == plan.key
                && subscription?.billingInterval == interval
            return Offer(plan: plan, product: product, current: current)
        }
    }

    public var nextPlan: BusinessPlanOut? { plans.first { $0.key == billing?.nextPlanKey } }

    public func buy(_ offer: Offer) async {
        guard let billing, canBuy, busy == nil, unconfirmed == nil, !offer.current else { return }
        busy = offer.id
        defer { busy = nil }
        clear()
        do {
            switch try await store.purchase(offer.id, business: billing.accountToken) {
            case .bought(let purchase): await confirm(purchase)
            case .pending: notice = .pending
            case .cancelled: break
            }
        } catch {
            storeFailed = true
        }
    }

    /// Sends a paid purchase to the server again.
    public func retry() async {
        guard let purchase = unconfirmed, busy == nil else { return }
        busy = "confirm"
        defer { busy = nil }
        clear()
        await confirm(purchase)
    }

    private func confirm(_ purchase: SignedPurchase) async {
        do {
            subscription = try await PlanSync.send(purchase, api: api)
            unconfirmed = nil
            notice = .bought
            if let fresh = try? await api.send(API.getAppleBilling()) { billing = fresh }
        } catch {
            let failure = APIError.from(error)
            problem = failure
            unconfirmed = failure.problem.map { PlanSync.refused.contains($0.key) } == true ? nil : purchase
        }
    }

    public func restore() async {
        guard let billing, busy == nil else { return }
        busy = "restore"
        defer { busy = nil }
        clear()
        do {
            try await store.refresh()
        } catch {
            storeFailed = true
            return
        }
        let mine = await store.current().filter { $0.business == billing.accountToken }
        guard let latest = mine.last else {
            notice = .nothingToRestore
            return
        }
        await confirm(latest)
        if notice == .bought { notice = .restored }
    }

    private func clear() {
        notice = nil
        problem = nil
        storeFailed = false
    }
}

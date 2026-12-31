import EponaKit
import Foundation
import StoreKit

/// StoreKit 2 for the business's own plan (`PlanModel`). Every purchase carries the business it
/// is for (`appAccountToken`), and is finished only after our server recorded it.
@MainActor
final class AppStorePlans: PlanStore {
    private var known: [String: Product] = [:]
    private var updates: Task<Void, Never>?

    func products(_ ids: [String]) async throws -> [StoreProduct] {
        let found = try await Product.products(for: ids)
        known = Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return found.map { StoreProduct(id: $0.id, displayPrice: $0.displayPrice) }
    }

    func purchase(_ id: String, business: UUID) async throws -> PurchaseResult {
        guard let product = known[id] else { throw StoreKitError.unknown }
        switch try await product.purchase(options: [.appAccountToken(business)]) {
        case .success(let result): return .bought(await Self.signed(result))
        case .pending: return .pending
        case .userCancelled: return .cancelled
        @unknown default: return .cancelled
        }
    }

    func current() async -> [SignedPurchase] {
        var out: [SignedPurchase] = []
        for await result in Transaction.currentEntitlements {
            out.append(await Self.signed(result))
        }
        return out
    }

    func refresh() async throws { try await AppStore.sync() }

    /// Purchases that arrive by themselves: approved later, renewed, bought on another iPhone, or
    /// interrupted before our server heard about them. Runs for the app's whole life.
    func listen(_ handle: @escaping @MainActor @Sendable (SignedPurchase) async -> Void) {
        guard updates == nil else { return }
        updates = Task {
            for await result in Transaction.updates {
                await handle(await Self.signed(result))
            }
        }
    }

    /// The signature isn't judged on the phone: the server checks it against Apple's root
    /// certificate, so an unverified one simply gets refused there.
    private static func signed(_ result: VerificationResult<Transaction>) async -> SignedPurchase {
        let transaction = result.unsafePayloadValue
        let status = await transaction.subscriptionStatus
        return SignedPurchase(
            business: transaction.appAccountToken,
            transaction: result.jwsRepresentation,
            renewal: status?.renewalInfo.jwsRepresentation,
            finish: { await transaction.finish() })
    }
}

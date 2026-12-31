import Foundation
import Testing
@testable import EponaKit

/// The business's own plan bought in the app (`PlanModel`, `PlanSync`): who may buy, prices only
/// from the App Store, and a paid purchase that is never lost or charged twice.
@MainActor
struct PlanTests {
    static let business = UUID(uuidString: "6f1d1c1e-0000-4000-8000-000000000001")!

    final class Finished: @unchecked Sendable {
        private let lock = NSLock()
        private var n = 0
        var count: Int { lock.withLock { n } }
        func add() { lock.withLock { n += 1 } }
    }

    final class FakeStore: PlanStore {
        var selling = ["pro.monthly": "₪444.90", "pro.yearly": "₪4,449", "growth.monthly": "₪539.90"]
        var result: PurchaseResult = .cancelled
        var owned: [SignedPurchase] = []
        var bought: [(id: String, business: UUID)] = []
        var fails = false

        func products(_ ids: [String]) async throws -> [StoreProduct] {
            if fails { throw URLError(.notConnectedToInternet) }
            return ids.compactMap { id in selling[id].map { StoreProduct(id: id, displayPrice: $0) } }
        }
        func purchase(_ id: String, business: UUID) async throws -> PurchaseResult {
            bought.append((id, business))
            if fails { throw URLError(.notConnectedToInternet) }
            return result
        }
        func current() async -> [SignedPurchase] { owned }
        func refresh() async throws { if fails { throw URLError(.notConnectedToInternet) } }
    }

    static func signed(_ done: Finished, business: UUID? = business) -> SignedPurchase {
        SignedPurchase(business: business, transaction: "signed-transaction", renewal: "signed-renewal", finish: { done.add() })
    }

    static func billing(_ pays: String, enabled: Bool = true, second: Bool = false) -> MockTransport.Reply {
        let products = [("starter", "month", "starter.monthly"), ("pro", "month", "pro.monthly"), ("pro", "year", "pro.yearly"), ("growth", "month", "growth.monthly")]
            .map { #"{"plan_key":"\#($0.0)","interval":"\#($0.1)","product_id":"\#($0.2)"}"# }
        return .json(200, #"{"account_token":"\#(business.uuidString.lowercased())","enabled":\#(enabled),"next_plan_key":null,"pays_with":"\#(pays)","products":[\#(products.joined(separator: ","))],"second_payment":\#(second),"state":null}"#)
    }

    static func plan(_ key: String) -> String {
        #"{"ai_credits":500,"clients":100,"key":"\#(key)","most_popular":false,"name_en":"\#(key)","name_he":"\#(key)","staff_seats":3}"#
    }

    static func subscription(_ key: String) -> MockTransport.Reply {
        .json(200, #"{"billing_interval":"month","cancel_at_period_end":false,"period_end":"2027-01-31","plan":\#(plan(key)),"status":"active","trial_ends_on":null}"#)
    }

    static func server(_ pays: String, plan key: String = "free", enabled: Bool = true) -> MockTransport {
        let t = MockTransport()
        t.on("GET", "/v1/billing/apple", billing(pays, enabled: enabled), billing("apple"))
        t.on("GET", "/v1/billing/plans", .json(200, #"{"plans":[\#(["free", "starter", "pro", "growth"].map(plan).joined(separator: ","))]}"#))
        t.on("GET", "/v1/billing", subscription(key))
        return t
    }

    static let sync = "/v1/billing/apple/transactions"

    @Test func showsOnlyWhatTheAppStoreSells() async {
        let store = FakeStore()
        let model = PlanModel(api: makeClient(Self.server("none")), store: store)
        await model.load()
        // "starter" has no product in the App Store, so there is no price to show for it.
        #expect(model.offers.map(\.plan.key) == ["pro", "growth"])
        #expect(model.offers.first?.product.displayPrice == "₪444.90")
        model.interval = .year
        #expect(model.offers.map(\.id) == ["pro.yearly"])
    }

    @Test(arguments: ["web", "invoice", "unlimited", "something-new"])
    func neverSellsToWhoeverPaysAnotherWay(_ pays: String) async {
        let store = FakeStore()
        let model = PlanModel(api: makeClient(Self.server(pays)), store: store)
        await model.load()
        #expect(!model.canBuy)
        #expect(model.offers.isEmpty)
    }

    @Test func sellsNothingWhileOff() async {
        let model = PlanModel(api: makeClient(Self.server("none", enabled: false)), store: FakeStore())
        await model.load()
        #expect(!model.canBuy)
        #expect(model.offers.isEmpty)
    }

    @Test func aPurchaseIsFinishedAfterTheServerHasIt() async throws {
        let t = Self.server("none"), store = FakeStore(), done = Finished()
        t.on("POST", Self.sync, Self.subscription("pro"))
        store.result = .bought(Self.signed(done))
        let model = PlanModel(api: makeClient(t), store: store)
        await model.load()
        await model.buy(try #require(model.offers.first))
        #expect(store.bought.first?.business == Self.business)
        #expect(model.notice == .bought)
        #expect(model.subscription?.plan.key == "pro")
        #expect(model.offers.first?.current == true)
        #expect(done.count == 1)
        let body = json(try #require(t.requests(to: Self.sync).first))
        #expect(body["transaction"] as? String == "signed-transaction")
        #expect(body["renewal"] as? String == "signed-renewal")
        // The plan it already has can't be bought again.
        await model.buy(try #require(model.offers.first))
        #expect(store.bought.count == 1)
    }

    @Test func paidButNotConfirmedIsSentAgainNotBoughtAgain() async throws {
        let t = Self.server("none"), store = FakeStore(), done = Finished()
        t.on("POST", Self.sync, problem(503, "unavailable"), Self.subscription("pro"))
        store.result = .bought(Self.signed(done))
        let model = PlanModel(api: makeClient(t), store: store)
        await model.load()
        let offer = try #require(model.offers.first)
        await model.buy(offer)
        #expect(model.unconfirmed != nil)
        #expect(done.count == 0)
        await model.buy(offer)
        #expect(store.bought.count == 1)
        await model.retry()
        #expect(model.unconfirmed == nil)
        #expect(model.notice == .bought)
        #expect(done.count == 1)
    }

    @Test func aRefusedPurchaseIsNotSentForever() async throws {
        let t = Self.server("none"), store = FakeStore(), done = Finished()
        t.on("POST", Self.sync, problem(409, "apple-other-business"))
        store.result = .bought(Self.signed(done))
        let model = PlanModel(api: makeClient(t), store: store)
        await model.load()
        await model.buy(try #require(model.offers.first))
        #expect(model.problem?.problem?.key == "apple-other-business")
        #expect(model.unconfirmed == nil)
        #expect(done.count == 1)
    }

    @Test func pendingAndCancelled() async throws {
        let store = FakeStore()
        let model = PlanModel(api: makeClient(Self.server("none")), store: store)
        await model.load()
        let offer = try #require(model.offers.first)
        store.result = .pending
        await model.buy(offer)
        #expect(model.notice == .pending)
        store.result = .cancelled
        await model.buy(offer)
        #expect(model.notice == nil)
        #expect(model.problem == nil)
        store.fails = true
        await model.buy(offer)
        #expect(model.storeFailed)
    }

    @Test func restoreTakesThisBusinessOnly() async {
        let t = Self.server("none"), store = FakeStore(), done = Finished()
        t.on("POST", Self.sync, Self.subscription("pro"))
        store.owned = [Self.signed(done, business: UUID())]
        let model = PlanModel(api: makeClient(t), store: store)
        await model.load()
        await model.restore()
        #expect(model.notice == .nothingToRestore)
        #expect(t.requests(to: Self.sync).isEmpty)
        store.owned.append(Self.signed(done))
        await model.restore()
        #expect(model.notice == .restored)
        #expect(done.count == 1)
    }

    @Test func launchSendsOnlyThisBusinesssPurchases() async {
        let t = MockTransport(), store = FakeStore(), done = Finished()
        t.on("POST", Self.sync, Self.subscription("pro"))
        await PlanSync.refresh(store, business: Self.business, api: makeClient(t))
        #expect(t.requests.isEmpty)
        store.owned = [Self.signed(done, business: nil), Self.signed(done, business: UUID()), Self.signed(done)]
        await PlanSync.refresh(store, business: Self.business, api: makeClient(t))
        #expect(t.requests(to: Self.sync).count == 1)
    }
}

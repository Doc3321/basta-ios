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
            return ids.compactMap { id in selling[id].map { StoreProduct(id: id, displayPrice: $0, freeDays: id.hasPrefix("stands") ? 14 : nil) } }
        }
        var trials: [String?] = []
        func appTransactionID() async throws -> String {
            if fails { throw URLError(.notConnectedToInternet) }
            return "704123"
        }
        func purchase(_ id: String, business: UUID, trial: String?) async throws -> PurchaseResult {
            bought.append((id, business))
            trials.append(trial)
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

    // MARK: by stands or barbers

    static let trial = "/v1/billing/apple/trial"

    static func sizes(_ pays: String, count: Int, paid: Int? = nil, next: Int? = nil, free: Bool = false, top: Int = 5) -> MockTransport {
        let t = MockTransport()
        let products = (1...top).map { #"{"plan_key":"stands","interval":"month","product_id":"stands.\#($0)","units":\#($0)}"# }
        let n: (Int?) -> String = { $0.map(String.init) ?? "null" }
        t.on("GET", "/v1/billing/apple", .json(200, #"{"account_token":"\#(business.uuidString.lowercased())","enabled":true,"free_trial":\#(free),"next_plan_key":null,"pays_with":"\#(pays)","products":[\#(products.joined(separator: ","))],"second_payment":false,"state":null}"#))
        t.on("GET", "/v1/billing/plans", .json(200, #"{"plans":[\#(plan("free"))]}"#))
        t.on("GET", "/v1/billing", .json(200, #"{"billing_interval":"month","cancel_at_period_end":false,"period_end":"2027-01-31","plan":\#(plan("stands")),"status":"active","trial_ends_on":null,"units":{"plan_key":"stands","unit":"stand","count":\#(count),"first_agorot":1000,"next_agorot":1000,"price_agorot":1000,"vat_included":null,"paid_for":\#(n(paid)),"next_paid_for":\#(n(next)),"can_add":true,"add_until":null}}"#))
        return t
    }

    static func sizeStore(_ top: Int = 5) -> FakeStore {
        let store = FakeStore()
        store.selling = Dictionary(uniqueKeysWithValues: (1...top).map { ("stands.\($0)", "₪\($0 * 10)") })
        return store
    }

    @Test func sizesStartAtWhatIsOpen() async {
        let model = PlanModel(api: makeClient(Self.sizes("none", count: 3)), store: Self.sizeStore())
        await model.load()
        #expect(model.sizes == 3...5)
        #expect(model.size == 3)
        #expect(model.sizeOffer?.product.displayPrice == "₪30")
        #expect(model.offers.isEmpty)
        model.size = 2  // fewer than are open is never on sale
        #expect(model.sizeOffer == nil)
        model.size = 5
        #expect(model.sizeOffer?.id == "stands.5")
    }

    @Test func noStandYetPaysForOne() async {
        let model = PlanModel(api: makeClient(Self.sizes("none", count: 0)), store: Self.sizeStore())
        await model.load()
        #expect(model.sizes == 1...5)
        #expect(model.size == 1)
    }

    @Test func aboveTheLargestNothingIsOnSale() async {
        let model = PlanModel(api: makeClient(Self.sizes("apple", count: 6, paid: 5)), store: Self.sizeStore())
        await model.load()
        #expect(model.sizes == nil)
        #expect(model.sizeOffer == nil)
        #expect(model.topSize == 5)
        #expect(model.isShort)
    }

    @Test func thePaidSizeIsYoursAndTheRestCanBeChosen() async {
        let model = PlanModel(api: makeClient(Self.sizes("apple", count: 2, paid: 4)), store: Self.sizeStore())
        await model.load()
        #expect(model.size == 4)
        #expect(model.sizeOffer?.current == true)
        #expect(!model.isShort)
        model.size = 2
        #expect(model.sizeOffer?.current == false)
    }

    @Test func freeDaysOnlyWhenTheServerAndTheAppStoreBothGiveThem() async {
        for free in [true, false] {
            let model = PlanModel(api: makeClient(Self.sizes("none", count: 1, free: free)), store: Self.sizeStore())
            await model.load()
            #expect(model.sizeOffer?.freeDays == (free ? 14 : nil))
        }
    }

    @Test func aSizeIsBoughtWithTheServersSignature() async throws {
        let t = Self.sizes("none", count: 2, free: true), store = Self.sizeStore(), done = Finished()
        t.on("POST", Self.trial, .json(200, #"{"free_trial":true,"signature":"signed-yes"}"#))
        t.on("POST", Self.sync, Self.subscription("stands"))
        store.result = .bought(Self.signed(done))
        let model = PlanModel(api: makeClient(t), store: store)
        await model.load()
        await model.buy(try #require(model.sizeOffer))
        #expect(store.bought.map(\.id) == ["stands.2"])
        #expect(store.trials == ["signed-yes"])
        #expect(model.notice == .bought)
        let body = json(try #require(t.requests(to: Self.trial).first))
        #expect(body["product_id"] as? String == "stands.2")
        #expect(body["app_transaction_id"] as? String == "704123")
    }

    @Test func freeDaysThatEndedMeanwhileChargeNothing() async throws {
        let t = Self.sizes("none", count: 2, free: true), store = Self.sizeStore()
        t.on("POST", Self.trial, .json(200, #"{"free_trial":false,"signature":"signed-no"}"#))
        let model = PlanModel(api: makeClient(t), store: store)
        await model.load()
        await model.buy(try #require(model.sizeOffer))
        #expect(store.bought.isEmpty)
        #expect(model.notice == .termsChanged)
    }

    @Test func withoutASignatureNothingIsBought() async throws {
        let t = Self.sizes("none", count: 2), store = Self.sizeStore()
        t.on("POST", Self.trial, problem(503, "unavailable"))
        let model = PlanModel(api: makeClient(t), store: store)
        await model.load()
        let offer = try #require(model.sizeOffer)
        await model.buy(offer)
        #expect(store.bought.isEmpty)
        #expect(model.problem != nil)
        store.fails = true
        await model.buy(offer)
        #expect(model.storeFailed)
        #expect(store.bought.isEmpty)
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

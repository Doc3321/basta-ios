import CryptoKit
import Foundation
import Testing
@testable import EponaKit

@Suite("Offline queue")
struct OfflineQueueTests {
    let key = SymmetricKey(size: .bits256)

    func sale(_ id: String, total: Int = 4500) -> QueuedWrite {
        let body = PosSaleIn(
            clientUuid: id, soldAt: fixedNow, method: .cash,
            items: [PosItemIn(productId: nil, quantity: 1, unitPriceAgorot: total, options: [], name: "ורדים")],
            branchId: nil, shiftUuid: nil)
        return .from(API.recordPosSale(body, worker: "w-token"), id: id, kind: .sale)
    }

    @Test func storesOnlyCiphertext() async throws {
        let storage = MemoryQueueStorage()
        let queue = OfflineQueue(storage: storage, cipher: QueueCipher(key: key))
        try await queue.enqueue(sale("sale-aaaaaaaa1"))
        let raw = try #require(storage.raw)
        #expect(raw.range(of: Data("sale-aaaaaaaa1".utf8)) == nil)
        #expect(raw.range(of: Data("ורדים".utf8)) == nil)
        #expect(raw.range(of: Data("w-token".utf8)) == nil)
    }

    @Test func survivesARestartWithTheSameKey() async throws {
        let storage = MemoryQueueStorage()
        let first = OfflineQueue(storage: storage, cipher: QueueCipher(key: key))
        try await first.enqueue(sale("sale-aaaaaaaa1"))
        try await first.enqueue(sale("sale-aaaaaaaa2"))
        let second = OfflineQueue(storage: storage, cipher: QueueCipher(key: key))
        #expect(await second.all.map(\.id) == ["sale-aaaaaaaa1", "sale-aaaaaaaa2"])
        // Another key (a fresh install, a signed-out device) reads nothing.
        let stranger = OfflineQueue(storage: storage, cipher: QueueCipher(key: SymmetricKey(size: .bits256)))
        #expect(await stranger.all.isEmpty)
    }

    @Test func theSameKeyIsQueuedOnce() async throws {
        let queue = OfflineQueue(storage: MemoryQueueStorage(), cipher: QueueCipher(key: key))
        try await queue.enqueue(sale("sale-aaaaaaaa1"))
        try await queue.enqueue(sale("sale-aaaaaaaa1"))
        #expect(await queue.pendingCount == 1)
    }

    @Test func flushReplaysInOrderWithTheOriginalKeys() async throws {
        let transport = MockTransport()
        transport.on("POST", "/v1/pos/sales", .json(201, Sample.sale))
        let queue = OfflineQueue(storage: MemoryQueueStorage(), cipher: QueueCipher(key: key))
        try await queue.enqueue(sale("sale-aaaaaaaa1"))
        try await queue.enqueue(sale("sale-aaaaaaaa2"))
        let result = await queue.flush(using: makeClient(transport))
        #expect(result.sent == 2)
        #expect(result.remaining == 0)
        let sent = transport.requests(to: "/v1/pos/sales")
        #expect(sent.map { json($0)["client_uuid"] as? String } == ["sale-aaaaaaaa1", "sale-aaaaaaaa2"])
        #expect(sent.allSatisfy { $0.value(forHTTPHeaderField: "x-epona-csrf") == "1" })
        #expect(sent.allSatisfy { $0.value(forHTTPHeaderField: "x-epona-pos-worker") == "w-token" })
    }

    @Test func stopsWhenTheNetworkIsDown() async throws {
        let transport = MockTransport()
        transport.setOffline(true)
        let queue = OfflineQueue(storage: MemoryQueueStorage(), cipher: QueueCipher(key: key))
        try await queue.enqueue(sale("sale-aaaaaaaa1"))
        try await queue.enqueue(sale("sale-aaaaaaaa2"))
        let result = await queue.flush(using: makeClient(transport))
        #expect(result.stalled)
        #expect(result.remaining == 2)
        #expect(transport.requests.count == 1)  // didn't hammer the rest
    }

    @Test func serverErrorsAreRetriedRefusalsAreKept() async throws {
        let transport = MockTransport()
        transport.on("POST", "/v1/pos/sales", problem(422, "validation"), problem(503, "unavailable"))
        let queue = OfflineQueue(storage: MemoryQueueStorage(), cipher: QueueCipher(key: key))
        try await queue.enqueue(sale("sale-aaaaaaaa1"))
        try await queue.enqueue(sale("sale-aaaaaaaa2"))
        let result = await queue.flush(using: makeClient(transport))
        #expect(result.refused == 1)
        #expect(result.stalled)
        #expect(await queue.refused.map(\.id) == ["sale-aaaaaaaa1"])
        #expect(await queue.refused.first?.failure == "validation")
        #expect(await queue.pendingCount == 1)
        try await queue.dismiss("sale-aaaaaaaa1")
        #expect(await queue.all.map(\.id) == ["sale-aaaaaaaa2"])
    }

    @Test func clearLeavesNothingBehind() async throws {
        let storage = MemoryQueueStorage()
        let queue = OfflineQueue(storage: storage, cipher: QueueCipher(key: key))
        try await queue.enqueue(sale("sale-aaaaaaaa1"))
        try await queue.clear()
        #expect(storage.raw == nil)
        #expect(await queue.all.isEmpty)
    }

    @Test func theKeyLivesInTheSecureStore() {
        let store = MemorySecureStore()
        let a = QueueCipher.load(from: store)
        let b = QueueCipher.load(from: store)
        #expect(store.data(for: SecureKey.queueKey)?.count == 32)
        let sealed = try? a.seal(Data("x".utf8))
        #expect(sealed.flatMap { try? b.open($0) } == Data("x".utf8))
        store.removeAll()
        let c = QueueCipher.load(from: store)
        #expect(sealed.flatMap { try? c.open($0) } == nil)
    }
}

@Suite("Cart, orders and keys")
struct LogicTests {
    func catalog() throws -> PosCatalogOut {
        try APICoding.decoder().decode(PosCatalogOut.self, from: Data(Sample.catalog.utf8))
    }

    @Test func optionsChangeThePriceAndStackSeparately() throws {
        let roses = try #require(try catalog().items.first)
        var cart = Cart()
        #expect(Cart.missingRequired(roses, [:]) == ["size"])
        cart.add(roses, choices: ["size": ["l"]])
        cart.add(roses, choices: ["size": ["l"]])
        cart.add(roses, choices: ["size": ["s"]])
        #expect(cart.lines.count == 2)
        #expect(cart.count == 3)
        #expect(cart.totalAgorot == 6500 * 2 + 4500)
        let items = cart.saleItems(locale: .he)
        #expect(items.first?.unitPriceAgorot == 6500)
        #expect(items.first?.options == ["גדול"])
        cart.setQuantity(cart.lines[0].id, 0)
        #expect(cart.totalAgorot == 4500)
    }

    @Test func clientUUIDsMatchTheAPIPattern() {
        let a = ClientUUID.make("sale")
        #expect(a.hasPrefix("sale-"))
        #expect(ClientUUID.isValid(a))
        #expect(a != ClientUUID.make("sale"))
        #expect(!ClientUUID.isValid("short"))
        #expect(!ClientUUID.isValid("sale with spaces"))
    }

    @Test func orderFlowMirrorsTheAPI() {
        #expect(OrderFlow.next(.new, fulfilment: "pickup") == .confirmed)
        #expect(OrderFlow.next(.ready, fulfilment: "pickup") == .completed)
        #expect(OrderFlow.next(.ready, fulfilment: "delivery") == .outForDelivery)
        #expect(OrderFlow.next(.completed, fulfilment: "pickup") == nil)
        #expect(!OrderFlow.moves(.ready, fulfilment: "pickup").contains(.outForDelivery))
        #expect(OrderFlow.moves(.awaitingPayment, fulfilment: "pickup") == [.cancelled])
    }

    @Test func productQRCodes() {
        let id = UUID()
        #expect(ProductCode.productID(from: id.uuidString) == id)
        #expect(ProductCode.productID(from: "epona:product:\(id.uuidString.lowercased())") == id)
        #expect(ProductCode.productID(from: "7290000000001") == nil)
    }

    @Test func capabilitiesShapeTheTabs() {
        let seller = Capabilities(permissions: ["pos:sell"], role: "staff")
        #expect(seller.tabs == [.pos, .more])
        #expect(seller.home == .pos)
        let owner = Capabilities(permissions: ["chain:read", "shop:read", "pos:sell", "ai:use", "settings:manage"], role: "owner")
        #expect(owner.tabs == [.today, .orders, .pos, .insights, .more])
        #expect(owner.ask && owner.briefing)
        let manager = Capabilities(permissions: ["shop:read"], role: "manager")
        #expect(!manager.ask)
        #expect(manager.home == .orders)

        // A stand employee: their station, the till, their own numbers.
        let employee = Capabilities(permissions: ["station:self", "pos:sell"], role: "staff")
        #expect(employee.employee)
        #expect(employee.tabs == [.station, .me, .pos, .wallet, .closeDay])
        #expect(employee.home == .station)
        #expect(!employee.stallManager)

        // An owner with everything: the till steps into More so the bar keeps four + More.
        let full = Capabilities(
            permissions: ["chain:read", "shop:read", "shop:manage", "pos:sell", "ai:use", "ops:read", "ops:manage", "supply:manage", "payments:read", "station:self"],
            role: "owner")
        #expect(!full.employee)
        #expect(full.tabs == [.today, .ops, .orders, .insights, .more])
        #expect(full.overflow == [.pos])
        #expect(full.reviewProofs && full.closeBranch)

        // A branch manager without the chain: the stall screens and the till.
        let branch = Capabilities(permissions: ["shop:read", "shop:manage", "pos:sell", "ops:read", "ops:manage", "supply:manage", "payments:read"], role: "staff")
        #expect(branch.tabs == [.ops, .orders, .pos, .insights, .more])
    }

    @Test func receiptText() {
        let r = Receipt(
            id: "sale-x", lines: [.init(name: "ורדים", options: "גדול", quantity: 2, totalAgorot: 13000)],
            totalAgorot: 13000, method: .bit, soldAt: fixedNow, workerName: "נועה", queued: false)
        let labels = ReceiptLabels(business: "פרחי השרון", total: "סה״כ", method: "תשלום", methodName: "ביט", seller: "מוכר/ת", thanks: "תודה!")
        let text = Bidi.strip(ReceiptText.render(r, labels: labels, locale: .he))
        #expect(text.contains("04/10 09:30"))
        #expect(text.contains("2× ורדים (גדול) · 130.00\u{00A0}₪"))
        #expect(text.contains("סה״כ: 130.00\u{00A0}₪"))
        #expect(text.contains("מוכר/ת: נועה"))
    }
}

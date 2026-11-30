import CryptoKit
import Foundation
import Testing
@testable import EponaKit

@MainActor
@Suite("Session")
struct SessionModelTests {
    @Test func passwordThenSecondFactor() async {
        let t = MockTransport()
        t.on("POST", "/v1/auth/login", .json(200, Sample.me(mfa: "verify")))
        t.on("POST", "/v1/auth/mfa/sms/send", .json(200, #"{"expires_in":600,"phone_hint":"•••• 4567"}"#))
        t.on("POST", "/v1/auth/mfa/verify", .json(200, #"{"me":\#(Sample.ownerMe),"recovery_codes":null}"#))
        let session = SessionModel(api: makeClient(t), store: MemorySecureStore())
        await session.signIn(email: " dana@example.com ", password: "secret")
        #expect(session.phase == .secondFactor)
        #expect(session.hasSms)
        await session.sendSmsCode()
        #expect(session.smsHint == "•••• 4567")
        await session.verify(code: "123 456")
        #expect(session.phase == .signedIn)
        #expect(session.capabilities.chain)
        let login = t.requests(to: "/v1/auth/login").first!
        #expect(json(login)["email"] as? String == "dana@example.com")
        #expect(login.value(forHTTPHeaderField: "x-epona-csrf") == "1")
        #expect(json(t.requests(to: "/v1/auth/mfa/verify").first!)["code"] as? String == "123456")
    }

    @Test func noSecondFactorYetMeansSetup() async {
        let t = MockTransport()
        t.on("POST", "/v1/auth/login", .json(200, Sample.me(mfa: "setup")))
        let session = SessionModel(api: makeClient(t), store: MemorySecureStore())
        await session.signIn(email: "a@b.co", password: "x")
        #expect(session.phase == .setupSecondFactor)
    }

    @Test func wrongPasswordShowsTheProblem() async {
        let t = MockTransport()
        t.on("POST", "/v1/auth/login", problem(401, "unauthenticated"))
        let session = SessionModel(api: makeClient(t), store: MemorySecureStore())
        await session.signIn(email: "a@b.co", password: "x")
        #expect(session.phase == .restoring || session.phase == .signedOut)
        #expect(session.problem?.problem?.status == 401)
    }

    @Test func restoreOfflineUsesTheKeychainCopy() async {
        let store = MemorySecureStore()
        let online = MockTransport()
        online.on("GET", "/v1/auth/me", .json(200, Sample.ownerMe))
        let first = SessionModel(api: makeClient(online), store: store)
        await first.restore()
        #expect(first.phase == .signedIn)

        let offline = MockTransport()
        offline.setOffline(true)
        let second = SessionModel(api: makeClient(offline), store: store)
        await second.restore()
        #expect(second.phase == .signedIn)
        #expect(second.offline)
        #expect(second.business?.slug == "flowers")
    }

    @Test func expiredSessionWipesEverything() async {
        let store = MemorySecureStore()
        store.set(Data("x".utf8), for: SecureKey.queueKey)
        let t = MockTransport()
        t.on("GET", "/v1/auth/me", problem(401, "unauthenticated"))
        var cleared = false
        let session = SessionModel(api: makeClient(t), store: store, onSignOut: { cleared = true })
        await session.restore()
        #expect(session.phase == .signedOut)
        await session.signOut()
        #expect(cleared)
        #expect(store.data(for: SecureKey.queueKey) == nil)
    }

    @Test func switchingBusiness() async {
        let t = MockTransport()
        t.on("GET", "/v1/auth/me", .json(200, Sample.ownerMe))
        let switched = Sample.ownerMe
            .replacingOccurrences(of: #""name":"פרחי השרון","permissions""#, with: #""name":"מאפיית שבת","permissions""#)
            .replacingOccurrences(of: #""role":"owner","slug":"flowers"},"#, with: #""role":"owner","slug":"bakery"},"#)
        t.on("POST", "/v1/auth/switch-business", .json(200, switched))
        let session = SessionModel(api: makeClient(t), store: MemorySecureStore())
        await session.restore()
        await session.switchBusiness(slug: "bakery")
        #expect(session.business?.slug == "bakery")
        #expect(json(t.requests(to: "/v1/auth/switch-business").first!)["slug"] as? String == "bakery")
        await session.switchBusiness(slug: "bakery")
        #expect(t.requests(to: "/v1/auth/switch-business").count == 1)
    }
}

@MainActor
@Suite("Till")
struct PosModelTests {
    func model(_ t: MockTransport, store: MemorySecureStore = MemorySecureStore()) -> (PosModel, OfflineQueue) {
        let queue = OfflineQueue(storage: MemoryQueueStorage(), cipher: QueueCipher(key: SymmetricKey(size: .bits256)))
        let pos = PosModel(api: makeClient(t), queue: queue, store: store, locale: { .he }, now: { fixedNow })
        return (pos, queue)
    }

    func online() -> MockTransport {
        let t = MockTransport()
        t.on("GET", "/v1/shop/branches", .json(200, Sample.branches))
        t.on("GET", "/v1/pos/catalog", .json(200, Sample.catalog))
        t.on("GET", "/v1/pos/workers", .json(200, #"[{"id":"7a100000-0000-4000-8000-000000000001","name":"נועה"}]"#))
        t.on("GET", "/v1/pos/shifts/current", .json(200, "null"))
        return t
    }

    @Test func sellsOnline() async throws {
        let t = online()
        t.on("POST", "/v1/pos/sales", .json(201, Sample.sale))
        let (pos, _) = model(t)
        await pos.load()
        #expect(pos.branchID?.uuidString.lowercased() == "7c000000-0000-4000-8000-000000000001")
        let roses = try #require(pos.items.first)
        pos.add(roses, choices: ["size": ["s"]])
        let receipt = try #require(await pos.pay(.bit))
        #expect(!receipt.queued)
        #expect(receipt.rewardsEarned == 1)
        #expect(pos.cart.isEmpty)
        let body = json(try #require(t.requests(to: "/v1/pos/sales").first))
        #expect(body["method"] as? String == "bit")
        #expect((body["branch_id"] as? String)?.lowercased() == "7c000000-0000-4000-8000-000000000001")
        #expect(body["sold_at"] as? String == "2026-10-04T06:30:00.000Z")
        #expect((body["client_uuid"] as? String).map(ClientUUID.isValid) == true)
    }

    @Test func offlineSaleQueuesAndReplaysWithTheSameKey() async throws {
        let t = online()
        let (pos, queue) = model(t)
        await pos.load()
        pos.add(try #require(pos.items.last))
        t.setOffline(true)
        let receipt = try #require(await pos.pay(.cash))
        #expect(receipt.queued)
        #expect(pos.pending == 1)
        #expect(pos.todayTotal == 500)

        t.setOffline(false)
        t.on("POST", "/v1/pos/sales", .json(201, Sample.sale))
        await pos.flush()
        #expect(pos.pending == 0)
        #expect(await queue.all.isEmpty)
        let sent = t.requests(to: "/v1/pos/sales")
        #expect(sent.count == 2)  // the offline attempt and the replay
        #expect(json(sent[0])["client_uuid"] as? String == receipt.id)
        #expect(json(sent[1])["client_uuid"] as? String == receipt.id)
    }

    @Test func refusedSaleKeepsTheCart() async throws {
        let t = online()
        t.on("POST", "/v1/pos/sales", problem(403, "forbidden"))
        let (pos, _) = model(t)
        await pos.load()
        pos.add(try #require(pos.items.last))
        #expect(await pos.pay(.cash) == nil)
        #expect(!pos.cart.isEmpty)
        #expect(pos.problem?.problem?.status == 403)
    }

    @Test func workerPinAndShift() async throws {
        let t = online()
        t.on("POST", "/v1/pos/workers/switch", .json(200, #"{"expires_in":57600,"token":"w-1","worker":{"id":"7a100000-0000-4000-8000-000000000001","name":"נועה"}}"#))
        t.setOffline(false)
        let store = MemorySecureStore()
        let (pos, _) = model(t, store: store)
        await pos.load()
        let ok = await pos.switchWorker(UUID(uuidString: "7a100000-0000-4000-8000-000000000001")!, pin: "4821")
        #expect(ok)
        #expect(pos.worker?.worker.name == "נועה")

        // Clock in offline: the shift key is kept and sales attach to it.
        t.setOffline(true)
        await pos.clockIn(floatAgorot: 20000)
        #expect(pos.shiftOpen)
        let shiftKey = try #require(pos.shiftUUID)
        pos.add(try #require(pos.items.last))
        _ = await pos.pay(.cash)
        let queued = t.requests(to: "/v1/pos/sales").last!
        #expect(json(queued)["shift_uuid"] as? String == shiftKey)
        #expect(queued.value(forHTTPHeaderField: "x-epona-pos-worker") == "w-1")

        // The device remembers the worker and the shift (Keychain), not in plain files.
        let (again, _) = model(t, store: store)
        #expect(again.worker?.token == "w-1")
        #expect(again.shiftUUID == shiftKey)
    }
}

@MainActor
@Suite("Orders board and chain")
struct BoardModelTests {
    @Test func swipeAdvancesAndRollsBack() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/shop/orders", .json(200, "[\(Sample.order(status: "new", number: 12)),\(Sample.order(status: "ready", number: 13))]"))
        t.on("POST", "/v1/shop/orders/7e000000-0000-4000-8000-000000000012/status", .json(200, Sample.order(status: "confirmed", number: 12)))
        t.on("POST", "/v1/shop/orders/7e000000-0000-4000-8000-000000000013/status", problem(409, "conflict"))
        let board = OrdersBoardModel(api: makeClient(t), now: fixedNow)
        await board.load()
        #expect(board.orders(in: .new).count == 1)
        #expect(board.openCount == 2)

        let first = try #require(board.orders(in: .new).first)
        #expect(await board.advance(first))
        #expect(board.orders(in: .confirmed).count == 1)

        let ready = try #require(board.orders(in: .ready).first)
        #expect(await board.advance(ready) == false)
        #expect(board.orders(in: .ready).count == 1)
        #expect(board.problem?.problem?.status == 409)
        let query = t.requests(to: "/v1/shop/orders").first?.url?.query
        #expect(query == "day=2026-10-04")
    }

    @Test func resolvingAnAlertIsOptimistic() async throws {
        let t = MockTransport()
        let today = """
        {"alerts":[{"branch_id":null,"branch_name":"חיפה","created_at":"2026-10-04T06:00:00Z","day":"2026-10-04","facts":{"minutes":45},"id":"7a200000-0000-4000-8000-000000000001","read":false,"resolved":false,"rule":"no_open_shift","severity":"warning"}],
         "as_of":"2026-10-04T06:30:00Z","branches":[],"day":"2026-10-04","hourly":[],"scoped":false,
         "totals":{"alerts_open":1,"branches_open":0,"branches_total":0,"cash_issues":0,"last_week_agorot":0,"low_stock":0,"online_agorot":0,"open_shifts":0,"orders_waiting":0,"sales_agorot":0,"sold_out":0,"transactions":0}}
        """
        t.on("GET", "/v1/chain/today", .json(200, today))
        t.on("POST", "/v1/chain/alerts/7a200000-0000-4000-8000-000000000001/resolve", .json(204, ""))
        let chain = ChainTodayModel(api: makeClient(t))
        await chain.load()
        #expect(chain.openAlerts.count == 1)
        await chain.resolve(try #require(chain.openAlerts.first))
        #expect(chain.openAlerts.isEmpty)
        #expect(chain.problem == nil)
    }
}

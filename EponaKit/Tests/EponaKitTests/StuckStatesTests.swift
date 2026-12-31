import CryptoKit
import Foundation
import Testing
@testable import EponaKit

// The 1.1 fixes (one regression test per bug): switching business, links before a sign-in, the
// first password, a day opened early, "done" transfers, undo, 2FA setup, location, and the till
// and station flags that could stay stuck.

private let shopA = UUID(uuidString: "6f1d1c1e-0000-4000-8000-000000000001")!
private let shopB = UUID(uuidString: "6f1d1c1e-0000-4000-8000-000000000002")!

private func sale(_ id: String) -> QueuedWrite {
    .from(
        API.recordPosSale(
            PosSaleIn(
                clientUuid: id, soldAt: fixedNow, method: .cash,
                items: [PosItemIn(productId: nil, quantity: 1, unitPriceAgorot: 4500, options: [], name: "ורדים")],
                branchId: nil, shiftUuid: nil),
            worker: nil),
        id: id, kind: .sale)
}

private func memoryQueue() -> OfflineQueue {
    OfflineQueue(storage: MemoryQueueStorage(), cipher: QueueCipher(key: SymmetricKey(size: .bits256)))
}

/// A file that can't be read while the phone is locked.
private final class LockedStorage: QueueStorage, @unchecked Sendable {
    let inner = MemoryQueueStorage()
    var locked = false

    func load() throws -> Data? {
        if locked { throw CocoaError(.fileReadNoPermission) }
        return try inner.load()
    }
    func save(_ data: Data) throws { try inner.save(data) }
    func wipe() throws { try inner.wipe() }
}

@Suite("Switching business")
@MainActor
struct BusinessSwitchTests {
    @Test func waitingSalesGoOutFirst() async throws {
        let t = MockTransport()
        t.on("POST", "/v1/pos/sales", .json(201, Sample.sale))
        let queue = memoryQueue()
        try await queue.enqueue(sale("sale-aaaaaaaa1"))
        #expect(await BusinessSwitch.sendWaiting([queue, memoryQueue()], using: makeClient(t)) == 0)
        #expect(await queue.all.isEmpty)
    }

    @Test func aSaleThatCannotGoOutKeepsTheBusinessAndTheSale() async throws {
        let t = MockTransport()
        t.setOffline(true)
        let queue = memoryQueue()
        try await queue.enqueue(sale("sale-aaaaaaaa1"))
        #expect(await BusinessSwitch.sendWaiting([queue], using: makeClient(t)) == 1)
        #expect(await queue.pendingCount == 1)
    }

    @Test func theTillForgetsAnotherBusinessesStandWorkerAndShift() async throws {
        let store = MemorySecureStore()
        let stand = UUID()
        let state = PosModel.DeviceState(businessID: shopA, branchID: stand, shiftUUID: "shift-aaaaaaaa1", worker: nil)
        store.set(try APICoding.encoder().encode(state), for: SecureKey.device)
        func till(_ business: UUID) -> PosModel {
            PosModel(api: makeClient(MockTransport()), queue: memoryQueue(), store: store,
                     locale: { .he }, now: { fixedNow }, business: business)
        }
        #expect(till(shopA).branchID == stand)
        #expect(till(shopA).shiftUUID == "shift-aaaaaaaa1")
        #expect(till(shopB).branchID == nil)
        #expect(till(shopB).shiftUUID == nil)
    }
}

@Suite("The offline queue never loses a sale")
@MainActor
struct QueueSafetyTests {
    @Test func aQueueThatCannotBeReadYetIsNeverOverwritten() async throws {
        let storage = LockedStorage()
        let cipher = QueueCipher(key: SymmetricKey(size: .bits256))
        try await OfflineQueue(storage: storage, cipher: cipher).enqueue(sale("sale-aaaaaaaa1"))

        // Relaunched on a locked phone.
        storage.locked = true
        let t = MockTransport()
        t.on("POST", "/v1/pos/sales", problem(503, "busy"))
        let queue = OfflineQueue(storage: storage, cipher: cipher)
        #expect(await queue.flush(using: makeClient(t)).stalled)
        await #expect(throws: (any Error).self) { try await queue.enqueue(sale("sale-aaaaaaaa2")) }

        storage.locked = false
        #expect(await queue.all.map(\.id) == ["sale-aaaaaaaa1"])
        try await queue.enqueue(sale("sale-aaaaaaaa2"))
        #expect(await queue.pendingCount == 2)
    }

    @Test func aRefusedWriteIsReplacedByANewOne() async throws {
        let t = MockTransport()
        t.on("POST", "/v1/pos/sales", problem(422, "validation"), .json(201, Sample.sale))
        let queue = memoryQueue()
        try await queue.enqueue(sale("sale-aaaaaaaa1"))
        _ = await queue.flush(using: makeClient(t))
        #expect(await queue.refused.count == 1)
        try await queue.enqueue(sale("sale-aaaaaaaa1"))
        #expect(await queue.refused.isEmpty)
        #expect(await queue.flush(using: makeClient(t)).sent == 1)
    }

    @Test func a401KeepsTheQueueForTheSamePerson() async throws {
        let t = MockTransport()
        t.on("POST", "/v1/auth/login", .json(200, Sample.ownerMe))
        let store = MemorySecureStore()
        let key = SymmetricKey(data: Data(repeating: 7, count: 32)).withUnsafeBytes { Data($0) }
        var wiped = 0
        let session = SessionModel(api: makeClient(t), store: store, onSignOut: { wiped += 1 })

        await session.signIn(email: "dana@example.com", password: "x")
        store.set(key, for: SecureKey.queueKey)
        await session.expire(keepUnsent: true)
        #expect(session.phase == .signedOut && wiped == 0)
        #expect(store.data(for: SecureKey.queueKey) == key)
        #expect(session.unsentOwner?.business == shopA)
        #expect(store.data(for: "session.me") == nil)

        // Their own sign-out still deletes everything.
        await session.signIn(email: "dana@example.com", password: "x")
        await session.expire()
        #expect(wiped == 1)
        #expect(store.data(for: SecureKey.queueKey) == nil && session.unsentOwner == nil)
    }
}

@Suite("Sign-in")
@MainActor
struct SignInStuckTests {
    @Test func twoFactorSetupCanBeTriedAgain() async {
        let t = MockTransport()
        t.on("POST", "/v1/auth/mfa/setup", .offline, .json(200, #"{"secret":"ABCD","otpauth_uri":"otpauth://totp/x"}"#))
        let session = SessionModel(api: makeClient(t), store: MemorySecureStore())
        await session.startAppSetup()
        #expect(session.appSetupFailed && session.appSetup == nil && session.problem == .network)
        await session.startAppSetup()
        #expect(!session.appSetupFailed && session.appSetup != nil && session.problem == nil)
    }

    @Test func anAcceptedCodeIsNotSentTwice() async {
        let t = MockTransport()
        t.on("POST", "/v1/station/auth/verify", .json(200, #"{"ok":true,"next":"/station"}"#))
        t.on("GET", "/v1/auth/me", .offline, .json(200, Sample.ownerMe))
        let session = SessionModel(api: makeClient(t), store: MemorySecureStore())
        await session.verifyPhoneSignIn(phone: "0541234567", code: "123456")
        guard session.phoneVerified else {
            Issue.record("the code was not accepted: \(String(describing: session.problem))")
            return
        }
        #expect(session.phase != .signedIn)
        await session.verifyPhoneSignIn(phone: "0541234567", code: "123456")
        #expect(session.phase == .signedIn && !session.phoneVerified)
        #expect(t.requests(to: "/v1/station/auth/verify").count == 1)
    }

    @Test func theOfflineLookGoesWhenTheNetworkIsBack() async {
        let t = MockTransport()
        t.on("GET", "/v1/auth/me", .json(200, Sample.ownerMe))
        let store = MemorySecureStore()
        await SessionModel(api: makeClient(t), store: store).restore()
        t.setOffline(true)
        let session = SessionModel(api: makeClient(t), store: store)
        await session.restore()
        #expect(session.phase == .signedIn && session.offline)
        t.setOffline(false)
        await session.watchOffline(every: .milliseconds(1))
        #expect(!session.offline)
    }

    @Test func aSignInLinkOpensItsPageOnThisHostOnly() {
        func target(_ link: String) -> AuthLink.Target {
            AuthLink.target(for: URL(string: "https://app.eponaapp.com" + link)!, officeHost: "app.eponaapp.com")
        }
        #expect(target("/login?next=%2Fops%2Ftransfers%3Ffrom%3Da") == .office("/ops/transfers?from=a"))
        #expect(target("/en/station-login?next=%2Fstation%2Frequests") == .office("/station/requests"))
        #expect(target("/login") == .ignore)
        #expect(target("/login?next=%2F%2Fevil.com%2Fops") == .ignore)
        #expect(target("/login?next=https%3A%2F%2Fevil.com%2Fops") == .ignore)
        #expect(target("/login?next=%2F%5Cevil.com") == .ignore)
        #expect(target("/login?next=%2Flogin%3Fnext%3D%2Flogin") == .ignore)
    }

    @Test func theFirstPasswordAsksForAFreshCheckInstead() async throws {
        let t = MockTransport()
        let bare = Sample.ownerMe.replacingOccurrences(of: #""name":"דנה"}}"#, with: #""name":"דנה","has_password":false}}"#)
        t.on("GET", "/v1/auth/me", .json(200, bare), .json(200, Sample.ownerMe))
        t.on("POST", "/v1/auth/password", problem(403, "reverify-required"), .json(204, ""))
        t.on("POST", "/v1/auth/reverify", .json(204, ""))
        let model = AccountSettingsModel(api: makeClient(t))
        await model.load()
        #expect(!model.hasPassword)
        model.newPassword = "a brand new one"
        #expect(model.canChangePassword)
        #expect(!(await model.changePassword()))
        #expect(model.problem(.password) == nil)
        let step = try #require(model.verify)
        #expect(step.asking && !step.hasPassword)
        step.code = "123456"
        await step.confirm()
        #expect(model.done == .password && model.newPassword.isEmpty && !step.asking)
        #expect(t.requests(to: "/v1/auth/password").count == 2)
    }
}

@Suite("Transfers and the day")
@MainActor
struct TransferDayStuckTests {
    private func row(_ product: String, _ status: String) -> String {
        ControlSample.transfer(status).replacingOccurrences(of: ControlSample.gerbera, with: product)
            .replacingOccurrences(of: "7f700000-0000-4000-8000-000000000001", with: UUID().uuidString)
    }

    @Test func doneIsNotASuccessUntilEveryLineArrived() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/stall-ops/control", .json(200, TransferAlertSample.control))
        t.on("POST", "/v1/stall-ops/transfers/batch",
             .json(201, "[\(row(ControlSample.gerbera, "accepted")),\(row(TransferAlertSample.rose, "expired"))]"),
             .json(201, "[\(row(ControlSample.gerbera, "accepted")),\(row(TransferAlertSample.rose, "accepted"))]"))
        let model = ControlCenterModel(api: makeClient(t))
        await model.load()
        let s = try #require(model.control?.suggestions.first)
        var uuids = TransferAlert.clientUUIDs(s)
        #expect(!(await model.markDone(s, clientUUIDs: uuids)))
        #expect(model.problem?.problem?.key == "transfer-incomplete")
        // Only the closed line gets a new uuid, so the next tap moves it and never the other twice.
        let rose = try #require(UUID(uuidString: TransferAlertSample.rose))
        #expect(Array(model.renewedUUIDs.keys) == [rose])
        uuids.merge(model.renewedUUIDs) { _, new in new }
        #expect(await model.markDone(s, clientUUIDs: uuids))
        #expect(model.problem == nil)
    }

    @Test func aRefusedUndoReadsTheRowAgainAndKeepsTheReason() async throws {
        let t = MockTransport()
        func list(_ undo: Bool) -> String {
            #"{"day":"2026-10-04","moved_units":3,"transfers":[{"transfer":\#(ControlSample.transfer("accepted")),"can_undo":\#(undo),"undo_blocker":\#(undo ? "null" : "\"sold\"")}]}"#
        }
        t.on("GET", "/v1/stall-ops/transfers/history", .json(200, list(true)), .json(200, list(false)))
        t.on("POST", "/v1/stall-ops/transfers/7F700000-0000-4000-8000-000000000001/undo", problem(409, "transfer-sold"))
        t.on("POST", "/v1/stall-ops/transfers/7f700000-0000-4000-8000-000000000001/undo", problem(409, "transfer-sold"))
        let model = TransferHistoryModel(api: makeClient(t))
        await model.load()
        let first = try #require(model.list?.transfers?.first)
        #expect(first.canUndo == true)
        #expect(!(await model.undo(first)))
        #expect(model.list?.transfers?.first?.canUndo == false)
        #expect(model.undoProblem?.problem?.key == "transfer-sold")
        await model.load()  // the half-minute refresh
        #expect(model.undoProblem != nil && !model.busy)
    }

    @Test func theDayCloseReachesADayOpenedEarly() async {
        func day(_ day: String) -> String {
            """
            {"can_close": true, "closing": null, "report":
             {"day": "\(day)", "discrepancies": 0, "discrepancy_agorot": 0, "employees": [],
              "generated_at": "2026-10-04T17:00:00Z", "weekday": 3, "blocked": false,
              "payments": {"buckets": [], "total_agorot": 0, "transactions": 0, "unresolved": 0, "verified_agorot": 0, "verified_count": 0},
              "summary": {"bit_agorot": 0, "bonuses_agorot": 0, "card_agorot": 0, "cash_agorot": 0, "discounts_agorot": 0,
                          "expenses_agorot": 0, "goods_agorot": 0, "net_agorot": 0, "paybox_agorot": 0, "revenue_agorot": 0,
                          "units": 0, "wages_agorot": 0, "sales_count": 0},
              "warnings": [], "checklist": []}}
            """
        }
        let t = MockTransport()
        t.on("GET", "/v1/stall-ops/day-end", .json(200, day("2026-10-05")), .json(200, day("2026-10-04")), .json(200, day("2026-10-05")))
        let model = DayEndModel(api: makeClient(t), now: { fixedNow })
        await model.load()
        #expect(model.day == JerusalemTime.adding(days: 1, to: model.today))
        #expect(!model.canGoForward && !model.isToday)
        await model.previousDay()
        #expect(model.isToday && model.canGoForward)
        await model.nextDay()
        #expect(!model.canGoForward && model.data?.report.day == model.day)
        let asked = t.requests(to: "/v1/stall-ops/day-end").map { $0.url?.query ?? "" }
        #expect(asked == ["", "day=2026-10-04", "day=2026-10-05"])
    }

    @Test func aFormForSomeoneElseIsAnotherWrite() {
        var kept = KeptUUID("open")
        let first = kept.uuid(for: ["dana", "big"])
        #expect(kept.uuid(for: ["dana", "big"]) == first)
        let other = kept.uuid(for: ["yossi", "big"])
        #expect(other != first)
        kept.renew()
        #expect(kept.uuid(for: ["yossi", "big"]) != other)
    }
}

@MainActor
private final class Counter {
    var count = 0
}

@Suite("Location and the shift")
@MainActor
struct WaitAndShiftTests {
    @Test func everyoneWhoAsksForTheLocationGetsAnAnswer() async {
        let wait = SharedWait<Int>()
        let started = Counter()
        let a = Task { await wait.value(timeout: .seconds(30)) { started.count += 1 } }
        let b = Task { await wait.value(timeout: .seconds(30)) { started.count += 1 } }
        while !wait.isWaiting { await Task.yield() }
        for _ in 0..<20 { await Task.yield() }
        wait.finish(7)
        #expect(await a.value == 7)
        #expect(await b.value == 7)
        #expect(started.count == 1)
    }

    @Test func noAnswerEndsAfterTheTimeout() async {
        let wait = SharedWait<Int>()
        #expect(await wait.value(timeout: .milliseconds(5), start: {}) == nil)
        #expect(!wait.isWaiting)
    }

    @Test func aQueuedClockOutLeavesNoErrorBehind() async {
        let t = MockTransport()
        t.setOffline(true)
        let pos = PosModel(api: makeClient(t), queue: memoryQueue(), store: MemorySecureStore(), locale: { .he }, now: { fixedNow })
        await pos.load()
        #expect(pos.problem == .network)
        await pos.clockIn(floatAgorot: 1000)
        #expect(pos.shiftOpen && pos.problem == nil)
        #expect(await pos.clockOut(countedAgorot: 2000) == nil)
        #expect(!pos.shiftOpen && pos.problem == nil && pos.pending == 2)
    }

    @Test func aLostAnswerKeepsTheStationOnScreen() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/station", .json(200, StallSample.station), .offline)
        let model = StationModel(api: makeClient(t), queue: memoryQueue())
        await model.refreshStation()
        #expect(model.station != nil)
        await model.refreshStation()
        #expect(model.station != nil)
    }
}

/// Answers a sale only when told to, so a test can look at the phone while it is on its way.
private final class SlowSaleTransport: HTTPTransport, @unchecked Sendable {
    let inner: MockTransport
    let onSale: @Sendable () async -> Void

    init(_ inner: MockTransport, onSale: @escaping @Sendable () async -> Void) {
        self.inner = inner
        self.onSale = onSale
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        if request.url?.path == "/api/v1/pos/sales" { await onSale() }
        return try await inner.send(request)
    }
}

@Suite("The till in the middle of things")
@MainActor
struct TillEdgeTests {
    private func routes() -> MockTransport {
        let t = MockTransport()
        t.on("GET", "/v1/shop/branches", .json(200, Sample.branches))
        t.on("GET", "/v1/pos/catalog", .json(200, Sample.catalog))
        t.on("GET", "/v1/pos/workers", .json(200, "[]"))
        t.on("GET", "/v1/pos/shifts/current", .json(200, "null"))
        t.on("POST", "/v1/pos/sales", .json(201, Sample.sale))
        return t
    }

    @Test func aSaleIsOnThePhoneBeforeItsAnswer() async throws {
        let storage = MemoryQueueStorage()
        let cipher = QueueCipher(key: SymmetricKey(size: .bits256))
        let queue = OfflineQueue(storage: storage, cipher: cipher)
        let inner = routes()
        let flusher = makeClient(inner)
        // Mid-request: a relaunched app finds the sale and would send it; this one's flush doesn't.
        let slow = SlowSaleTransport(inner) {
            #expect(await OfflineQueue(storage: storage, cipher: cipher).pendingCount == 1)
            #expect(await queue.pendingCount == 0)
            #expect(await queue.flush(using: flusher).sent == 0)
        }
        let pos = PosModel(api: APIClient(environment: .production, transport: slow), queue: queue,
                           store: MemorySecureStore(), locale: { .he }, now: { fixedNow })
        await pos.load()
        pos.add(try #require(pos.items.last))
        let receipt = try #require(await pos.pay(.cash))
        #expect(!receipt.queued)
        #expect(inner.requests(to: "/v1/pos/sales").count == 1)
        #expect(await queue.all.isEmpty)
        #expect(try storage.load() == nil)
    }

    @Test func aRefusedSaleLeavesNothingWaiting() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/pos/catalog", .json(200, Sample.catalog))
        t.on("POST", "/v1/pos/sales", problem(409, "over-supply"))
        let queue = memoryQueue()
        let pos = PosModel(api: makeClient(t), queue: queue, store: MemorySecureStore(), locale: { .he }, now: { fixedNow })
        await pos.load()
        pos.add(try #require(pos.items.last))
        #expect(await pos.pay(.cash) == nil)
        #expect(await queue.all.isEmpty)
        #expect(!pos.cart.isEmpty)
    }

    @Test func anExpiredWorkerNeverSellsAsTheDevicesOwner() async throws {
        let t = routes()
        t.on("POST", "/v1/pos/workers/switch", .json(200, #"{"expires_in":60,"token":"w-1","worker":{"id":"7a100000-0000-4000-8000-000000000001","name":"נועה"}}"#))
        let clock = Clock(fixedNow)
        let pos = PosModel(api: makeClient(t), queue: memoryQueue(), store: MemorySecureStore(), locale: { .he }, now: { clock.now })
        await pos.load()
        #expect(await pos.switchWorker(UUID(uuidString: "7a100000-0000-4000-8000-000000000001")!, pin: "4821"))
        pos.add(try #require(pos.items.last))
        clock.now = fixedNow.addingTimeInterval(61)
        #expect(await pos.pay(.cash) == nil)
        #expect(pos.worker == nil)
        #expect(pos.problem?.problem?.key == "pos-worker-invalid")
        #expect(!pos.cart.isEmpty)
        #expect(t.requests(to: "/v1/pos/sales").isEmpty)
    }

    @Test func aSecondTapDoesNotOpenASecondShift() async throws {
        let t = routes()
        t.setOffline(true)
        let queue = memoryQueue()
        let pos = PosModel(api: makeClient(t), queue: queue, store: MemorySecureStore(), locale: { .he }, now: { fixedNow })
        async let one: Void = pos.clockIn(floatAgorot: 0)
        async let two: Void = pos.clockIn(floatAgorot: 0)
        _ = await (one, two)
        #expect(pos.shiftOpen)
        #expect(await queue.all.count == 1)
    }

    private final class Clock: @unchecked Sendable {
        var now: Date
        init(_ now: Date) { self.now = now }
    }
}

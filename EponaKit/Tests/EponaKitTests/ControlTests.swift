import Foundation
import Testing
@testable import EponaKit

enum ControlSample {
    static let big = "7c000000-0000-4000-8000-0000000000b1"
    static let camp = "7c000000-0000-4000-8000-0000000000b2"
    static let gerbera = "7b000000-0000-4000-8000-0000000000a1"
    static let dana = "7a100000-0000-4000-8000-000000000129"

    static let control = """
    {"day":"2026-10-04","as_of":"2026-10-04T09:30:00Z","forecast_agorot":812000,"recorded_agorot":402000,"held_agorot":4500,
     "sales_count":61,"bunches_left":86,"bunches_supplied":240,"workers_active":17,"workers_total":20,
     "top_stand":{"branch_id":"\(camp)","name":"מחנה 80","sales_agorot":91000},
     "discounts_agorot":3500,"discounts_count":2,
     "till":{"cash_agorot":250000,"bit_agorot":90000,"paybox_agorot":40000,"card_agorot":0,"other_agorot":0,"cash_expected_agorot":246000,"held_agorot":4500,"held_count":1},
     "stands":[
      {"branch_id":"\(camp)","name":"מחנה 80","left":20,"supplied":34,"status":"good","workers":["יוסי"],"open_now":true,"sales_agorot":91000},
      {"branch_id":"\(big)","name":"BIG","left":1,"supplied":34,"status":"urgent","workers":["דנה"],"open_now":true,"sales_agorot":80000},
      {"branch_id":"7c000000-0000-4000-8000-0000000000b3","name":"גן שמואל","left":0,"supplied":0,"status":"none","workers":[],"open_now":false,"sales_agorot":0}],
     "actions":[
      {"kind":"proof","key":"proof:1","facts":{"proof_id":"7f500000-0000-4000-8000-000000000001","status":"flagged","method":"bit","amount_agorot":4500,"branch":"BIG","worker":"דנה","worker_number":129}},
      {"kind":"transfer","key":"transfer:big:gerbera","facts":{"branch_id":"\(big)","branch":"BIG","from_branch_id":"\(camp)","from_branch":"מחנה 80","product_id":"\(gerbera)","product":"גרברות","product_en":"Gerberas","quantity":3}},
      {"kind":"discount","key":"discount:1","facts":{"discount_id":"7f600000-0000-4000-8000-000000000001","pct":35,"worker":"דנה","worker_number":129,"branch":"BIG"}},
      {"kind":"weird_new_kind","key":"x","facts":{}}],
     "suggestions":[
      {"product_id":"\(gerbera)","product_he":"גרברות","product_en":"Gerberas","photo_url":"/api/v1/files/x/content?exp=1&sig=s",
       "from_branch_id":"\(camp)","from_name":"מחנה 80","to_branch_id":"\(big)","to_name":"BIG","quantity":3,"to_left":1,"from_left":7,"km":4.2,
       "sentence_he":"ב-BIG נשארה יחידה אחת בלבד של גרברות. במחנה 80 יש 7. מומלץ להעביר 3 ממחנה 80 ל-BIG.",
       "sentence_en":"BIG has only one Gerberas left. מחנה 80 has 7. Move 3 from מחנה 80 to BIG."}],
     "pending_transfers":[],
     "thresholds":{"green_pct":40,"red_pct":15,"red_units":3,"unit_he":"זרים","unit_en":"bunches"},
     "scoped":false}
    """

    static func transfer(_ status: String) -> String {
        """
        {"id":"7f700000-0000-4000-8000-000000000001","day":"2026-10-04","product_id":"\(gerbera)","product_he":"גרברות","product_en":"Gerberas",
         "photo_url":null,"from_branch_id":"\(camp)","from_name":"מחנה 80","to_branch_id":"\(big)","to_name":"BIG","quantity":3,
         "status":"\(status)","source":"suggestion","sentence_he":null,"sentence_en":null,"created_at":"2026-10-04T09:31:00Z","expires_at":"2026-10-04T11:31:00Z","decided_at":null}
        """
    }

    static func receipt(confirmed: Bool, incoming: Bool) -> String {
        """
        {"station_id":"7f200000-0000-4000-8000-000000000001","branch_id":"\(big)","branch_name":"BIG","opened_at":"2026-10-04T05:00:00Z",
         "confirmed_at":\(confirmed ? "\"2026-10-04T05:10:00Z\"" : "null"),
         "lines":[{"product_id":"\(gerbera)","name_he":"גרברות","name_en":"Gerberas","photo_url":null,"quantity":34}],"total":34,
         "unconfirmed":\(confirmed ? "[]" : "[{\"product_id\":\"\(gerbera)\",\"name_he\":\"גרברות\",\"name_en\":\"Gerberas\",\"photo_url\":null,\"quantity\":34}]"),
         "unconfirmed_total":\(confirmed ? 0 : 34),
         "incoming":[\(incoming ? transfer("pending") : "")],"unit_he":"זרים","unit_en":"bunches"}
        """
    }

    static let employees = """
    {"day":"2026-10-04","thresholds":{"green_pct":40,"red_pct":15,"red_units":3},
     "rows":[
      {"worker_id":"7a100000-0000-4000-8000-000000000101","name":"יוסי","number":101,"photo_url":null,"branch_id":"\(camp)","branch_name":"מחנה 80","station_id":"7f200000-0000-4000-8000-000000000101","left":20,"supplied":34,"status":"good","on_shift":true,"closed":false,"confirmed":true},
      {"worker_id":"7a100000-0000-4000-8000-000000000102","name":"רון","number":102,"photo_url":null,"branch_id":"\(camp)","branch_name":"מחנה 80","station_id":"7f200000-0000-4000-8000-000000000102","left":0,"supplied":30,"status":"urgent","on_shift":false,"closed":true,"confirmed":true},
      {"worker_id":"\(dana)","name":"דנה","number":129,"photo_url":"/api/v1/files/d/content?exp=1&sig=s","branch_id":"\(big)","branch_name":"BIG","station_id":"7f200000-0000-4000-8000-000000000129","left":4,"supplied":34,"status":"urgent","on_shift":true,"closed":false,"confirmed":false},
      {"worker_id":"7a100000-0000-4000-8000-000000000103","name":"מאיה","number":103,"photo_url":null,"branch_id":"\(big)","branch_name":"BIG","station_id":"7f200000-0000-4000-8000-000000000103","left":12,"supplied":34,"status":"low","on_shift":true,"closed":false,"confirmed":true}],
     "idle":[{"worker_id":"7a100000-0000-4000-8000-000000000104","name":"שי","number":104,"photo_url":null,"branch_ids":["\(big)"]}]}
    """
}

@Suite("Stock status (mirrors stall_ops/logic.py and station-logic.ts)")
struct StockStatusTests {
    @Test func followsTheSpecsThresholdsOnThirtyFourBunches() {
        #expect(StockLevel.status(left: 26, supplied: 34) == .good)
        #expect(StockLevel.status(left: 14, supplied: 34) == .good)
        #expect(StockLevel.status(left: 13, supplied: 34) == .low)
        #expect(StockLevel.status(left: 6, supplied: 34) == .low)
        #expect(StockLevel.status(left: 5, supplied: 34) == .urgent)
        #expect(StockLevel.status(left: 3, supplied: 200) == .urgent)
        #expect(StockLevel.status(left: 0, supplied: 0) == .notHanded)
    }

    @Test func usesTheBusinesssOwnThresholds() {
        let strict = StockThresholds(greenPct: 60, redPct: 25, redUnits: 5)
        #expect(StockLevel.status(left: 21, supplied: 34, thresholds: strict) == .good)
        #expect(StockLevel.status(left: 20, supplied: 34, thresholds: strict) == .low)
        #expect(StockLevel.status(left: 8, supplied: 34, thresholds: strict) == .urgent)
    }

    @Test func sortsRedFirstThenTheFewestLeft() {
        struct Row { let name: String; let left: Int; let status: StockStatus }
        let rows = [
            Row(name: "גן שמואל", left: 26, status: .good),
            Row(name: "BIG", left: 12, status: .low),
            Row(name: "ברניצקי", left: 4, status: .urgent),
            Row(name: "יוסי", left: 3, status: .urgent),
            Row(name: "ריק", left: 0, status: .notHanded),
        ]
        let sorted = StockLevel.byUrgency(rows, status: { $0.status }, left: { $0.left }, name: { $0.name })
        #expect(sorted.map(\.name) == ["יוסי", "ברניצקי", "BIG", "גן שמואל", "ריק"])
    }

    @Test func employeesAreRedFirstAndClosedDaysLast() throws {
        let out = try APICoding.decoder().decode(EmployeesOut.self, from: Data(ControlSample.employees.utf8))
        #expect(StockLevel.employees(out.rows).map(\.name) == ["דנה", "מאיה", "יוסי", "רון"])
        #expect(out.thresholds.unit(locale: "he") == "יחידות")  // no unit word sent
        #expect(out.idle.first?.number == 104)
    }

    @Test func nothingHandedOutIsNeverZeroOfZero() {
        #expect(!StockLevel.showsFraction(left: 0, supplied: 0))
        #expect(StockLevel.showsFraction(left: 0, supplied: 34))
        #expect(StockLevel.showsFraction(left: 3, supplied: 0))
    }

    @Test func headlineMoneyIsWholeShekels() {
        #expect(ControlMoney.whole(246_049) == 246_000)
        #expect(ControlMoney.whole(246_050) == 246_100)
        #expect(ControlMoney.whole(0) == 0)
    }

    @Test func hebrewPlacePrefixes() {
        #expect(Place.name(.at, "BIG", locale: "he") == "ב-BIG")
        #expect(Place.name(.to, "גן שמואל", locale: "he") == "לגן שמואל")
        #expect(Place.name(.from, "מחנה 80", locale: "he") == "ממחנה 80")
        #expect(Place.name(.to, "BIG", locale: "en") == "BIG")
    }

    @Test func dayOpeningAddsUpAndSendsOnlyWhatWasTyped() {
        let ids = (1...7).map { UUID(uuidString: String(format: "7b000000-0000-4000-8000-%012d", $0))! }
        let q: [UUID: Int] = [ids[0]: 10, ids[1]: 8, ids[2]: 5, ids[3]: 5, ids[4]: 3, ids[5]: 3, ids[6]: 0]
        #expect(OpeningStock.total(q) == 34)
        let lines = OpeningStock.lines(q, order: ids.reversed())
        #expect(lines.count == 6)
        #expect(lines.first?.productId == ids[5])
        #expect(lines.map(\.counted).reduce(0, +) == 34)
        #expect(OpeningStock.total([ids[0]: -4]) == 0)
    }

    @Test func workerStockGoesDownToZeroAndSplitsIntoAddsAndCorrections() {
        let a = UUID(uuidString: "7b000000-0000-4000-8000-000000000001")!
        let b = UUID(uuidString: "7b000000-0000-4000-8000-000000000002")!
        let c = UUID(uuidString: "7b000000-0000-4000-8000-000000000003")!
        var q: [UUID: Int] = [:]
        q = WorkerStockChange.set(q, product: a, to: 4, held: 6)
        q = WorkerStockChange.set(q, product: b, to: -9, held: 5)  // never below what they hold
        q = WorkerStockChange.set(q, product: c, to: -1, held: 0)  // nothing held: nothing to take
        #expect(q == [a: 4, b: -5])
        #expect(WorkerStockChange.additionTotal(q) == 4)
        #expect(WorkerStockChange.removalTotal(q) == 5)
        let adds = WorkerStockChange.additionLines(q, order: [a, b, c])
        #expect(adds.map(\.productId) == [a] && adds.map(\.counted) == [4])
        // The − side is sent as the quantity to take back, never a new count.
        let removes = WorkerStockChange.takeBackLines([a: 4, b: -2], order: [a, b])
        #expect(removes == [TakeBackLineIn(productId: b, remove: 2)])
        #expect(WorkerStockChange.takeBackLines([b: -5], order: []).first?.remove == 5)
        #expect(WorkerStockChange.set([a: 4], product: a, to: 0, held: 6).isEmpty)
        #expect(WorkerStockChange.set([:], product: a, to: 20_000, held: 0)[a] == WorkerStockChange.maxAddition)
    }
}

@Suite("The till's three proof checks (mirrors payment-proof/logic.ts)")
struct ProofChecksTests {
    @Test func pendingUntilTheCheckRan() {
        let p = ProofChecks.of(.processing, reasons: [])
        #expect(p == ProofChecks(amount: .pending, duplicate: .pending, approved: .pending))
        #expect(ProofChecks.of(nil, reasons: []).approved == .pending)
        #expect(!p.settled)
    }

    @Test func allPassWhenVerified() {
        #expect(ProofChecks.of(.verified, reasons: ["gps_missing"]) == ProofChecks(amount: .ok, duplicate: .ok, approved: .ok))
    }

    @Test func showWhatFailedWhenFlagged() {
        #expect(ProofChecks.of(.flagged, reasons: ["duplicate_image"]) == ProofChecks(amount: .ok, duplicate: .fail, approved: .fail))
        #expect(ProofChecks.of(.flagged, reasons: ["amount_mismatch"]).amount == .fail)
    }

    @Test func waitForAPersonWhenTheModelCouldntRead() {
        let p = ProofChecks.of(.needsReview, reasons: ["credits_exhausted"])
        #expect(p == ProofChecks(amount: .review, duplicate: .ok, approved: .review))
        #expect(p.settled)
    }
}

@MainActor
@Suite("Control center models")
struct ControlModelTests {
    @Test func homeDecodesAndKeepsTheServersActionOrder() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/stall-ops/control", .json(200, ControlSample.control))
        let model = ControlCenterModel(api: makeClient(t))
        await model.load()
        let c = try #require(model.control)
        #expect(c.actions.map(\.kind) == [.proof, .transfer, .discount, .unknown])
        #expect(c.actions[0].int("amount_agorot") == 4500)
        #expect(c.actions[0].text("worker_number") == "129")
        #expect(model.stands.map(\.name) == ["BIG", "מחנה 80", "גן שמואל"])
        #expect(model.unit(locale: "he") == "זרים")
        #expect(model.unit(locale: "en") == "bunches")
        let s = try #require(c.suggestion(for: c.actions[1]))
        #expect(s.quantity == 3 && s.toName == "BIG")
        #expect(c.suggestion(for: c.actions[0]) == nil)
        #expect(c.till.otherAgorot == 0)
    }

    @Test func approvingASuggestionSendsAPendingTransfer() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/stall-ops/control", .json(200, ControlSample.control))
        t.on("POST", "/v1/stall-ops/transfers", .json(201, ControlSample.transfer("pending")))
        t.on("POST", "/v1/stall-ops/transfers/ignore", .json(204, ""))
        let model = ControlCenterModel(api: makeClient(t))
        await model.load()
        let s = try #require(model.control?.suggestions.first)
        #expect(await model.approve(s, clientUUID: "stx-abcdef12"))
        let body = json(try #require(t.requests(to: "/v1/stall-ops/transfers").first))
        #expect(body["client_uuid"] as? String == "stx-abcdef12")
        #expect(body["done"] as? Bool == false)
        #expect(body["quantity"] as? Int == 3)
        #expect((body["to_branch_id"] as? String)?.lowercased() == ControlSample.big)
        #expect((body["from_branch_id"] as? String)?.lowercased() == ControlSample.camp)
        #expect(model.pendingTransfers.count == 1)
        #expect(model.notice == .transferSent)
        #expect(await model.ignore(s))
        let ignore = json(try #require(t.requests(to: "/v1/stall-ops/transfers/ignore").first))
        #expect((ignore["product_id"] as? String)?.lowercased() == ControlSample.gerbera)
        #expect(ignore["minutes"] == nil)  // the server's two hours
    }

    @Test func doneRecordsTheTransferAsAlreadyMoved() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/stall-ops/control", .json(200, ControlSample.control))
        t.on("POST", "/v1/stall-ops/transfers", .json(201, ControlSample.transfer("accepted")))
        let model = ControlCenterModel(api: makeClient(t))
        await model.load()
        let s = try #require(model.control?.suggestions.first)
        #expect(await model.approve(s, clientUUID: "stx-done0001", done: true))
        let body = json(try #require(t.requests(to: "/v1/stall-ops/transfers").first))
        #expect(body["done"] as? Bool == true)
        #expect(model.notice == .transferDone(s.toName))
        #expect(model.arrivedTransfers.count == 1)
    }

    @Test func aShortStandIsTheServersAnswer() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/stall-ops/control", .json(200, ControlSample.control))
        t.on("POST", "/v1/stall-ops/transfers", problem(409, "transfer-short"))
        let model = ControlCenterModel(api: makeClient(t))
        await model.load()
        let s = try #require(model.control?.suggestions.first)
        #expect(!(await model.approve(s)))
        #expect(model.problem?.problem?.key == "transfer-short")
    }

    @Test func confirmingArrivalCompletesThePendingTransfer() async throws {
        let t = MockTransport()
        let path = "/v1/stall-ops/transfers/7f700000-0000-4000-8000-000000000001/complete"
        t.on("GET", "/v1/stall-ops/control", .json(200, ControlSample.control))
        t.on("GET", "/v1/stall-ops/transfers", .json(200, "[\(ControlSample.transfer("pending"))]"))
        t.on("POST", path, .json(200, ControlSample.transfer("accepted")), problem(409, "transfer-no-station"))
        let model = ControlCenterModel(api: makeClient(t))
        await model.loadTransfers()
        let pending = try #require(model.pendingTransfers.first)
        #expect(await model.complete(pending))
        #expect(t.requests(to: path).count == 1)
        #expect(model.pendingTransfers.isEmpty)
        #expect(model.arrivedTransfers.count == 1)
        #expect(model.notice == .transferArrived("BIG"))
        #expect(!(await model.complete(pending)))
        #expect(model.problem?.problem?.key == "transfer-no-station")
    }

    @Test func workerPhotoSendsAnExplicitNullToRemove() throws {
        let encoded = try APICoding.encoder().encode(WorkerPhotoIn(fileId: nil))
        #expect(String(data: encoded, encoding: .utf8) == #"{"file_id":null}"#)
        let id = UUID()
        let set = try APICoding.encoder().encode(WorkerPhotoIn(fileId: id))
        #expect(String(data: set, encoding: .utf8)?.contains(id.uuidString) == true)
    }

    @Test func dayOpeningIssuesThenAddsForAnOpenedWorker() async throws {
        let t = MockTransport()
        let products = """
        [{"product_id":"\(ControlSample.gerbera)","name_he":"גרברות","name_en":"Gerberas","kind":null,"category":null,"price_agorot":3000,"photo_url":null}]
        """
        t.on("GET", "/v1/stall-ops/control/products", .json(200, products))
        t.on("GET", "/v1/stall-ops/employees", .json(200, ControlSample.employees))
        t.on("GET", "/v1/shop/workers", .json(200, """
        [{"active":true,"branch_ids":["\(ControlSample.big)"],"has_pin":true,"id":"7a100000-0000-4000-8000-000000000104","name":"שי","on_shift":false},
         {"active":true,"branch_ids":[],"has_pin":true,"id":"\(ControlSample.dana)","name":"דנה","on_shift":true}]
        """))
        t.on("GET", "/v1/shop/branches", .json(200, #"[{"id":"\#(ControlSample.big)","name":"BIG","is_default":true,"active":true}]"#))
        t.on("POST", "/v1/stall-ops/stations/issue", .json(201, StallSample.station))
        let model = StockIssueModel(api: makeClient(t))
        await model.load()
        #expect(model.workers.count == 2)
        model.pick(worker: UUID(uuidString: "7a100000-0000-4000-8000-000000000104"))
        #expect(model.stand?.uuidString.lowercased() == ControlSample.big)  // the worker's only stand
        #expect(model.kind == .issued)
        let gerbera = UUID(uuidString: ControlSample.gerbera)!
        model.set(gerbera, 34)
        #expect(model.total == 34 && model.canSubmit)
        #expect(await model.submit(workerName: "שי") != nil)
        let body = json(try #require(t.requests(to: "/v1/stall-ops/stations/issue").first))
        #expect(body["kind"] as? String == "issued")
        #expect((body["lines"] as? [[String: Any]])?.first?["counted"] as? Int == 34)
        #expect(model.done?.total == 34)
        #expect(model.total == 0)
        model.pick(worker: UUID(uuidString: ControlSample.dana))
        #expect(model.kind == .received)  // already has stock today
    }

    @Test func aProductsPackIsSetAndCleared() throws {
        func sent(_ pack: PackLogic.Pack?) throws -> String {
            var patch = ShopProductPatch()
            patch.setPack(pack)
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            return String(decoding: try encoder.encode(patch), as: UTF8.self)
        }
        #expect(try sent(PackLogic.pack(size: 7, unit: "bucket")) == #"{"pack_size":7,"pack_unit":"bucket"}"#)
        #expect(try sent(nil) == #"{"pack_size":null}"#)
        #expect(ShopProductPatch().isEmpty)
    }

    @Test func dayLockPlanReopensWidestFirstAndNamesWhoCan() {
        let now = Date()
        func lock(_ kind: DayLockKind, _ id: String, can: Bool = true, who: [String] = []) -> DayLockOut {
            DayLockOut(canReopen: can, closedAt: now, closedBy: kind, closerName: "דנה",
                       id: UUID(uuidString: id)!, whoCanReopen: who)
        }
        let station = lock(.station, "7d000000-0000-4000-8000-000000000003", can: false, who: ["רונית", "משה"])
        let end = lock(.dayEnd, "7d000000-0000-4000-8000-000000000001", can: false, who: ["אבי", "רונית"])
        let stand = lock(.stand, "7d000000-0000-4000-8000-000000000002")
        #expect(DayLockPlan.steps([station, end, stand, station]).map(\.closedBy) == [.dayEnd, .stand, .station])
        #expect(DayLockPlan.main([station, stand])?.closedBy == .stand)
        #expect(!DayLockPlan.canReopenAll([station, stand]))
        #expect(DayLockPlan.reopeners([end, stand, station]) == ["אבי", "רונית", "משה"])
        #expect(DayLockPlan.canReopenAll([stand]) && DayLockPlan.reopeners([stand]).isEmpty)
    }

    @Test func dayOpeningAfterBusinessCloseStartsFreshWithoutReopening() async throws {
        let t = MockTransport()
        let products = """
        [{"product_id":"\(ControlSample.gerbera)","name_he":"גרברות","name_en":"Gerberas","kind":null,"category":null,"price_agorot":3000,"photo_url":null}]
        """
        let shai = "7a100000-0000-4000-8000-000000000104"
        let ending = "7d000000-0000-4000-8000-000000000001"
        let close = "7d000000-0000-4000-8000-000000000003"
        t.on("GET", "/v1/stall-ops/control/products", .json(200, products))
        t.on("GET", "/v1/stall-ops/employees", .json(200, ControlSample.employees))
        t.on("GET", "/v1/shop/workers", .json(200, """
        [{"active":true,"branch_ids":["\(ControlSample.big)"],"has_pin":true,"id":"\(shai)","name":"שי","on_shift":false}]
        """))
        t.on("GET", "/v1/shop/branches", .json(200, #"[{"id":"\#(ControlSample.big)","name":"BIG","is_default":true,"active":true}]"#))
        t.on("GET", "/v1/stall-ops/day-lock", .json(200, """
        {"day":"2026-10-04","worker_id":"\(shai)","branch_id":"\(ControlSample.big)","closed":true,"can_reopen_all":true,
         "locks":[{"closed_by":"station","id":"\(close)","closed_at":"2026-10-04T18:10:00Z","closer_name":"שי","can_reopen":true,"needs":["ops:manage"],"who_can_reopen":[]},
                  {"closed_by":"day_end","id":"\(ending)","closed_at":"2026-10-04T18:30:00Z","closer_name":"אבי","can_reopen":true,"needs":["ops:manage","finance:read"],"who_can_reopen":[]}]}
        """))
        t.on("POST", "/v1/stall-ops/day-end/\(ending)/reopen", .json(200, "{}"))
        t.on("POST", "/v1/stall-ops/closes/\(close)/reopen", .json(200, "{}"))
        t.on("POST", "/v1/stall-ops/stations/issue", .json(201, StallSample.station))
        let model = StockIssueModel(api: makeClient(t))
        await model.load()
        model.pick(worker: UUID(uuidString: shai))
        await model.loadLock()
        #expect(model.startsNewDay && !model.locked && model.locks.count == 2)
        model.set(UUID(uuidString: ControlSample.gerbera)!, 34)
        #expect(model.canSubmit && !model.canReopenAndSend)
        #expect(await model.submit(workerName: "שי") != nil)
        // Opening a new day leaves both historical closes untouched.
        let paths = t.requests.compactMap { $0.httpMethod == "POST" ? $0.url?.path : nil }
        #expect(paths == ["/api/v1/stall-ops/stations/issue"])
        let issue = json(try #require(t.requests(to: "/v1/stall-ops/stations/issue").first))
        #expect(issue["start_new_day"] as? Bool == true)
        #expect(issue["kind"] as? String == "issued")
        #expect(model.done?.total == 34 && !model.locked)
    }

    @Test func theEmployeeConfirmsAndAcceptsATransfer() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/station/receipt", .json(200, ControlSample.receipt(confirmed: false, incoming: true)))
        t.on("POST", "/v1/station/receipt/confirm", .json(200, ControlSample.receipt(confirmed: true, incoming: true)))
        t.on("POST", "/v1/station/transfers/7f700000-0000-4000-8000-000000000001/accept",
             .json(200, ControlSample.receipt(confirmed: true, incoming: false)))
        let model = StationReceiptModel(api: makeClient(t))
        await model.load()
        let r = try #require(model.receipt)
        #expect(r.awaitingConfirmation && r.total == 34)
        #expect(r.unit(locale: "he") == "זרים")
        #expect(model.hasContent)
        #expect(await model.confirm())
        #expect(model.receipt?.awaitingConfirmation == false)
        let transfer = try #require(model.receipt?.incoming.first)
        #expect(await model.accept(transfer))
        #expect(model.receipt?.incoming.isEmpty == true)
        #expect(model.notice == .accepted)
        let accept = try #require(t.requests(to: "/v1/station/transfers/7f700000-0000-4000-8000-000000000001/accept").first)
        #expect(accept.value(forHTTPHeaderField: "x-epona-csrf") == "1")
    }

    @Test func noReceiptForABusinessWithoutTheControlCenter() async {
        let t = MockTransport()
        let model = StationReceiptModel(api: makeClient(t))
        await model.load()  // 404 from the mock
        #expect(model.receipt == nil && model.problem == nil && !model.hasContent)
    }
}

@Suite("Weather line")
struct WeatherLineTests {
    let day = LocalDate(year: 2026, month: 10, day: 8)
    var days: [WeatherLine.Day] {
        [
            .init(day: day, rainy: false, hot: false, tempMax: 24.4),
            .init(day: day, rainy: true, hot: false, tempMax: 21),
            .init(day: LocalDate(year: 2026, month: 10, day: 9), rainy: false, hot: true, tempMax: 35),
        ]
    }

    @Test func hiddenWithoutProviderOrForecast() {
        #expect(WeatherLine.of(provider: nil, days: days, rain: 0.85, heat: 1.01, on: day) == nil)
        #expect(WeatherLine.of(provider: "demo", days: days, rain: 0.85, heat: 1.01,
                               on: LocalDate(year: 2026, month: 10, day: 20)) == nil)
    }

    @Test func rainFirstWithEffectAndWarmestCity() {
        let line = WeatherLine.of(provider: "demo", days: days, rain: 0.85, heat: 1.01, on: day)
        #expect(line == WeatherLine(kind: .rain, pct: -15, temp: 24))
    }

    @Test func smallEffectDroppedAndFairDay() {
        let hot = WeatherLine.of(provider: "demo", days: days, rain: 0.85, heat: 1.01,
                                 on: LocalDate(year: 2026, month: 10, day: 9))
        #expect(hot == WeatherLine(kind: .heat, pct: nil, temp: 35))
        let fair = WeatherLine.of(provider: "demo", days: [.init(day: day, rainy: false, hot: false, tempMax: nil)],
                                  rain: 0.85, heat: nil, on: day)
        #expect(fair == WeatherLine(kind: .fair, pct: nil, temp: nil))
    }
}

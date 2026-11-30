import Foundation
import Testing
@testable import EponaKit

/// Shifts ("משמרות"): the pure helpers (mirroring `components/shifts/shift-logic.test.ts`) and
/// the screens' models against a canned API.
@MainActor
struct ShiftTests {
    static let stand = "7c000000-0000-4000-8000-000000000001"
    static let other = "7c000000-0000-4000-8000-000000000002"
    static let dana = "8a000000-0000-4000-8000-000000000001"
    static let yossi = "8a000000-0000-4000-8000-000000000002"

    static func shift(id: String, day: String = "2026-10-05", start: Int = 480, end: Int = 840,
                      worker: String? = dana, confirmed: Bool = false, swap: String = "null",
                      status: String = "scheduled") -> String {
        """
        {"id":"\(id)","branch_id":"\(stand)","branch_name":"הדוכן בשוק","worker_id":\(worker.map { "\"\($0)\"" } ?? "null"),
         "worker_name":\(worker == nil ? "null" : "\"דנה\""),"day":"\(day)","start_minute":\(start),"end_minute":\(end),
         "note":null,"status":"\(status)","confirmed_at":\(confirmed ? "\"2026-10-04T06:30:00Z\"" : "null"),"swap":\(swap)}
        """
    }

    static func swapOut(id: String, status: String, to: String? = nil, shift: String) -> String {
        """
        {"id":"\(id)","status":"\(status)","shift":\(shift),"from_worker_name":"דנה",
         "to_worker_name":\(to.map { "\"\($0)\"" } ?? "null"),"note":null,
         "created_at":"2026-10-04T06:00:00Z","claimed_at":null}
        """
    }

    static func board(shifts: [String], pending: [String] = [], canManage: Bool = true) -> String {
        """
        {"shifts":[\(shifts.joined(separator: ","))],"pending":[\(pending.joined(separator: ","))],
         "workers":[{"id":"\(dana)","name":"דנה","branch_ids":["\(stand)"]},
                    {"id":"\(yossi)","name":"יוסי","branch_ids":["\(other)"]},
                    {"id":"8a000000-0000-4000-8000-000000000003","name":"רונית","branch_ids":[]}],
         "branches":[{"id":"\(stand)","name":"הדוכן בשוק"},{"id":"\(other)","name":"הדוכן בתחנה"}],
         "settings":{"swap_needs_approval":true},"can_manage":\(canManage)}
        """
    }

    private func decode<T: Decodable>(_ type: T.Type, _ text: String) throws -> T {
        try APICoding.decoder().decode(T.self, from: Data(text.utf8))
    }

    // MARK: pure helpers

    @Test func timesReadAndWrite() {
        #expect(ShiftLogic.hhmm(480) == "08:00")
        #expect(ShiftLogic.hhmm(1440) == "24:00")
        #expect(ShiftLogic.hhmm(-5) == "00:00")
        #expect(ShiftLogic.minuteOf("08:30") == 510)
        #expect(ShiftLogic.minuteOf("8:05") == 485)
        #expect(ShiftLogic.minuteOf("24:00") == 1440)
        #expect(ShiftLogic.minuteOf("24:30") == nil)
        #expect(ShiftLogic.minuteOf("12:60") == nil)
        #expect(ShiftLogic.minuteOf("noon") == nil)
        #expect(ShiftLogic.hours(480, 840) == 6)
        #expect(ShiftLogic.hours(480, 870) == 6.5)
        #expect(ShiftLogic.span(480, 840) == Bidi.ltr("08:00–14:00"))
    }

    @Test func validityAndTheEndOfTheDay() {
        #expect(ShiftLogic.isValid(start: 480, end: 840))
        #expect(!ShiftLogic.isValid(start: 840, end: 480))
        #expect(!ShiftLogic.isValid(start: 480, end: 480))
        #expect(!ShiftLogic.isValid(start: nil, end: 480))
        #expect(ShiftLogic.isValid(start: 1200, end: 1440))
        #expect(ShiftLogic.endMinute(picked: 0) == 1440)
        #expect(ShiftLogic.endMinute(picked: 600) == 600)
        for m in [0, 480, 510, 1439] {
            #expect(ShiftLogic.minute(of: ShiftLogic.pickerDate(minute: m)) == m)
        }
    }

    @Test func weeksStartOnSunday() {
        let wednesday = LocalDate(year: 2026, month: 10, day: 7)
        let sunday = LocalDate(year: 2026, month: 10, day: 4)
        #expect(ShiftLogic.weekStart(wednesday) == sunday)
        #expect(ShiftLogic.weekStart(sunday) == sunday)
        #expect(ShiftLogic.defaultDay(weekStart: sunday, today: wednesday) == wednesday)
        let next = LocalDate(year: 2026, month: 10, day: 11)
        #expect(ShiftLogic.defaultDay(weekStart: next, today: wednesday) == next)
    }

    @Test func theWeekByDayWithoutCancelledShifts() throws {
        let shifts = try [
            Self.shift(id: "9a000000-0000-4000-8000-000000000001", day: "2026-10-06"),
            Self.shift(id: "9a000000-0000-4000-8000-000000000002", day: "2026-10-05", start: 600, end: 900),
            Self.shift(id: "9a000000-0000-4000-8000-000000000003", day: "2026-10-05", status: "cancelled"),
            Self.shift(id: "9a000000-0000-4000-8000-000000000004", day: "2026-10-05", start: 900, end: 1200),
        ].map { try decode(StaffShiftOut.self, $0) }
        let days = ShiftLogic.byDay(ShiftLogic.live(shifts))
        #expect(days.map(\.day.description) == ["2026-10-05", "2026-10-06"])
        #expect(days[0].shifts.map(\.startMinute) == [600, 900])
    }

    @Test func boardBadges() throws {
        let claimed = #"{"id":"9b000000-0000-4000-8000-000000000001","status":"claimed","from_worker_name":"דנה","to_worker_name":"יוסי","note":null}"#
        let open = #"{"id":"9b000000-0000-4000-8000-000000000002","status":"open","from_worker_name":null,"to_worker_name":null,"note":null}"#
        let id = "9a000000-0000-4000-8000-000000000001"
        do {
            let s = try decode(StaffShiftOut.self, Self.shift(id: id, swap: claimed))
            #expect(ShiftLogic.boardStatus(s) == .claimed("יוסי"))
        }
        do {
            let s = try decode(StaffShiftOut.self, Self.shift(id: id, swap: open))
            #expect(ShiftLogic.boardStatus(s) == .offered)
        }
        do {
            let s = try decode(StaffShiftOut.self, Self.shift(id: id, worker: nil, swap: open))
            #expect(ShiftLogic.boardStatus(s) == .open)
        }
        do {
            let s = try decode(StaffShiftOut.self, Self.shift(id: id, confirmed: true))
            #expect(ShiftLogic.boardStatus(s) == .confirmed)
        }
        do {
            let s = try decode(StaffShiftOut.self, Self.shift(id: id))
            #expect(ShiftLogic.boardStatus(s) == .waiting)
        }
        #expect(ShiftLogic.tone(ShiftLogic.BoardStatus.claimed("x")) == .warning)
        #expect(ShiftLogic.tone(ShiftLogic.BoardStatus.confirmed) == .success)
    }

    @Test func theEmployeesActions() throws {
        let id = "9a000000-0000-4000-8000-000000000001"
        let open = #"{"id":"9b000000-0000-4000-8000-000000000002","status":"open","from_worker_name":"דנה","to_worker_name":null,"note":null}"#
        let fresh = try decode(StaffShiftOut.self, Self.shift(id: id))
        #expect(ShiftLogic.mineStatus(fresh) == .toConfirm)
        #expect(ShiftLogic.canConfirm(fresh) && ShiftLogic.canOffer(fresh) && !ShiftLogic.canWithdraw(fresh))
        let offered = try decode(StaffShiftOut.self, Self.shift(id: id, confirmed: true, swap: open))
        #expect(ShiftLogic.mineStatus(offered) == .onMarket)
        #expect(!ShiftLogic.canConfirm(offered) && !ShiftLogic.canOffer(offered) && ShiftLogic.canWithdraw(offered))
        let confirmed = try decode(StaffShiftOut.self, Self.shift(id: id, confirmed: true))
        #expect(ShiftLogic.mineStatus(confirmed) == .confirmed)
        #expect(!ShiftLogic.canConfirm(confirmed) && ShiftLogic.canOffer(confirmed))
    }

    @Test func mySwapsShowOnlyTakenOnes() throws {
        let s = Self.shift(id: "9a000000-0000-4000-8000-000000000001")
        let swaps = try [
            Self.swapOut(id: "9b000000-0000-4000-8000-000000000001", status: "open", shift: s),
            Self.swapOut(id: "9b000000-0000-4000-8000-000000000002", status: "claimed", to: "יוסי", shift: s),
            Self.swapOut(id: "9b000000-0000-4000-8000-000000000003", status: "approved", to: "יוסי", shift: s),
            Self.swapOut(id: "9b000000-0000-4000-8000-000000000004", status: "withdrawn", shift: s),
        ].map { try decode(ShiftSwapOut.self, $0) }
        #expect(ShiftLogic.decidedSwaps(swaps).map(\.status) == [.claimed, .approved])
        #expect(ShiftLogic.tone(ShiftSwapStatus.rejected) == .danger)
        #expect(ShiftLogic.tone(ShiftSwapStatus.claimed) == .warning)
    }

    @Test func unknownStatusesStillDecode() throws {
        let text = Self.shift(id: "9a000000-0000-4000-8000-000000000001", status: "archived")
        let decoded = try decode(StaffShiftOut.self, text)
        #expect(decoded.status == .unknown)
    }

    // MARK: the managers' board

    @Test func theBoardLoadsTheWeekAndMoves() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/stall-ops/shifts", .json(200, Self.board(shifts: [Self.shift(id: "9a000000-0000-4000-8000-000000000001")])))
        let model = ShiftBoardModel(api: makeClient(t), today: LocalDate(year: 2026, month: 10, day: 7))
        await model.load()
        #expect(model.weekStart == LocalDate(year: 2026, month: 10, day: 4))
        #expect(model.days.count == 1)
        let first = try #require(t.requests(to: "/v1/stall-ops/shifts").first?.url?.query)
        #expect(first.contains("start=2026-10-04") && first.contains("end=2026-10-10"))
        await model.moveWeek(1)
        let next = try #require(t.requests(to: "/v1/stall-ops/shifts").last?.url?.query)
        #expect(next.contains("start=2026-10-11") && next.contains("end=2026-10-17"))
        #expect(model.newShiftDay == LocalDate(year: 2026, month: 10, day: 11))
    }

    @Test func aFailedDecisionStaysOnScreenAfterTheReload() async throws {
        let s = Self.shift(id: "9a000000-0000-4000-8000-000000000001")
        let pending = Self.swapOut(id: "9b000000-0000-4000-8000-000000000001", status: "claimed", to: "יוסי", shift: s)
        let t = MockTransport()
        t.on("GET", "/v1/stall-ops/shifts", .json(200, Self.board(shifts: [s], pending: [pending])))
        t.on("POST", "/v1/stall-ops/shifts/swaps/9b000000-0000-4000-8000-000000000001/decide", problem(409, "shift-overlap"))
        let model = ShiftBoardModel(api: makeClient(t))
        await model.load()
        let swap = try #require(model.data?.pending.first)
        await model.decide(swap, approve: true)
        #expect(model.problem?.problem?.key == "shift-overlap")
        #expect(model.notice == nil)
        let decided = try #require(t.requests(to: "/v1/stall-ops/shifts/swaps/9b000000-0000-4000-8000-000000000001/decide").first)
        #expect(json(decided)["approve"] as? Bool == true)
        #expect(t.requests(to: "/v1/stall-ops/shifts").count == 2)
    }

    @Test func approvalSettingIsSent() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/stall-ops/shifts", .json(200, Self.board(shifts: [])))
        t.on("PUT", "/v1/stall-ops/shifts/settings/approval", .json(200, #"{"swap_needs_approval":false}"#))
        let model = ShiftBoardModel(api: makeClient(t))
        await model.setApproval(false)
        let body = json(try #require(t.requests(to: "/v1/stall-ops/shifts/settings/approval").first))
        #expect(body["swap_needs_approval"] as? Bool == false)
        #expect(model.problem == nil)
    }

    // MARK: the add / edit sheet

    @Test func aNewShiftKeepsItsKeyAcrossRetries() async throws {
        let t = MockTransport()
        let boardOut = try decode(ShiftsOut.self, Self.board(shifts: []))
        let model = ShiftEditorModel(api: makeClient(t), board: boardOut, shift: nil,
                                     defaultDay: LocalDate(year: 2026, month: 10, day: 7))
        #expect(model.branch?.uuidString.lowercased() == Self.stand)
        #expect(model.workers.map(\.name) == ["דנה", "רונית"])
        model.worker = UUID(uuidString: Self.dana)
        model.note = "  פתיחה  "
        t.setOffline(true)
        let r1 = await model.save()
        #expect(r1 == false)
        #expect(model.problem == .network)
        t.setOffline(false)
        t.on("POST", "/v1/stall-ops/shifts", .json(201, Self.shift(id: "9a000000-0000-4000-8000-000000000009", day: "2026-10-07")))
        let r2 = await model.save()
        #expect(r2)
        let sent = t.requests(to: "/v1/stall-ops/shifts").map { json($0) }
        #expect(sent.count == 2)
        let key = try #require(sent[0]["client_uuid"] as? String)
        #expect(ClientUUID.isValid(key))
        #expect(sent[1]["client_uuid"] as? String == key)
        #expect(sent[1]["day"] as? String == "2026-10-07")
        #expect(sent[1]["start_minute"] as? Int == 480 && sent[1]["end_minute"] as? Int == 840)
        #expect(sent[1]["note"] as? String == "פתיחה")
        #expect((sent[1]["worker_id"] as? String)?.lowercased() == Self.dana)
    }

    @Test func aStandChangeDropsAWorkerFromAnotherStand() throws {
        let boardOut = try decode(ShiftsOut.self, Self.board(shifts: []))
        let model = ShiftEditorModel(api: makeClient(MockTransport()), board: boardOut, shift: nil,
                                     defaultDay: LocalDate(year: 2026, month: 10, day: 7))
        model.worker = UUID(uuidString: Self.dana)
        model.branch = UUID(uuidString: Self.other)
        model.branchChanged()
        #expect(model.worker == nil)
        #expect(model.workers.map(\.name) == ["יוסי", "רונית"])
    }

    @Test func editingSendsNoKeyAndCancellingAsksFirst() async throws {
        let id = "9a000000-0000-4000-8000-000000000001"
        let t = MockTransport()
        t.on("PUT", "/v1/stall-ops/shifts/\(id)", .json(200, Self.shift(id: id, worker: nil)))
        t.on("DELETE", "/v1/stall-ops/shifts/\(id)", .json(204, ""))
        let boardOut = try decode(ShiftsOut.self, Self.board(shifts: [Self.shift(id: id)]))
        let existing = try #require(boardOut.shifts.first)
        let model = ShiftEditorModel(api: makeClient(t), board: boardOut, shift: existing,
                                     defaultDay: LocalDate(year: 2026, month: 10, day: 4))
        #expect(model.day == LocalDate(year: 2026, month: 10, day: 5))
        model.worker = nil
        let r3 = await model.save()
        #expect(r3)
        let body = json(try #require(t.requests(to: "/v1/stall-ops/shifts/\(id)").first))
        #expect(body["client_uuid"] == nil && body["worker_id"] == nil)
        let r4 = await model.cancel()
        #expect(r4 == false)
        #expect(model.sure)
        #expect(t.requests(to: "/v1/stall-ops/shifts/\(id)").count == 1)
        let r5 = await model.cancel()
        #expect(r5)
        #expect(t.requests(to: "/v1/stall-ops/shifts/\(id)").last?.httpMethod == "DELETE")
    }

    @Test func theTimesMustMakeAShift() throws {
        let boardOut = try decode(ShiftsOut.self, Self.board(shifts: []))
        let model = ShiftEditorModel(api: makeClient(MockTransport()), board: boardOut, shift: nil,
                                     defaultDay: LocalDate(year: 2026, month: 10, day: 7))
        #expect(model.valid)
        model.end = model.start
        #expect(!model.valid)
    }

    // MARK: the employee

    static func station(needsApproval: Bool) -> String {
        let mine = shift(id: "9a000000-0000-4000-8000-000000000001")
        let market = swapOut(id: "9b000000-0000-4000-8000-000000000005", status: "open",
                             shift: shift(id: "9a000000-0000-4000-8000-000000000002", worker: Self.yossi))
        return """
        {"mine":[\(mine)],"market":[\(market)],"my_swaps":[],"swap_needs_approval":\(needsApproval)}
        """
    }

    @Test func confirmingAndTakingAShift() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/station/shifts", .json(200, Self.station(needsApproval: true)))
        t.on("POST", "/v1/station/shifts/9a000000-0000-4000-8000-000000000001/confirm",
             .json(200, Self.shift(id: "9a000000-0000-4000-8000-000000000001", confirmed: true)))
        let market = Self.shift(id: "9a000000-0000-4000-8000-000000000002", worker: Self.yossi)
        t.on("POST", "/v1/station/shifts/swaps/9b000000-0000-4000-8000-000000000005/claim",
             .json(200, Self.swapOut(id: "9b000000-0000-4000-8000-000000000005", status: "claimed", to: "דנה", shift: market)))
        let model = MyShiftsModel(api: makeClient(t))
        await model.load()
        let mine = try #require(model.data?.mine.first)
        await model.confirm(mine)
        #expect(model.notice == .confirmed)
        let swap = try #require(model.data?.market.first)
        await model.claim(swap)
        #expect(model.notice == .takenPending)
        #expect(model.problem == nil)
        #expect(t.requests(to: "/v1/station/shifts").count == 3)
    }

    @Test func takingWithoutApprovalIsYoursAtOnce() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/station/shifts", .json(200, Self.station(needsApproval: false)))
        let market = Self.shift(id: "9a000000-0000-4000-8000-000000000002", worker: Self.yossi)
        t.on("POST", "/v1/station/shifts/swaps/9b000000-0000-4000-8000-000000000005/claim",
             .json(200, Self.swapOut(id: "9b000000-0000-4000-8000-000000000005", status: "approved", to: "דנה", shift: market)))
        let model = MyShiftsModel(api: makeClient(t))
        await model.load()
        await model.claim(try #require(model.data?.market.first))
        #expect(model.notice == .taken)
    }

    @Test func aTakenShiftShowsItsProblem() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/station/shifts", .json(200, Self.station(needsApproval: true)))
        t.on("POST", "/v1/station/shifts/swaps/9b000000-0000-4000-8000-000000000005/claim", problem(409, "swap-taken"))
        let model = MyShiftsModel(api: makeClient(t))
        await model.load()
        await model.claim(try #require(model.data?.market.first))
        #expect(model.problem?.problem?.key == "swap-taken")
        #expect(model.notice == nil)
        #expect(model.busy == nil)
    }

    @Test func offeringSendsTheTrimmedNote() async throws {
        let id = "9a000000-0000-4000-8000-000000000001"
        let t = MockTransport()
        let s = Self.shift(id: id)
        t.on("POST", "/v1/station/shifts/\(id)/offer",
             .json(201, Self.swapOut(id: "9b000000-0000-4000-8000-000000000001", status: "open", shift: s)))
        let model = ShiftOfferModel(api: makeClient(t), shift: try decode(StaffShiftOut.self, s))
        model.note = "   "
        let r6 = await model.offer()
        #expect(r6)
        let firstOffer = try #require(t.requests(to: "/v1/station/shifts/\(id)/offer").first)
        #expect(json(firstOffer)["note"] == nil)
        model.note = " חתונה "
        let r7 = await model.offer()
        #expect(r7)
        let lastOffer = try #require(t.requests(to: "/v1/station/shifts/\(id)/offer").last)
        #expect(json(lastOffer)["note"] as? String == "חתונה")
    }
}

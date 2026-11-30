import CryptoKit
import Foundation
import Testing
@testable import EponaKit

/// The profit calculator's extras, "החלף עובד", the till PIN and own sign-in, best sellers and
/// the till's gift card (mirrors `ProfitCalculator.tsx`, `ProfitAssistant.tsx`,
/// `EmployeeDetail.tsx`, `EmployeeLogin.tsx`, `OpsRankings.tsx`, `GiftCardField.tsx`).
@MainActor
@Suite("Web parity: profit extras, workers, best sellers, gift card")
struct ParityTests {
    static let today = LocalDate(year: 2026, month: 10, day: 4)
    static let rose = "00000000-0000-0000-0000-00000000000b"

    static let assistant = """
    {"can_answer": true, "products_total": 4, "products_with_cost": 1, "wage_set": false, "expenses_today": 0,
     "questions": [
       {"key": "cost:\(rose)", "kind": "product_cost", "product_id": "\(rose)", "name_he": "ורד", "name_en": "Rose",
        "price_agorot": 1500, "sold_units": 12,
        "options": [{"amount_agorot": 600, "basis": "similar", "pct": 40}, {"amount_agorot": 450, "basis": "margin", "pct": 30}]},
       {"key": "wage", "kind": "daily_wage", "amounts": [35000]},
       {"key": "expense", "kind": "expense", "labels": ["rent", "fuel", "packaging"]}]}
    """

    // MARK: pure

    @Test func entryFormNeedsADescriptionAndAnAmount() {
        #expect(ProfitExtrasLogic.entryBody(kind: .wage, label: " ", amount: "350", day: nil, branch: nil) == nil)
        #expect(ProfitExtrasLogic.entryBody(kind: .wage, label: "דנה", amount: "0", day: nil, branch: nil) == nil)
        #expect(ProfitExtrasLogic.entryBody(kind: .wage, label: "דנה", amount: "abc", day: nil, branch: nil) == nil)
        let body = ProfitExtrasLogic.entryBody(kind: .expense, label: "  הובלה ", amount: "120.50", day: Self.today, branch: nil)
        #expect(body == ProfitEntryIn(kind: .expense, label: "הובלה", amountAgorot: 12050, day: Self.today, branchId: nil))
        #expect(ProfitExtrasLogic.amountInvalid("12x"))
        #expect(!ProfitExtrasLogic.amountInvalid(""))
    }

    @Test func assistantOrderProgressAndAnswers() throws {
        let a = try APICoding.decoder().decode(ProfitAssistantOut.self, from: Data(Self.assistant.utf8))
        #expect(ProfitExtrasLogic.progress(a) == 0.25)
        #expect(ProfitExtrasLogic.open(a, skipped: ["cost:\(Self.rose)"]).map(\.key) == ["wage", "expense"])
        let expense = try #require(a.questions.last)
        #expect(ProfitExtrasLogic.expenseLabels(expense) == ["rent", "fuel", "packaging", "other"])
        // A cost goes on the price list (cost only), the wage without per-worker changes.
        guard case .cost(let list)? = ProfitExtrasLogic.answer(a.questions[0], agorot: 600, expenseLabel: "", today: Self.today)
        else { Issue.record("no cost"); return }
        #expect(list.items.first?.costAgorot == 600 && list.items.first?.priceAgorot == nil && list.items.first?.clearCost == false)
        guard case .wage(let wages)? = ProfitExtrasLogic.answer(a.questions[1], agorot: 35000, expenseLabel: "", today: Self.today)
        else { Issue.record("no wage"); return }
        #expect(wages.dailyWageAgorot == 35000 && wages.workers == [])
        guard case .expense(let entry)? = ProfitExtrasLogic.answer(expense, agorot: 15000, expenseLabel: "דמי דוכן", today: Self.today)
        else { Issue.record("no expense"); return }
        #expect(entry.day == Self.today && entry.kind == .expense && entry.label == "דמי דוכן")
        #expect(ProfitExtrasLogic.answer(expense, agorot: 0, expenseLabel: "x", today: Self.today) == nil)
    }

    @Test func readProposalsKeepOnlyTheTickedOnes() throws {
        let read = try APICoding.decoder().decode(ProfitAssistantReadOut.self, from: Data("""
        {"costs": [{"product_id": "\(Self.rose)", "name_he": "ורד", "name_en": "Rose", "cost_agorot": 250, "price_agorot": 1500}],
         "daily_wage_agorot": 35000, "expenses": [{"label": "דמי דוכן", "amount_agorot": 15000}, {"label": "דלק", "amount_agorot": 4000}],
         "unmatched": ["זר כלה"]}
        """.utf8))
        #expect(ProfitExtrasLogic.answers(read, off: [], today: Self.today).count == 4)
        let some = ProfitExtrasLogic.answers(read, off: [ProfitExtrasLogic.wageKey, ProfitExtrasLogic.expenseKey(1)], today: Self.today)
        #expect(some.count == 2)
        let empty = try APICoding.decoder().decode(ProfitAssistantReadOut.self, from: Data(
            #"{"costs": [], "daily_wage_agorot": null, "expenses": [], "unmatched": []}"#.utf8))
        #expect(empty.isEmpty)
    }

    @Test func giftCodesPinsAndCandidates() throws {
        #expect(GiftCardCode.format("abcd2345efgh6789zzzz") == "ABCD-2345-EFGH-6789")
        #expect(GiftCardCode.format("ab-c") == "ABC")
        #expect(GiftCardCode.plausible("ABCD-2345-EFGH-6789"))
        #expect(!GiftCardCode.plausible("ABCD-2345-EFGH-678"))
        #expect(!GiftCardCode.plausible("ABCD-2345-EFGH-6781"))  // 1 isn't in the alphabet
        #expect(!GiftCardCode.plausible("OBCD-2345-EFGH-6789"))
        #expect(GiftCardCode.covers(balance: 5000, total: 3000) == 3000)
        #expect(GiftCardCode.covers(balance: 1000, total: 3000) == 1000)
        #expect(WorkerPin.clean("12a3-456789") == "123456")
        #expect(WorkerPin.ready("1234") && !WorkerPin.ready("123"))

        let list = try APICoding.decoder().decode(EmployeesOut.self, from: Data(ControlSample.employees.utf8))
        let leaving = try #require(UUID(uuidString: ControlSample.dana))
        let people = ReplaceWorkerLogic.candidates(list, leaving: leaving)
        #expect(people.map(\.name) == ["יוסי", "רון", "מאיה", "שי"])
    }

    // MARK: models against a canned API

    @Test func currentCalculationResetAndHistory() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/stall-ops/profit", .json(200, ProfitTests.body))
        t.on("POST", "/v1/stall-ops/profit/reset", .json(200, """
        [{"id": "7e000000-0000-4000-8000-000000000001", "reset_at": "2026-10-04T06:30:00", "started_at": null, "summary": null}]
        """))
        let model = ProfitModel(api: makeClient(t), now: { fixedNow })
        await model.load()
        let first = try #require(t.requests(to: "/v1/stall-ops/profit").last?.url)
        let items = URLComponents(url: first, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(items.first { $0.name == "current" }?.value == "true")
        #expect(!items.contains { $0.name == "start" })
        model.period = .week
        #expect(await model.reset())
        #expect(model.period == .current && model.resetDone)
        #expect(model.history.count == 1)
    }

    @Test func entriesAddEditRemove() async throws {
        let t = MockTransport()
        let entry = """
        {"id": "7e000000-0000-4000-8000-000000000002", "kind": "wage", "label": "דנה", "amount_agorot": 35000,
         "day": "2026-10-04", "branch_id": null, "created_at": "2026-10-04T06:30:00"}
        """
        t.on("GET", "/v1/stall-ops/profit/entries", .json(200, "[]"))
        t.on("POST", "/v1/stall-ops/profit/entries", .json(201, entry))
        t.on("PUT", "/v1/stall-ops/profit/entries/7e000000-0000-4000-8000-000000000002", .json(200, entry))
        t.on("DELETE", "/v1/stall-ops/profit/entries/7e000000-0000-4000-8000-000000000002", .json(204, ""))
        let model = ProfitEntriesModel(api: makeClient(t))
        await model.load(start: Self.today, end: Self.today)
        #expect(model.loaded && model.entries.isEmpty)
        let body = try #require(ProfitExtrasLogic.entryBody(kind: .wage, label: "דנה", amount: "350", day: Self.today, branch: nil))
        #expect(await model.save(body, editing: nil))
        #expect(model.entries.count == 1 && model.notice == .saved)
        let sent = json(try #require(t.requests(to: "/v1/stall-ops/profit/entries").last))
        #expect(sent["kind"] as? String == "wage" && sent["amount_agorot"] as? Int == 35000 && sent["day"] as? String == "2026-10-04")
        let id = try #require(model.entries.first?.id)
        #expect(await model.save(body, editing: id))
        #expect(model.entries.count == 1)
        #expect(await model.delete(id))
        #expect(model.entries.isEmpty && model.notice == .removed)
    }

    @Test func assistantAnswersThroughTheCalculatorAndOutOfCreditsIsANote() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/stall-ops/profit/assistant", .json(200, Self.assistant))
        t.on("PUT", "/v1/stall-ops/profit/price-list", .json(200, #"{"can_set_prices": true, "daily_wage_agorot": 0, "products": [], "workers": []}"#))
        t.on("POST", "/v1/stall-ops/profit/assistant/read", problem(402, "credits-exhausted"))
        let model = ProfitAssistantModel(api: makeClient(t), now: { fixedNow })
        await model.load()
        #expect(model.visible && !model.ready)
        let q = try #require(model.current)
        #expect(await model.answer(q, agorot: 600, expenseLabel: ""))
        #expect(model.saved == 1)
        let sent = json(try #require(t.requests(to: "/v1/stall-ops/profit/price-list").first))
        let item = (sent["items"] as? [[String: Any]])?.first
        #expect(item?["cost_agorot"] as? Int == 600 && item?["price_agorot"] == nil)
        model.skipped.insert(q.key)
        #expect(model.current?.key == "wage")
        model.text = "ורד עולה לי 2.5"
        await model.readText()
        #expect(model.problem?.problem?.key == "credits-exhausted")
        #expect(model.read == nil)
    }

    @Test func replaceAsksToCloseTheShiftThenReplaces() async throws {
        let t = MockTransport()
        let branch = try #require(UUID(uuidString: ControlSample.big))
        let leaving = try #require(UUID(uuidString: ControlSample.dana))
        t.on("GET", "/v1/stall-ops/employees", .json(200, ControlSample.employees))
        t.on("POST", "/v1/stall-ops/stands/\(ControlSample.big)/replace-worker", problem(409, "worker-on-shift"), .json(200, """
        {"branch_id": "\(ControlSample.big)", "from_worker_id": "\(ControlSample.dana)", "to_worker_id": "7a100000-0000-4000-8000-000000000104",
         "moved": [{"product_id": "\(Self.rose)", "quantity": 4}], "stand_by_product": {"\(Self.rose)": 16},
         "stand_left_before": 16, "stand_left_after": 16}
        """))
        let model = ReplaceWorkerModel(api: makeClient(t), leaving: leaving, branch: branch)
        await model.load()
        model.picked = model.candidates.last?.id
        #expect(!(await model.save()))
        #expect(model.onShift && !model.canSave)
        model.closeShift = true
        #expect(await model.save())
        #expect(model.done?.name == "שי" && model.done?.left == 16)
        let bodies = t.requests(to: "/v1/stall-ops/stands/\(ControlSample.big)/replace-worker").map(json)
        #expect(bodies.count == 2)
        #expect(bodies[0]["client_uuid"] as? String == bodies[1]["client_uuid"] as? String)
        #expect(bodies[1]["close_shift"] as? Bool == true)
    }

    @Test func pinAndOwnSignIn() async throws {
        let t = MockTransport()
        let id = "7a100000-0000-4000-8000-000000000104"
        let worker = #"{"id": "\#(id)", "name": "שי", "phone": "+972541234567", "active": true, "has_pin": true, "has_login": false, "on_shift": false, "branch_ids": [], "hourly_rate_agorot": null, "commission_bps": null}"#
        t.on("GET", "/v1/shop/workers", .json(200, "[\(worker)]"))
        t.on("PUT", "/v1/shop/workers/\(id)/pin", problem(422, "pin-weak"), .json(200, worker))
        t.on("POST", "/v1/stall-ops/workers/\(id)/login", .json(200, #"{"bundle": "shift_manager", "phone_hint": "4567", "user_id": "\#(id)", "worker_id": "\#(id)"}"#))
        let model = WorkerAccessModel(api: makeClient(t), workerID: try #require(UUID(uuidString: id)), bundle: "shift_manager")
        await model.load()
        #expect(model.worker?.hasPin == true && model.hasPhone && !model.hasLogin)
        model.pin = "1111"
        #expect(!(await model.savePin()))
        #expect(model.problem?.problem?.key == "pin-weak")
        model.pin = "4826"
        #expect(await model.savePin())
        #expect(model.pin.isEmpty && model.notice == .pinSaved)
        #expect(await model.grantLogin())
        #expect(model.notice == .loginGranted("4567"))
        let sent = json(try #require(t.requests(to: "/v1/stall-ops/workers/\(id)/login").first))
        #expect(sent["bundle"] as? String == "shift_manager")
    }

    @Test func bestSellersAskForThePeriodAndGroup() async throws {
        let t = MockTransport()
        let out = #"{"period": "day", "group_by": "kind", "start": "2026-10-04", "end": "2026-10-04", "rows": [{"key": "rose", "name": "ורדים", "quantity": 12, "revenue_agorot": 18000}]}"#
        t.on("GET", "/v1/stall-ops/best-sellers", .json(200, out))
        t.on("GET", "/v1/station/best-sellers", .json(200, out))
        let ops = BestSellersModel(api: makeClient(t), scope: .business)
        ops.period = .day
        ops.groupBy = .kind
        await ops.load()
        #expect(ops.data?.rows.first?.quantity == 12)
        let url = try #require(t.requests(to: "/v1/stall-ops/best-sellers").first?.url)
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(items.first { $0.name == "period" }?.value == "day")
        #expect(items.first { $0.name == "group_by" }?.value == "kind")
        let mine = BestSellersModel(api: makeClient(t), scope: .mine)
        await mine.load()
        #expect(t.requests(to: "/v1/station/best-sellers").count == 1)
    }

    @Test func giftCardAppliesToTheSaleAndIsNeverQueued() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/shop/branches", .json(200, Sample.branches))
        t.on("GET", "/v1/pos/catalog", .json(200, Sample.catalog))
        t.on("GET", "/v1/pos/workers", .json(200, "[]"))
        t.on("GET", "/v1/pos/shifts/current", .json(200, "null"))
        t.on("POST", "/v1/pos/gift-cards/check",
             .json(200, #"{"balance_agorot": 0, "expires_on": "2031-10-04", "last4": "6789", "status": "redeemed", "usable": false}"#),
             .json(200, #"{"balance_agorot": 2000, "expires_on": "2031-10-04", "last4": "6789", "status": "active", "usable": true}"#))
        t.on("POST", "/v1/pos/sales", .json(201, Sample.sale))
        let queue = OfflineQueue(storage: MemoryQueueStorage(), cipher: QueueCipher(key: SymmetricKey(size: .bits256)))
        let pos = PosModel(api: makeClient(t), queue: queue, store: MemorySecureStore(), locale: { .he }, now: { fixedNow })
        await pos.load()
        pos.add(try #require(pos.items.first), choices: ["size": ["s"]])
        let check = GiftCardCheckModel(api: makeClient(t))
        check.code = GiftCardCode.format("abcd2345efgh6789")
        #expect(check.canCheck)
        #expect(await check.check() == nil)
        #expect(check.unusable)
        pos.giftCard = try #require(await check.check())
        #expect(pos.giftCoveredAgorot == min(2000, pos.cart.totalAgorot))
        #expect(!pos.qrAllowed)
        // No answer: a gift card sale is refused, never queued.
        t.setOffline(true)
        #expect(await pos.pay(.cash) == nil)
        #expect(pos.pending == 0)
        t.setOffline(false)
        let receipt = try #require(await pos.pay(.cash))
        #expect(receipt.totalAgorot == 5000)
        #expect(pos.giftCard == nil)
        let body = json(try #require(t.requests(to: "/v1/pos/sales").last))
        let instrument = (body["instruments"] as? [[String: Any]])?.first
        #expect(instrument?["kind"] as? String == "gift_card" && instrument?["code"] as? String == "ABCD-2345-EFGH-6789")
    }
}

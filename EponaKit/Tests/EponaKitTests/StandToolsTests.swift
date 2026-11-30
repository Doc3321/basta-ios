import CryptoKit
import Foundation
import Testing
@testable import EponaKit

// Employee tools, owner insights and customer reach: the pure rules (mirroring the web's
// `employee-tools-logic.ts`, `order-logic.ts`, `earn-logic.ts`, `speech-logic.ts`,
// `reach/logic.ts`) and the view models against a canned API.

private let rose = UUID(uuidString: "00000000-0000-4000-8000-00000000000b")!
private let tulip = UUID(uuidString: "00000000-0000-4000-8000-00000000000c")!
private let stand = UUID(uuidString: "7c000000-0000-4000-8000-000000000001")!

private func goal(_ metric: GoalMetric, remaining: Int, reached: Bool = false, reward: String? = nil, bonus: Int? = nil) -> DailyGoalOut {
    DailyGoalOut(source: .worker, metric: metric, done: 10, target: 10 + remaining, remaining: remaining, reached: reached,
                 reward: reward, rewardAgorot: bonus)
}

@Suite("Employee tools")
struct EmployeeToolsLogicTests {
    @Test func goalLines() {
        #expect(GoalLine(goal(.units, remaining: 4)) == .units(4, bonus: false))
        #expect(GoalLine(goal(.units, remaining: 4, reward: "בונוס 50 ש״ח")) == .units(4, bonus: true))
        #expect(GoalLine(goal(.sales, remaining: 12_000, bonus: 5_000)) == .sales(agorot: 12_000, bonus: true))
        #expect(GoalLine(goal(.combos, remaining: 2)) == .combos(2, bonus: false))
        #expect(GoalLine(goal(.units, remaining: 0)) == .reached)
        #expect(GoalLine(goal(.units, remaining: 3, reached: true)).isReached)
        #expect(GoalProgress.fraction(goal(.units, remaining: 10)) == 0.5)
        #expect(GoalProgress.fraction(DailyGoalOut(source: .business, metric: .sales, done: 900, target: 300, remaining: 0, reached: true)) == 1)
    }

    @Test func goalDecodesTheServersShape() throws {
        let body = """
        {"goal": {"source": "competition", "metric": "units", "period": "today", "team": false, "done": 6, "target": 10,
                  "remaining": 4, "pct": 60, "reached": false, "label": "מרוץ שישי", "reward": null, "reward_agorot": 5000,
                  "competition_id": "6f1d1c1e-0000-4000-8000-000000000001", "product_name_he": "ורד", "product_name_en": null}}
        """
        let out = try APICoding.decoder().decode(MyGoalOut.self, from: Data(body.utf8))
        let g = try #require(out.goal)
        #expect(g.source == .competition && g.label == "מרוץ שישי")
        #expect(GoalLine(g) == .units(4, bonus: true))
        #expect(g.productName(locale: "en") == "ורד")
        let none = try APICoding.decoder().decode(MyGoalOut.self, from: Data(#"{"goal": null}"#.utf8))
        #expect(none.goal == nil)
    }

    @Test func voiceLinesMergePerProduct() {
        let lines = [
            ProposedLine(capped: nil, left: nil, nameEn: "Rose", nameHe: "ורד", priceAgorot: 1000, productId: rose, quantity: 2, said: "שני ורדים"),
            ProposedLine(capped: true, left: 1, nameEn: "Tulip", nameHe: "צבעוני", priceAgorot: 900, productId: tulip, quantity: 1, said: "צבעוני"),
            ProposedLine(capped: nil, left: nil, nameEn: "Rose", nameHe: "ורד", priceAgorot: 1000, productId: rose, quantity: 1, said: "ורד"),
            ProposedLine(capped: nil, left: nil, nameEn: "Rose", nameHe: "ורד", priceAgorot: 1000, productId: rose, quantity: 0, said: ""),
        ]
        let adds = VoiceCart.additions(lines)
        #expect(adds.map(\.productId) == [rose, tulip])
        #expect(adds.map(\.quantity) == [3, 1])
    }

    @Test func confidenceBands() {
        #expect(PhotoConfidence(0.8) == .high)
        #expect(PhotoConfidence(0.6) == .high)
        #expect(PhotoConfidence(0.45) == .medium)
        #expect(PhotoConfidence(0.1) == .low)
    }

    @Test func cashVerdictAndFieldText() {
        #expect(CashCountRules.kind(0) == .even)
        #expect(CashCountRules.kind(-4000) == .short)
        #expect(CashCountRules.kind(500) == .over)
        #expect(CashCountRules.shekelsText(33_000) == "330")
        #expect(CashCountRules.shekelsText(33_050) == "330.5")
        #expect(CashCountRules.shekelsText(33_005) == "330.05")
        #expect(CashCountRules.shekelsText(-5) == "0")
        #expect(Money.parse(CashCountRules.shekelsText(12_345)) == 12_345)
    }

    @Test @MainActor func voiceSaleSendsTheSentenceAndTheWorker() async throws {
        let transport = MockTransport()
        transport.on("POST", "/v1/pos/voice-sale", .json(200, """
        {"lines": [{"product_id": "\(rose.uuidString.lowercased())", "name_he": "ורד", "name_en": "Rose", "price_agorot": 1000,
                    "quantity": 2, "said": "שני ורדים", "left": 5, "capped": false}],
         "method": "bit", "source": "rules", "unmatched": [], "not_held": ["חמנית"], "ai_unavailable": false}
        """))
        let model = VoiceSaleModel(api: makeClient(transport), branch: stand, worker: "tok")
        #expect(!model.canUnderstand)
        model.text = "  שני ורדים, ביט "
        await model.understand()
        let result = try #require(model.result)
        #expect(result.payMethod == .bit)
        #expect(result.notHeld == ["חמנית"])
        let sent = try #require(transport.requests(to: "/v1/pos/voice-sale").first)
        #expect(json(sent)["text"] as? String == "שני ורדים, ביט")
        #expect(json(sent)["allow_ai"] as? Bool == true)
        #expect((json(sent)["branch_id"] as? String)?.lowercased() == stand.uuidString.lowercased())
        #expect(sent.value(forHTTPHeaderField: API.workerHeader) == "tok")
        model.edited()
        #expect(model.result == nil)
    }

    @Test @MainActor func photoSaleUploadsThenIdentifies() async throws {
        let transport = MockTransport()
        transport.on("POST", "/v1/files", .json(201, """
        {"id": "6f1d1c1e-0000-4000-8000-0000000000f1", "purpose": "stall_photo", "content_type": "image/jpeg", "size": 3, "status": "clean", "created_at": "2026-10-04T06:30:00Z", "filename": "photo.jpg"}
        """))
        transport.on("POST", "/v1/pos/photo-sale", .json(200, """
        {"candidates": [{"product_id": "\(rose.uuidString.lowercased())", "name_he": "ורד", "name_en": "Rose", "price_agorot": 1000, "photo_url": null, "left": 4, "confidence": 0.72}]}
        """))
        let model = PhotoSaleModel(api: makeClient(transport), branch: stand, worker: nil)
        await model.identify(jpeg: Data([1, 2, 3]))
        #expect(model.phase == .done)
        #expect(model.candidates.map(\.productId) == [rose])
        let sent = try #require(transport.requests(to: "/v1/pos/photo-sale").first)
        #expect((json(sent)["file_id"] as? String)?.lowercased() == "6f1d1c1e-0000-4000-8000-0000000000f1")
    }

    @Test @MainActor func goalSettingsSendOneOfWorkerOrStand() async throws {
        let transport = MockTransport()
        transport.on("GET", "/v1/stall-ops/goals", .json(200, "[]"))
        transport.on("GET", "/v1/shop/workers", .json(200, "[]"))
        transport.on("GET", "/v1/shop/branches", .json(200, Sample.branches))
        transport.on("PUT", "/v1/stall-ops/goals", .json(200, """
        {"id": "6f1d1c1e-0000-4000-8000-0000000000a1", "worker_id": null, "branch_id": "\(stand.uuidString.lowercased())", "name": "הסניף הראשי",
         "metric": "sales", "target": 150000, "reward": "בונוס", "updated_at": "2026-10-04T06:30:00Z"}
        """))
        let model = GoalSettingsModel(api: makeClient(transport))
        await model.load()
        #expect(model.stands.count == 1)
        model.who = .stand
        model.target = stand
        model.metric = .sales
        model.amount = "1,500"
        model.reward = " בונוס "
        #expect(model.value == 150_000)
        #expect(await model.save())
        let sent = try #require(transport.requests(to: "/v1/stall-ops/goals").last)
        let body = json(sent)
        #expect((body["branch_id"] as? String)?.lowercased() == stand.uuidString.lowercased())
        #expect(body["worker_id"] == nil)
        #expect(body["metric"] as? String == "sales" && body["target"] as? Int == 150_000)
        #expect(body["reward"] as? String == "בונוס")
        #expect(model.goals.count == 1 && model.amount.isEmpty)
        model.edit(model.goals[0])
        #expect(model.amount == "1500" && model.who == .stand)
    }
}

@Suite("Owner insights")
struct OwnerInsightsTests {
    static let order = """
    {"start": "2026-10-11", "end": "2026-10-17", "business": "פרחי השרון", "unit_he": "זרים", "unit_en": "bunches",
     "supplier": {"name": "משה", "phone": "+972541234567"}, "units": 50, "confidence": "medium",
     "lines": [
      {"product_id": "\(rose.uuidString.lowercased())", "name_he": "ורד", "name_en": "Rose", "recommended": 30, "forecast": 34,
       "leftover_used": 4, "previous_sold": 28, "previous_supplied": 32, "change_pct": 7, "confidence": "medium",
       "explain_he": "תחזית 34", "explain_en": "Forecast 34"},
      {"product_id": "\(tulip.uuidString.lowercased())", "name_he": "צבעוני", "name_en": "Tulip", "recommended": 20, "forecast": 20,
       "leftover_used": 0, "previous_sold": 18, "previous_supplied": null, "change_pct": null, "confidence": "low",
       "explain_he": "", "explain_en": ""}]}
    """

    @Test func supplierMessageAndLink() throws {
        let o = try APICoding.decoder().decode(SupplierOrderOut.self, from: Data(Self.order.utf8))
        var q = SupplierOrderText.quantities(o.lines, edits: [tulip: 0])
        #expect(q == [rose: 30, tulip: 0])
        q = SupplierOrderText.quantities(o.lines, edits: [rose: -3])
        #expect(q[rose] == 0)
        let qty = SupplierOrderText.quantities(o.lines, edits: [rose: 25])
        #expect(SupplierOrderText.total(qty) == 45)
        let lines = SupplierOrderText.ordered(o.lines, quantities: qty, locale: "he")
        #expect(lines.map(\.name) == ["ורד", "צבעוני"])
        let range = SupplierOrderText.weekRange(o.start, o.end)
        #expect(Bidi.strip(range) == "11.10–17.10")
        let text = SupplierOrderText.message(greeting: "שלום משה,", intro: "הזמנה:", thanks: "תודה!", unit: o.unitHe, lines: lines)
        #expect(text == "שלום משה,\nהזמנה:\n• ורד: 25 זרים\n• צבעוני: 20 זרים\nתודה!")
        let url = try #require(SupplierOrderText.whatsAppURL(phone: o.supplier.phone, text: "a b&c"))
        #expect(url.absoluteString == "https://wa.me/972541234567?text=a%20b%26c")
        #expect(SupplierOrderText.whatsAppURL(phone: nil, text: "x") == nil)
        #expect(SupplierOrderText.whatsAppURL(phone: "12", text: "x") == nil)
    }

    @Test func earnMoreKeepsWhatAddsRevenueMostFirst() throws {
        func suggestion(_ to: String, extra: Int, shekels: Int) -> String {
            """
            {"product_id": "\(rose.uuidString.lowercased())", "product_he": "ורד", "product_en": "Rose", "photo_url": null,
             "from_branch_id": "7c000000-0000-4000-8000-000000000001", "from_name": "חדרה",
             "to_branch_id": "\(to)", "to_name": "נתניה", "quantity": 6, "to_left": 1, "from_left": 20, "km": 12.5,
             "sentence_he": "משפט", "sentence_en": "Sentence", "extra_revenue_agorot": \(extra), "extra_shekels": \(shekels),
             "earn_sentence_he": "העברה = עוד כ־₪\(shekels)", "earn_sentence_en": null}
            """
        }
        let a = "7c000000-0000-4000-8000-000000000002", b = "7c000000-0000-4000-8000-000000000003", c = "7c000000-0000-4000-8000-000000000004"
        let list = "[\(suggestion(a, extra: 9000, shekels: 90)),\(suggestion(b, extra: 18000, shekels: 180)),\(suggestion(c, extra: 0, shekels: 0))]"
        let all = try APICoding.decoder().decode([StandTransferSuggestionOut].self, from: Data(list.utf8))
        let earning = EarnMore.earning(all)
        #expect(earning.map(\.extraShekels) == [180, 90])
        #expect(EarnMore.sentence(earning[0], locale: "en") == "העברה = עוד כ־₪180")
        #expect(EarnMore.key(earning[0]) != EarnMore.key(earning[1]))
    }

    @Test func voicePicksHebrewEvenAsIw() {
        #expect(SpeechVoice.language(.he) == "he-IL")
        #expect(SpeechVoice.pick(["en-US", "he-IL"], want: "he-IL") == 1)
        #expect(SpeechVoice.pick(["en-US", "iw_IL"], want: "he-IL") == 1)
        #expect(SpeechVoice.pick(["en-US", "fr-FR"], want: "he-IL") == nil)
        #expect(SpeechVoice.pick(["en-GB", "en-US"], want: "en-US") == 1)
    }

    @Test func accountantStatus() {
        #expect(AccountantStatus("done") == .done)
        #expect(AccountantStatus("weird") == .queued)
    }

    @Test @MainActor func supplierOrderModelEditsAndSaves() async throws {
        let transport = MockTransport()
        transport.on("GET", "/v1/owner-insights/supplier-order", .json(200, Self.order))
        transport.on("PUT", "/v1/owner-insights/supplier", .json(200, #"{"name": "יוסי", "phone": "+972521112222"}"#))
        let model = SupplierOrderModel(api: makeClient(transport))
        await model.load()
        #expect(model.supplierName == "משה")
        #expect(model.supplierPhone == "054-123-4567")
        model.setQuantity(rose, 10)
        #expect(model.totalUnits == 30)
        model.supplierName = "יוסי"
        model.supplierPhone = "052-111-2222"
        #expect(await model.saveSupplier())
        let sent = try #require(transport.requests(to: "/v1/owner-insights/supplier").first)
        #expect(json(sent)["phone"] as? String == "052-111-2222")
        #expect(model.order?.supplier.phone == "+972521112222")
    }

    @Test @MainActor func accountantClearsWithNoEmail() async throws {
        let out = #"{"email": null, "last": null, "next_start": "2026-10-11"}"#
        let transport = MockTransport()
        transport.on("GET", "/v1/owner-insights/accountant", .json(200, #"{"email": "cpa@example.com", "last": null, "next_start": "2026-10-11"}"#))
        transport.on("PUT", "/v1/owner-insights/accountant", .json(200, out))
        transport.on("POST", "/v1/owner-insights/accountant/send", problem(409, "accountant-email-missing"))
        let model = AccountantModel(api: makeClient(transport))
        await model.load()
        #expect(model.email == "cpa@example.com")
        #expect(await model.save(clear: true))
        let sent = try #require(transport.requests(to: "/v1/owner-insights/accountant").last)
        #expect(json(sent)["email"] == nil)
        #expect(model.notice == .cleared)
        #expect(!(await model.sendNow()))
        #expect(model.problem?.problem?.key == "accountant-email-missing")
    }
}

@Suite("Customer reach")
struct ReachTests {
    @Test func windowsAndTimes() {
        #expect(Bidi.strip(ReachLogic.window(540, 570)) == "09:00–09:30")
        #expect(ReachLogic.window(nil, 570).isEmpty)
        #expect(ReachLogic.minutes("9:30") == 570)
        #expect(ReachLogic.minutes("09:05") == 545)
        #expect(ReachLogic.minutes("25:00") == nil)
        #expect(ReachLogic.minutes("9") == nil)
        // The evening before pickup at 20:00 in Jerusalem (IDT, UTC+3).
        let cutoff = ReachLogic.defaultCutoff(LocalDate(year: 2026, month: 10, day: 9))
        #expect(cutoff == APIDateTime.parse("2026-10-08T17:00:00Z"))
    }

    @Test func setupProblemsAndBody() {
        var s = ReachLogic.DraftStand(branchId: stand, start: "09:00", end: "09:20")
        #expect(ReachLogic.problem(title: " ", stands: [s]) == .title)
        #expect(ReachLogic.problem(title: "זרים לשישי", stands: []) == .stands)
        #expect(ReachLogic.problem(title: "זרים לשישי", stands: [s]) == .window)
        s.end = "12:00"
        #expect(ReachLogic.problem(title: "זרים לשישי", stands: [s]) == .items)
        s.caps = [rose: 20, tulip: 0]
        #expect(ReachLogic.problem(title: "זרים לשישי", stands: [s]) == nil)
        let body = ReachLogic.body(title: " זרים לשישי ", pickup: LocalDate(year: 2026, month: 10, day: 9), cutoff: nil,
                                   stands: [s], occasionKey: "friday", productOrder: [tulip, rose])
        #expect(body.title == "זרים לשישי")
        #expect(body.stands[0].startMinute == 540 && body.stands[0].endMinute == 720)
        #expect(body.stands[0].items == [PreorderItemIn(productId: rose, cap: 20)])
    }

    static let campaign = """
    {"id": "6f1d1c1e-0000-4000-8000-0000000000c1", "title": "זרים לשישי", "occasion_key": null, "pickup_date": "2026-10-09",
     "cutoff_at": "2026-10-08T17:00:00Z", "status": "open", "accepting": true, "note": null, "orders": 1, "paid_agorot": 9000,
     "collected": 0, "link": "https://flowers.eponaapp.com/preorder",
     "stands": [{"branch_id": "\(stand.uuidString.lowercased())", "name": "הסניף הראשי", "start_minute": 540, "end_minute": 720,
                 "orders": 1, "collected": 0,
                 "items": [{"product_id": "\(rose.uuidString.lowercased())", "name_he": "ורד", "name_en": "Rose", "cap": 20, "reserved": 2, "price_agorot": 4500}]}],
     "order_list": [{"order_id": "6f1d1c1e-0000-4000-8000-0000000000d1", "number": 12, "branch_id": "\(stand.uuidString.lowercased())",
                     "branch_name": "הסניף הראשי", "customer_name": "יעל", "customer_phone": "+972541234567", "pickup_date": "2026-10-09",
                     "window_start": 540, "window_end": 570, "lines": [{"product_id": null, "name": "ורד", "quantity": 2}],
                     "total_agorot": 9000, "status": "confirmed", "payment_status": "paid", "collected_at": null, "collected_by": null}]}
    """

    @Test func campaignBackIntoTheForm() throws {
        let c = try APICoding.decoder().decode(PreorderOut.self, from: Data(Self.campaign.utf8))
        let drafts = ReachLogic.drafts(c)
        #expect(drafts.count == 1)
        #expect(drafts[0].start == "09:00" && drafts[0].end == "12:00")
        #expect(drafts[0].caps[rose] == 20)
    }

    @Test @MainActor func stationCollectsOnce() async throws {
        let order = """
        {"order_id": "6f1d1c1e-0000-4000-8000-0000000000d1", "number": 12, "branch_id": "\(stand.uuidString.lowercased())",
         "branch_name": "הסניף הראשי", "customer_name": "יעל", "phone_last4": "4567", "window_start": 540, "window_end": 570,
         "lines": [{"product_id": null, "name": "ורד", "quantity": 2}], "total_agorot": 9000, "collected_at": %@}
        """
        let waiting = order.replacingOccurrences(of: "%@", with: "null")
        let done = order.replacingOccurrences(of: "%@", with: #""2026-10-04T06:30:00Z""#)
        let transport = MockTransport()
        transport.on("GET", "/v1/station/preorders", .json(200, #"{"day": "2026-10-04", "orders": [\#(waiting)]}"#))
        transport.on("POST", "/v1/station/preorders/6f1d1c1e-0000-4000-8000-0000000000d1/collect",
                     .json(200, #"{"day": "2026-10-04", "orders": [\#(done)]}"#))
        let model = StationModel(api: makeClient(transport), queue: OfflineQueue(storage: MemoryQueueStorage(), cipher: QueueCipher(key: SymmetricKey(size: .bits256))))
        await model.loadPreorders()
        #expect(model.preordersWaiting == 1)
        #expect(await model.collect(model.preorders[0]))
        #expect(model.preordersWaiting == 0 && model.collectedNotice)
        #expect(!(await model.collect(model.preorders[0])))
        #expect(transport.requests(to: "/v1/station/preorders/6f1d1c1e-0000-4000-8000-0000000000d1/collect").count == 1)
    }

    @Test @MainActor func officeCollectSendsTheStand() async throws {
        let transport = MockTransport()
        transport.on("POST", "/v1/preorders/orders/6f1d1c1e-0000-4000-8000-0000000000d1/collect", .json(200, Self.campaign))
        let model = PreordersModel(api: makeClient(transport))
        let c = try APICoding.decoder().decode(PreorderOut.self, from: Data(Self.campaign.utf8))
        #expect(await model.collect(c.orderList[0]))
        let sent = try #require(transport.requests(to: "/v1/preorders/orders/6f1d1c1e-0000-4000-8000-0000000000d1/collect").first)
        #expect((json(sent)["branch_id"] as? String)?.lowercased() == stand.uuidString.lowercased())
    }
}

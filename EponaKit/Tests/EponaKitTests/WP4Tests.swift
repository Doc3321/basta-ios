import Foundation
import Testing
@testable import EponaKit

// WP4 (insights and decisions depth): briefing settings, filling stock from the forecast,
// "worth ~₪X", dismissing a raised transfer, refitting, the backup, the test push, broadcast
// opt-ins and sending rules.

enum WP4Sample {
    static let product = "7b000000-0000-4000-8000-000000000001"
    static let from = "7c000000-0000-4000-8000-000000000001"
    static let to = "7c000000-0000-4000-8000-000000000002"
    static let alert = "7d000000-0000-4000-8000-000000000001"
    static let client = "7e000000-0000-4000-8000-000000000001"

    static let suggestion = """
    {"day":"2026-10-04","message_en":"Move 5","message_he":"להעביר 5","moves":[{"from_branch":"חדרה","from_branch_id":"\(from)","km":4.2,"quantity":5,"source_remaining":20,"source_velocity":1.5,"surplus":8}],
     "need":5,"product":"ורד","product_id":"\(product)","quantity":5,"to_branch":"נתניה","to_branch_id":"\(to)"}
    """

    static let alertRow = """
    {"acted":false,"body_en":"b","body_he":"ב","branch":"נתניה","branch_id":"\(to)","created_at":"2026-10-04T06:00:00Z","id":"\(alert)","read":false,"resolved":false,
     "severity":"warning","suggestion":\(suggestion),"title_en":"t","title_he":"כ","type":"rebalance"}
    """

    static let settings = """
    {"ai_insight":false,"briefing_enabled":true,"briefing_time":"20:30","channels":["push","inapp"],"markdown_lead_minutes":120,"markdown_threshold_pct":40,"whatsapp_phone":null}
    """

    static func optIn(_ status: String) -> String {
        #"{"client_id":"\#(client)","consented_at":null,"demo":false,"has_phone":true,"name":"דנה","source":null,"status":"\#(status)"}"#
    }

    static let job = """
    {"created_at":"2026-10-04T06:30:00Z","error":null,"filename":null,"finished_at":null,"format":"zip","id":"7f000000-0000-4000-8000-000000000001","kind":"business_data","params":{},"size":null,"status":"queued"}
    """
}

struct WP4LogicTests {
    @Test func clockTextRoundTrips() {
        #expect(ClockText.minutes("21:00") == 1260)
        #expect(ClockText.minutes("00:05") == 5)
        #expect(ClockText.minutes("24:00") == nil)
        #expect(ClockText.minutes("9:00") == nil)
        #expect(ClockText.minutes(nil) == nil)
        #expect(ClockText.text(1260) == "21:00")
        #expect(ClockText.text(-30) == "23:30")
    }

    @Test func briefingDraftKeepsWhatItDoesNotShow() throws {
        let saved = try APICoding.decoder().decode(InsightsSettingsOut.self, from: Data(WP4Sample.settings.utf8))
        var draft = BriefingSettingsDraft(saved)
        #expect(draft.minutes == 20 * 60 + 30)
        #expect(draft.push && !draft.whatsapp)
        draft.whatsapp = true
        #expect(!draft.valid)
        draft.phone = " 054-777 8899 "
        #expect(draft.valid)
        let body = draft.body
        #expect(body.channels == ["push", "inapp", "whatsapp"])
        #expect(body.whatsappPhone == "054-777 8899")
        #expect(body.briefingTime == "20:30")
        #expect(body.markdownLeadMinutes == 120 && body.markdownThresholdPct == 40)
    }

    @Test func briefingDefaultsWhenNothingSaved() {
        let draft = BriefingSettingsDraft(nil)
        #expect(draft.enabled && draft.push && draft.minutes == 21 * 60)
        #expect(draft.body.channels == ["push", "inapp"])
    }

    @Test func forecastBranchesInRowOrderOnce() throws {
        let json = """
        {"backtest_days":0,"closed":false,"day":"2026-10-05","mape":null,"occasion":null,"products":[],"total":3,"upcoming":[],
         "rows":[
          {"branch":"חדרה","branch_id":"\(WP4Sample.from)","explain_en":"","explain_he":"","high":2,"low":1,"planned":null,"product":"א","product_id":"\(WP4Sample.product)","recommended":1},
          {"branch":"נתניה","branch_id":"\(WP4Sample.to)","explain_en":"","explain_he":"","high":2,"low":1,"planned":null,"product":"א","product_id":"\(WP4Sample.product)","recommended":1},
          {"branch":"חדרה","branch_id":"\(WP4Sample.from)","explain_en":"","explain_he":"","high":2,"low":1,"planned":null,"product":"ב","product_id":"\(WP4Sample.product)","recommended":1}]}
        """
        let f = try APICoding.decoder().decode(ForecastOut.self, from: Data(json.utf8))
        #expect(ForecastApplyLogic.branches(f).map(\.name) == ["חדרה", "נתניה"])
        #expect(ForecastApplyLogic.canApply(f))
        #expect(!ForecastApplyLogic.canApply(nil))
    }

    @Test func worthShowsOnlyRealAmounts() {
        #expect(WorthLogic.shown(nil) == nil)
        #expect(WorthLogic.shown(0) == nil)
        #expect(WorthLogic.shown(30) == nil)
        #expect(WorthLogic.shown(4_800) == 4_800)
        #expect(WorthLogic.shown(-1_200) == -1_200)
    }

    @Test func broadcastDraftDefaultsAndBody() {
        let draft = BroadcastSettingsDraft(nil)
        #expect(draft.mode == .sunset && draft.holidays && draft.smsFallback)
        #expect(draft.body.fixedFriday == "14:00" && draft.body.fixedSaturday == "20:00")
        #expect(ShabbatMode.from("weird") == .sunset)
    }

    @Test func optInNoteIsTrimmedAndCapped() {
        #expect(OptInLogic.note("   ") == nil)
        #expect(OptInLogic.note(" בדוכן ") == "בדוכן")
        #expect(OptInLogic.note(String(repeating: "א", count: 300))?.count == 200)
    }
}

@MainActor
@Suite("WP4 models")
struct WP4ModelTests {
    @Test func worthAsksOnceAndShowsTheAnswer() async throws {
        let t = MockTransport()
        t.on("POST", "/v1/decisions/estimates", .json(200, #"{"items":[{"agorot":4800,"facts":{}}]}"#))
        let worth = WorthEstimates(api: makeClient(t), now: { fixedNow })
        let s = try APICoding.decoder().decode(SuggestionOut.self, from: Data(WP4Sample.suggestion.utf8))
        let item = try #require(WorthLogic.item(s))
        await worth.load([item, item])
        await worth.load([item])
        #expect(worth.value(item) == 4800)
        #expect(t.requests(to: "/v1/decisions/estimates").count == 1)
        let body = json(try #require(t.requests(to: "/v1/decisions/estimates").first))
        let items = body["items"] as? [[String: Any]]
        #expect(items?.count == 1)
        #expect(items?.first?["kind"] as? String == "transfer")
        #expect(items?.first?["quantity"] as? Int == 5)
    }

    @Test func worthFailureIsQuietAndRetried() async throws {
        let t = MockTransport()
        t.on("POST", "/v1/decisions/estimates", .json(500, #"{"type":"about:blank","title":"x","status":500}"#))
        let worth = WorthEstimates(api: makeClient(t), now: { fixedNow })
        let item = DecisionEstimateItem.markdown(product: UUID(), priceAgorot: 900, regularAgorot: 1500, left: 10, expectedLeft: 6)
        await worth.load([item])
        await worth.load([item])
        #expect(worth.value(item) == nil)
        #expect(t.requests(to: "/v1/decisions/estimates").count == 2)
    }

    @Test func dismissingARaisedTransferResolvesTheAlert() async {
        let t = MockTransport()
        t.on("GET", "/v1/ops/rebalance", .json(200, #"{"at":"2026-10-04T06:00:00Z","suggestions":[]}"#))
        t.on("GET", "/v1/ops/alerts", .json(200, #"{"alerts":[\#(WP4Sample.alertRow)],"unread":1}"#))
        t.on("POST", "/v1/ops/alerts/\(WP4Sample.alert)/resolve", .json(204, ""))
        let model = TransfersModel(api: makeClient(t))
        await model.load()
        #expect(model.alertSuggestions.count == 1)
        let alert = model.alertSuggestions[0]
        #expect(await model.dismiss(alert: alert))
        #expect(model.alertSuggestions.isEmpty)
        #expect(t.requests(to: "/v1/ops/alerts/\(WP4Sample.alert)/resolve").count == 1)
    }

    @Test func briefingSettingsSaveTheWholeRow() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/insights/setup", .json(200, #"{"forecast":true,"insights":true,"settings":\#(WP4Sample.settings),"branches":[],"branch_manager":false,"suggestions":[],"ask_price":1,"unlimited":false}"#))
        t.on("PUT", "/v1/insights/settings", .json(200, #"{"ai_insight":true,"briefing_enabled":true,"briefing_time":"20:30","channels":["push","inapp"],"markdown_lead_minutes":120,"markdown_threshold_pct":40,"whatsapp_phone":null}"#))
        let model = BriefingSettingsModel(api: makeClient(t))
        await model.load()
        #expect(!model.dirty)
        model.draft.aiInsight = true
        #expect(model.canSave)
        #expect(await model.save())
        #expect(!model.dirty && model.savedCount == 1)
        let body = json(try #require(t.requests(to: "/v1/insights/settings").first))
        #expect(body["ai_insight"] as? Bool == true)
        #expect(body["markdown_lead_minutes"] as? Int == 120)
    }

    @Test func applyForecastSendsTheBranch() async throws {
        let t = MockTransport()
        t.on("POST", "/v1/insights/forecast/apply", .json(200, #"{"day":"2026-10-05","updated":7}"#))
        let model = ForecastApplyModel(api: makeClient(t))
        let branch = try #require(UUID(uuidString: WP4Sample.to))
        #expect(await model.apply(day: LocalDate(year: 2026, month: 10, day: 5), branch: branch))
        #expect(model.updated == 7)
        let body = json(try #require(t.requests(to: "/v1/insights/forecast/apply").first))
        #expect(body["day"] as? String == "2026-10-05")
        #expect((body["branch_id"] as? String)?.lowercased() == WP4Sample.to)
    }

    @Test func backupAsksForTheSecondFactorThenSendsAgain() async {
        let t = MockTransport()
        t.on("POST", "/v1/ops/backup", problem(403, "reverify-required"), .json(202, WP4Sample.job))
        t.on("POST", "/v1/auth/reverify", .json(204, ""))
        t.on("GET", "/v1/ops/exports", .json(200, #"{"jobs":[\#(WP4Sample.job)]}"#))
        let api = makeClient(t)
        let exports = ExportsModel(api: api)
        let model = BackupModel(api: api, hasPassword: false, hasSms: true)
        await model.start(exports: exports)
        #expect(model.verify.asking && !model.started)
        model.verify.code = "123456"
        await model.verify.confirm()
        #expect(model.started)
        #expect(exports.jobs.count == 1)
        #expect(t.requests(to: "/v1/ops/backup").count == 2)
    }

    @Test func testPushRegistersAgainOnce() async {
        let t = MockTransport()
        t.on("POST", "/v1/push/test", problem(404, "not-found"), .json(200, #"{"devices":2}"#))
        let model = PushTestModel(api: makeClient(t), retryDelay: .zero)
        var registered = 0
        await model.send { registered += 1 }
        #expect(registered == 1)
        #expect(model.result == .sent(2))
    }

    @Test func testPushSaysWhenNothingTookIt() async {
        let t = MockTransport()
        t.on("POST", "/v1/push/test", .json(200, #"{"devices":0}"#))
        let model = PushTestModel(api: makeClient(t), retryDelay: .zero)
        await model.send {}
        #expect(model.result == .undelivered)
    }

    @Test func optInRecordNeedsANoteAndReplacesTheRow() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/broadcasts/optins", .json(200, "[\(WP4Sample.optIn("none"))]"))
        t.on("PUT", "/v1/broadcasts/optins/\(WP4Sample.client)", .json(200, WP4Sample.optIn("opted_in")))
        let model = BroadcastOptInsModel(api: makeClient(t))
        await model.load()
        let row = try #require(model.rows.first)
        #expect(!(await model.record(row, note: "  ")))
        #expect(await model.record(row, note: "ביקשה בדוכן"))
        #expect(model.rows.first?.status == .optedIn)
        let body = json(try #require(t.requests(to: "/v1/broadcasts/optins/\(WP4Sample.client)").first))
        #expect(body["status"] as? String == "opted_in" && body["note"] as? String == "ביקשה בדוכן")
    }

    @Test func broadcastSettingsRollBackOnFailure() async {
        let t = MockTransport()
        t.on("PUT", "/v1/broadcasts/settings", problem(422, "validation"))
        let model = BroadcastSettingsModel(api: makeClient(t), settings: nil)
        model.draft.mode = .off
        #expect(model.dirty)
        #expect(!(await model.save()))
        #expect(model.draft.mode == .sunset && model.problem != nil)
    }
}

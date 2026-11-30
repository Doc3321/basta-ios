import Foundation
import Testing
@testable import EponaKit

// The rules editor (web `/chain/rules`, `components/ops/RulesSettings.tsx`): new rule from the
// catalogue, the full edit, delete, test against yesterday and run now; the pure helpers mirror
// `components/ops/logic.ts`.

@Suite("Rules editor")
@MainActor
struct OpsRulesEditorTests {
    private let ruleID = "6f1d1c1e-0000-4000-8000-000000000021"
    private var list: String {
        #"{"can_manage":true,"catalog":[\#(Samples.ruleType)],"providers":["shop"],"rules":[\#(Samples.rule(enabled: true))]}"#
    }

    private func param(_ kind: String, min: Double = 0, max: Double = 100_000) -> ParamOut {
        ParamOut(key: "k", kind: kind, defaultValue: 0, min: min, max: max)
    }

    @Test func minutesAndThresholdsRoundTrip() {
        #expect(RuleLogic.minuteLabel(660) == "11:00")
        #expect(RuleLogic.minuteLabel(nil) == "")
        #expect(RuleLogic.parseMinute("9:05") == 545)
        #expect(RuleLogic.parseMinute("24:00") == nil)
        #expect(RuleLogic.parseMinute("9:5") == nil)
        #expect(RuleLogic.paramToInput(param("agorot"), 15_000) == "150")
        #expect(RuleLogic.inputToParam(param("agorot"), "150,5") == 15_050)
        #expect(RuleLogic.inputToParam(param("int"), "7.6") == 8)
        #expect(RuleLogic.inputToParam(param("hours"), "1.5") == 1.5)
        #expect(RuleLogic.inputToParam(param("int", max: 10), "40") == 10)  // clamped like the server
        #expect(RuleLogic.inputToParam(param("int"), "abc") == nil)
        #expect(RuleLogic.inputToParam(param("minute", max: 1439), "08:30") == 510)
    }

    @Test func channelsNeverEmptyAndScopeChecked() throws {
        #expect(RuleLogic.toggle("sms", on: true, in: ["push", "inapp"], all: RuleLogic.channels, fallback: "inapp")
            == ["inapp", "push", "sms"])
        #expect(RuleLogic.toggle("inapp", on: false, in: ["inapp"], all: RuleLogic.channels, fallback: "inapp") == ["inapp"])
        let type = try APICoding.decoder().decode(RuleTypeOut.self, from: Data(Samples.ruleType.utf8))
        var body = RuleIn(type: type)
        #expect(body.scopeKind == "business" && body.channels == ["inapp", "push"] && body.dedupMinutes == 240)
        body.scopeKind = "branch"
        #expect(RuleLogic.validate(body, type: type, texts: [:]) == .scopeEmpty)
        body.scopeKind = "employee"
        #expect(RuleLogic.validate(body, type: type, texts: [:]) == .scopeKind)
        body.scopeKind = "branch"
        body.scopeIds = ["b1"]
        #expect(RuleLogic.validate(body, type: type, texts: ["min_units": "x"]) == .param("min_units"))
        #expect(RuleLogic.validate(body, type: type, texts: ["min_units": "3"]) == nil)
        body.dedupMinutes = 1
        body.name = "   "
        let out = RuleLogic.body(body, type: type, texts: ["min_units": "3", "from_minute": "09:00"])
        #expect(out.dedupMinutes == 5 && out.name == nil)
        #expect(out.params?["min_units"]?.number == 3 && out.params?["from_minute"]?.number == 540)
        body.scopeKind = "business"
        #expect(RuleLogic.body(body, type: type, texts: [:]).scopeIds == [])
    }

    @Test func createEditTestRunDelete() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/ops/rules", .json(200, list))
        t.on("POST", "/v1/ops/rules", .json(201, Samples.rule(enabled: true)))
        t.on("PUT", "/v1/ops/rules/\(ruleID)", .json(200, Samples.rule(enabled: true)))
        t.on("POST", "/v1/ops/rules/preview", .json(200, """
        {"available":true,"by_branch":{"נתניה":1},"day":"2026-11-13","hits":[{"at":"2026-11-13T09:00:00Z","body_en":"b","body_he":"ב",
         "branch":"נתניה","branch_id":null,"severity":"warning","title_en":"Low","title_he":"נמוך"}]}
        """))
        t.on("POST", "/v1/ops/rules/run", .json(200, #"{"created":2,"delivered":2,"providers":["shop"]}"#))
        t.on("DELETE", "/v1/ops/rules/\(ruleID)", .json(204, ""))
        let model = RulesModel(api: makeClient(t))
        await model.load()
        let type = try #require(model.addable.first)
        let created = try #require(await model.create(type))
        let posted = json(try #require(t.requests(to: "/v1/ops/rules").first { $0.httpMethod == "POST" }))
        #expect(posted["type"] as? String == "stock_low" && posted["scope_kind"] as? String == "business")
        #expect(posted["channels"] as? [String] == ["inapp", "push"])
        #expect(model.rules.count == 2)

        var body = RuleIn(rule: created)
        body.severity = "critical"
        body.channels = ["inapp", "sms"]
        body.roles = ["owner", "manager"]
        body.quietStart = 1320
        body.quietEnd = 420
        #expect(await model.update(created, RuleLogic.body(body, type: type, texts: ["min_units": "2"])))
        let put = json(try #require(t.requests(to: "/v1/ops/rules/\(ruleID)").first { $0.httpMethod == "PUT" }))
        #expect(put["severity"] as? String == "critical" && put["quiet_start"] as? Int == 1320)
        #expect(put["roles"] as? [String] == ["owner", "manager"])
        #expect((put["params"] as? [String: Any])?["min_units"] as? Double == 2)

        await model.test(body)
        #expect(model.preview?.hits.first?.title(.he) == "נמוך")
        let previewBody = json(try #require(t.requests(to: "/v1/ops/rules/preview").first))
        #expect((previewBody["rule"] as? [String: Any])?["type"] as? String == "stock_low")

        await model.runNow()
        #expect(model.lastRun?.created == 2)

        #expect(await model.delete(created))
        #expect(!model.rules.contains { $0.id == created.id })
    }

    @Test func refusedEditKeepsTheRule() async {
        let t = MockTransport()
        t.on("GET", "/v1/ops/rules", .json(200, list))
        t.on("PUT", "/v1/ops/rules/\(ruleID)", problem(422, "ops-rule-scope"))
        let model = RulesModel(api: makeClient(t))
        await model.load()
        let rule = model.rules[0]
        var body = RuleIn(rule: rule)
        body.scopeKind = "branch"
        #expect(await model.update(rule, body) == false)
        #expect(model.problem?.problem?.key == "ops-rule-scope")
        #expect(model.rules[0].scopeKind == "business")
    }
}

import Foundation
import Testing
@testable import EponaKit

// The settings screens: notification preferences and the owner's update, stand payment
// settings and the receiving numbers, הגדרות דוכנים, product categories and the learning
// center; pure pieces first, then the view models against a canned API.

private let catA = "6f1d1c1e-0000-4000-8000-0000000000c1"
private let catB = "6f1d1c1e-0000-4000-8000-0000000000c2"
private let catC = "6f1d1c1e-0000-4000-8000-0000000000c3"

private func category(_ id: String, _ name: String, _ position: Int) -> ShopCategoryOut {
    try! APICoding.decoder().decode(ShopCategoryOut.self, from: Data(
        #"{"id":"\#(id)","name_he":"\#(name)","name_en":"","position":\#(position),"hidden":false}"#.utf8))
}

private let opsSettingsJSON = """
{"auto_transfers":true,"bonus_rules":[{"kind":"streak","amount_agorot":5000,"days":5}],"cash_gap_agorot":2000,
 "daily_target_agorot":null,"discount_alert_count":6,"discount_alert_pct":30,
 "discount_reasons":[{"key":"damaged","he":"פגום","en":"Damaged","note_required":false,"no_limit":true}],
 "expense_categories":["rent","fuel"],"leaderboard_mode":"named",
 "max_discount_pct":{"stall_employee":20,"shift_manager":30,"branch_manager":50,"manager":100,"default":20},
 "missing_alert_units":1,"presence_enabled":false,"presence_grace_min":15,"presence_radius_m":150,
 "status_green_pct":40,"status_red_pct":15,"status_red_units":3,"transfer_expiry_minutes":120,
 "unit_en":"bunches","unit_he":"זרים","whatsapp_alerts":true}
"""

private let proofSettingsJSON = """
{"account_names":["פרחי השרון"],"account_phone":"+972501112222","account_phones":["+972501112222","+972503334444"],
 "alert_push":true,"alert_whatsapp_phone":null,"amount_tolerance_agorot":0,"capture_window_minutes":20,
 "cash_threshold_agorot":null,"gallery_allowed":true,"gps_enabled":false,"gps_radius_m":300,
 "missing_grace_minutes":15,"near_duplicate_bits":10,"photo_methods":["bit","paybox"],"time_window_minutes":10}
"""

@Suite("Settings logic")
struct SettingsLogicTests {
    @Test func quietHoursRoundTripWithoutTimeZones() {
        #expect(QuietHours.minute(of: QuietHours.date(22 * 60 + 30)) == 1350)
        #expect(QuietHours.minute(of: QuietHours.date(0)) == 0)
        #expect(QuietHours.minute(of: QuietHours.date(5000)) == 1439)
        #expect(QuietHours.label(7 * 60 + 5) == "07:05")
    }

    @Test func prefsChannelsAndNumber() {
        var p = NotificationPrefsIO(channels: ["inapp", "push", "pager"])
        p.channels = NotificationPrefsLogic.toggled(p.channels ?? [], "sms", on: true)
        #expect(p.channels == ["inapp", "push", "pager", "sms"])
        #expect(NotificationPrefsLogic.needsNumber(p))
        p.whatsappPhone = "  050-111-2222 "
        #expect(!NotificationPrefsLogic.needsNumber(p))
        p.channels = NotificationPrefsLogic.toggled(p.channels ?? [], "push", on: false)
        #expect(p.channels == ["inapp", "pager", "sms"])  // unknown values survive
        p.quietStart = 1320
        let out = NotificationPrefsLogic.prepared(p)
        #expect(out.whatsappPhone == "050-111-2222")
        #expect(out.quietStart == nil && out.quietEnd == nil)  // both or neither
        p.whatsappPhone = " "
        #expect(NotificationPrefsLogic.prepared(p).whatsappPhone == nil)
    }

    @Test func digestHoursSortedAndCapped() {
        #expect(DigestHours.toggled([15, 11], 9) == [9, 11, 15])
        #expect(DigestHours.toggled([9, 11, 15], 11) == [9, 15])
        let six = [9, 11, 13, 15, 17, 19]
        #expect(DigestHours.toggled(six, 21) == six)
    }

    @Test func proofSettingsBodyKeepsTheAPIRanges() throws {
        let s = try APICoding.decoder().decode(ProofSettingsOut.self, from: Data(proofSettingsJSON.utf8))
        #expect(ProofSettingsLogic.savedPhones(s) == ["+972501112222", "+972503334444"])
        var d = ProofSettingsDraft(s)
        #expect(d.cashText.isEmpty)
        #expect(d.accountNamesText == "פרחי השרון")
        d.cashText = "200"
        d.toleranceText = "1.5"
        d.timeWindowMinutes = 0
        d.gpsRadiusM = 50_000
        d.alertPhone = "  "
        d.accountNamesText = "פרחי השרון, א, Sharon Flowers\nשלישי, רביעי, חמישי, שישי"
        let body = try ProofSettingsLogic.body(d).get()
        #expect(body.cashThresholdAgorot == 20_000)
        #expect(body.amountToleranceAgorot == 150)
        #expect(body.timeWindowMinutes == 1)
        #expect(body.gpsRadiusM == 20_000)
        #expect(body.alertWhatsappPhone == nil)
        #expect(body.accountNames == ["פרחי השרון", "Sharon Flowers", "שלישי", "רביעי", "חמישי"])
        d.cashText = "abc"
        #expect(throws: ProofSettingsLogic.Issue.cash) { try ProofSettingsLogic.body(d).get() }
        // The receiving numbers are never in this body (they change only through /phones).
        let encoded = try JSONSerialization.jsonObject(with: APICoding.encoder().encode(body)) as? [String: Any]
        #expect(encoded?["account_phones"] == nil && encoded?["account_phone"] == nil)
    }

    @Test func cardIsOfferedOnlyWhenOnOrStillTicked() {
        #expect(ProofSettingsLogic.offered(ticked: ["bit"]) == (PaymentFlags.cardEnabled ? ["bit", "paybox", "card"] : ["bit", "paybox"]))
        #expect(ProofSettingsLogic.offered(ticked: ["card"]).contains("card"))
    }

    @Test func receivingNumbersAdding() {
        #expect(ProofSettingsLogic.adding(["a"], "  050-1234567 ") == ["a", "050-1234567"])
        #expect(ProofSettingsLogic.adding(["a"], "   ") == nil)
        #expect(ProofSettingsLogic.adding(Array(repeating: "x", count: 10), "050") == nil)
    }

    @Test func opsSettingsPreparedClampsAndChecks() throws {
        var s = try APICoding.decoder().decode(StallOpsSettingsIO.self, from: Data(opsSettingsJSON.utf8))
        s.presenceRadiusM = 5
        s.presenceGraceMin = 90
        s.unitHe = "  "
        s.discountAlertPct = 0
        let out = try OpsSettingsLogic.prepared(s, targetText: "1,500", gapText: "").get()
        #expect(out.presenceRadiusM == 50)
        #expect(out.presenceGraceMin == 60)
        #expect(out.unitHe == "זרים")
        #expect(out.discountAlertPct == 1)
        #expect(out.dailyTargetAgorot == 150_000)
        #expect(out.cashGapAgorot == 0)
        #expect(out.expenseCategories == ["rent", "fuel"])  // sent back untouched
        #expect(out.bonusRules == [BonusRule(kind: "streak", amountAgorot: 5000, days: 5)])
        #expect(try OpsSettingsLogic.prepared(s, targetText: "", gapText: "20").get().dailyTargetAgorot == nil)

        s.statusRedPct = 40
        #expect(throws: OpsSettingsLogic.Issue.thresholds) { try OpsSettingsLogic.prepared(s, targetText: "", gapText: "").get() }
        s.statusRedPct = 15
        s.discountReasons = [DiscountReason(key: "r1", he: "  ")]
        #expect(throws: OpsSettingsLogic.Issue.reasonName) { try OpsSettingsLogic.prepared(s, targetText: "", gapText: "").get() }
        s.discountReasons = []
        #expect(throws: OpsSettingsLogic.Issue.target) { try OpsSettingsLogic.prepared(s, targetText: "x", gapText: "").get() }
    }

    @Test func reasonKeysMatchTheAPIPattern() {
        let key = OpsSettingsLogic.newReasonKey(now: fixedNow)
        #expect(key.hasPrefix("r"))
        #expect(key.allSatisfy { $0.isLowercase || $0.isNumber })
        #expect((1...40).contains(key.count))
    }

    @Test func bonusKindKeepsNumbers() {
        let rule = OpsSettingsLogic.withKind(OpsSettingsLogic.newBonus(), "over_target")
        #expect(rule.kind == "over_target" && rule.pctBps == 500 && rule.amountAgorot == 10_000)
        #expect(OpsSettingsLogic.withKind(rule, "streak").days == 5)
    }

    @Test func categoriesMovePositions() {
        let list = [category(catA, "ורדים", 0), category(catB, "זרים", 1), category(catC, "עציצים", 2)]
        // The last one dragged to the top.
        let changes = CategoryLogic.moved(list, from: [2], to: 0)
        #expect(changes.map { $0.0.id.uuidString.lowercased() } == [catC, catA, catB])
        #expect(changes.map(\.1) == [0, 1, 2])
        // The first one dragged below the second: only those two change.
        let swap = CategoryLogic.moved(list, from: [0], to: 2)
        #expect(swap.map { $0.0.id.uuidString.lowercased() } == [catB, catA])
        #expect(swap.map(\.1) == [0, 1])
        #expect(CategoryLogic.moved(list, from: [1], to: 1).isEmpty)
        #expect(CategoryLogic.sorted([list[2], list[0], list[1]]).map(\.nameHe) == ["ורדים", "זרים", "עציצים"])
        #expect(!CategoryLogic.validName("   "))
    }

    @Test func learnStatesFollowTheVersion() throws {
        let tours = try APICoding.decoder().decode(ToursOut.self, from: Data(
            #"{"tours":{"learn-team":{"version":1,"status":"done"},"owner":{"version":1,"status":"skipped"},"learn-money":{"version":1,"status":"skipped"}}}"#.utf8))
        let team = try #require(LearnCatalog.topic(id: "learn-team"))
        #expect(LearnCatalog.state(team, tours) == "done")
        // The overview is at version 2: a version-1 answer doesn't count.
        #expect(LearnCatalog.state(LearnCatalog.overview, tours) == nil)
        #expect(LearnCatalog.doneCount(tours) == 1)
        let skip = LearnCatalog.toSkip(tours).map(\.id)
        #expect(skip.first == "owner")
        #expect(!skip.contains("learn-team") && !skip.contains("learn-money"))
        #expect(skip.count == 1 + LearnCatalog.topics.count - 2)
        #expect(LearnCatalog.topics.map(\.id) == [
            "learn-team", "learn-signup", "learn-stands", "learn-money", "learn-stock", "learn-profit",
            "learn-competitions", "learn-new",
        ])
    }

    /// The step cards' copy keys are built at run time, so `check-strings.py` can't see them:
    /// every one must be in the app's String Catalog, in Hebrew and English.
    @Test func learnCopyIsInTheCatalog() throws {
        let url = SpecConformanceTests.repo.appendingPathComponent("apps/ios/App/Resources/Localizable.xcstrings")
        // Only in a full checkout (a copy of the package alone has no app resources).
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        let strings = try #require(object?["strings"] as? [String: Any])
        for topic in [LearnCatalog.overview] + LearnCatalog.topics {
            var keys = [topic.titleKey, topic.summaryKey]
            for step in topic.steps { keys += [topic.stepTitleKey(step), topic.stepBodyKey(step)] }
            for key in keys {
                let locs = (strings[key] as? [String: Any])?["localizations"] as? [String: Any]
                #expect(locs?["he"] != nil && locs?["en"] != nil, "\(key) is missing")
            }
        }
    }

    @Test func learnStepsOpenOnlyPushedScreens() {
        #expect(LearnCatalog.screen(for: LearnStep("add", path: "/ops/employees")) == .employees)
        #expect(LearnCatalog.screen(for: LearnStep("open", path: "/chain/branches")) == .hub(.stands))
        #expect(LearnCatalog.screen(for: LearnStep("hero", path: "/chain")) == nil)  // a tab
        #expect(LearnCatalog.screen(for: LearnStep("team", path: "/team")) == .team)  // the team feed is native now
        #expect(LearnCatalog.screen(for: LearnStep("x", path: "/settings/branding")) == .presence(.branding))  // native now (WP6)
        #expect(LearnCatalog.screen(for: LearnStep("x", path: "/developers")) == nil)  // not in the app
        #expect(LearnCatalog.screen(for: LearnStep("kinds")) == nil)
    }

    @Test func settingsPagesMapToTheApp() {
        #expect(DeepLink.route(forWebPath: "/learn") == .learn)
        #expect(DeepLink.route(forWebPath: "/en/learn") == .learn)
        #expect(DeepLink.route(forWebPath: "/ops/settings") == .hub(.opsSettings))
        #expect(DeepLink.route(forWebPath: "/payments/proof-settings#numbers") == .hub(.proofSettings))
        let owner = Capabilities(permissions: [], role: "owner")
        #expect(BusinessHub.entries(owner, features: ["pos"]).contains(.opsSettings))
        #expect(BusinessHub.entries(owner, features: ["pos"]).contains(.proofSettings))
        let manager = Capabilities(permissions: ["ops:read", "ops:manage"], role: "manager")
        #expect(BusinessHub.entries(manager, features: ["pos"]).contains(.opsSettings))
        #expect(!BusinessHub.entries(manager, features: ["pos"]).contains(.proofSettings))
        #expect(!BusinessHub.entries(Capabilities(permissions: ["ops:read"], role: "manager"), features: nil).contains(.opsSettings))
    }
}

@MainActor
@Suite("Settings view models")
struct SettingsModelTests {
    @Test func prefsSaveSendsTheWholeObject() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/ops/prefs", .json(200, #"{"channels":["inapp","push"],"digest":true,"min_severity":"info","quiet_start":null,"quiet_end":null,"sales":false,"whatsapp_phone":null}"#))
        t.on("GET", "/v1/ops/settings", .json(200, #"{"digest_ai":true,"digest_enabled":false,"digest_hours":[11,15],"enabled":true,"weather_enabled":true}"#))
        t.on("PUT", "/v1/ops/prefs", .json(200, #"{"channels":["inapp","push","sms"],"digest":true,"min_severity":"warning","quiet_start":1320,"quiet_end":420,"sales":true,"whatsapp_phone":"+972501112222"}"#))
        t.on("PUT", "/v1/ops/settings", .json(200, #"{"digest_ai":true,"digest_enabled":false,"digest_hours":[9,11,15],"enabled":true,"weather_enabled":true}"#))
        let model = NotificationPrefsModel(api: makeClient(t))
        await model.load(withDigest: true)
        #expect(!model.dirty)
        model.setChannel("sms", true)
        model.setQuiet(true)
        model.draft.sales = true
        model.draft.minSeverity = "warning"
        model.draft.whatsappPhone = "050-111-2222"
        #expect(model.dirty)
        #expect(await model.save())
        let body = json(try #require(t.requests(to: "/v1/ops/prefs").last))
        #expect(body["channels"] as? [String] == ["inapp", "push", "sms"])
        #expect(body["quiet_start"] as? Int == 1320 && body["quiet_end"] as? Int == 420)
        #expect(body["sales"] as? Bool == true)
        #expect(body["whatsapp_phone"] as? String == "050-111-2222")
        #expect(!model.dirty && model.notice)

        await model.toggleHour(9)
        let rules = json(try #require(t.requests(to: "/v1/ops/settings").last))
        #expect(rules["digest_hours"] as? [Int] == [9, 11, 15])
        #expect(rules["enabled"] as? Bool == true)  // the rest of the object goes back too
        #expect(model.rules?.digestHours == [9, 11, 15])
    }

    @Test func prefsShowAPhoneProblem() async {
        let t = MockTransport()
        t.on("GET", "/v1/ops/prefs", .json(200, "{}"))
        t.on("PUT", "/v1/ops/prefs", problem(422, "invalid-phone"))
        let model = NotificationPrefsModel(api: makeClient(t))
        await model.load(withDigest: false)
        model.draft.whatsappPhone = "123"
        #expect(await model.save() == false)
        #expect(model.problem?.problem?.key == "invalid-phone")
        #expect(t.requests(to: "/v1/ops/settings").isEmpty)
    }

    @Test func proofSettingsSaveAndNumbers() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/payments/proof-settings", .json(200, proofSettingsJSON))
        t.on("PUT", "/v1/payments/proof-settings", .json(200, proofSettingsJSON))
        t.on("PUT", "/v1/payments/proof-settings/phones",
             .json(200, #"{"phones":["+972501112222","+972503334444","+972505556666"],"approved":2}"#),
             .json(200, #"{"phones":["+972503334444","+972505556666"],"approved":0}"#))
        let model = ProofSettingsModel(api: makeClient(t))
        await model.load()
        #expect(model.phones.count == 2)
        model.draft?.galleryAllowed = false
        #expect(model.dirty)
        #expect(await model.save())
        let body = json(try #require(t.requests(to: "/v1/payments/proof-settings").last))
        #expect(body["gallery_allowed"] as? Bool == false)
        #expect(body["photo_methods"] as? [String] == ["bit", "paybox"])
        #expect(body["account_phones"] == nil)

        model.newPhone = "050-555-6666"
        #expect(await model.addPhone())
        #expect(model.newPhone.isEmpty)
        #expect(model.notice == .phonesSaved(approved: 2))
        let sent = json(try #require(t.requests(to: "/v1/payments/proof-settings/phones").last))
        #expect(sent["phones"] as? [String] == ["+972501112222", "+972503334444", "050-555-6666"])
        await model.removePhone("+972501112222")
        #expect(model.phones == ["+972503334444", "+972505556666"])
    }

    @Test func proofNumberRefusedKeepsWhatWasTyped() async {
        let t = MockTransport()
        t.on("GET", "/v1/payments/proof-settings", .json(200, proofSettingsJSON))
        t.on("PUT", "/v1/payments/proof-settings/phones", problem(422, "payment-proof-phone"))
        let model = ProofSettingsModel(api: makeClient(t))
        await model.load()
        model.newPhone = "12"
        #expect(await model.addPhone() == false)
        #expect(model.newPhone == "12")
        #expect(model.phonesProblem?.problem?.key == "payment-proof-phone")
        #expect(model.phones.count == 2)
    }

    @Test func opsSettingsRoundTrip() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/stall-ops/settings", .json(200, opsSettingsJSON))
        t.on("PUT", "/v1/stall-ops/settings", .json(200, opsSettingsJSON))
        let model = OpsSettingsModel(api: makeClient(t))
        await model.load()
        #expect(model.targetText.isEmpty && model.gapText == "20")
        model.addReason(now: fixedNow)
        #expect(await model.save() == false)
        #expect(model.issue == .reasonName)
        #expect(t.requests(to: "/v1/stall-ops/settings").count == 1)  // only the GET
        let key = try #require(model.reasons.last?.key)
        model.updateReason(key, he: "חבר")
        model.setMaxPct("stall_employee", 150)
        model.draft.presenceEnabled = true
        model.updateBonus(at: 0) { $0.days = 7 }
        #expect(await model.save())
        let body = json(try #require(t.requests(to: "/v1/stall-ops/settings").last))
        #expect((body["discount_reasons"] as? [[String: Any]])?.count == 2)
        #expect((body["max_discount_pct"] as? [String: Int])?["stall_employee"] == 100)
        #expect(body["presence_enabled"] as? Bool == true)
        #expect(body["expense_categories"] as? [String] == ["rent", "fuel"])
        #expect(((body["bonus_rules"] as? [[String: Any]])?.first?["days"]) as? Int == 7)
        #expect(model.notice)
    }

    @Test func categoriesAddMoveDelete() async throws {
        let t = MockTransport()
        let list = #"[{"id":"\#(catA)","name_he":"ורדים","position":0},{"id":"\#(catB)","name_he":"זרים","position":1}]"#
        t.on("GET", "/v1/shop/categories", .json(200, list))
        t.on("POST", "/v1/shop/categories", .json(201, #"{"id":"\#(catC)","name_he":"עציצים","position":2}"#))
        t.on("PUT", "/v1/shop/categories/\(catA)", .json(200, #"{"id":"\#(catA)","name_he":"ורדים","position":1}"#))
        t.on("PUT", "/v1/shop/categories/\(catB)", .json(200, #"{"id":"\#(catB)","name_he":"זרים","position":0}"#))
        t.on("DELETE", "/v1/shop/categories/\(catB)", .json(204, ""))
        let model = ProductCategoriesModel(api: makeClient(t))
        await model.load()
        #expect(model.categories.count == 2)
        model.newName = "  עציצים "
        #expect(await model.add())
        let created = json(try #require(t.requests(to: "/v1/shop/categories").first { $0.httpMethod == "POST" }))
        #expect(created["name_he"] as? String == "עציצים")
        #expect(created["position"] as? Int == 2)
        #expect(model.newName.isEmpty)
        await model.move(from: [1], to: 0)
        let moved = json(try #require(t.requests(to: "/v1/shop/categories/\(catB)").last))
        #expect(moved["position"] as? Int == 0)
        #expect(moved["name_he"] as? String == "זרים")  // the whole category goes back
        await model.delete(category(catB, "זרים", 1))
        #expect(t.requests(to: "/v1/shop/categories/\(catB)").last?.httpMethod == "DELETE")
        #expect(model.revision == 3)
    }

    @Test func learnMarksAndSkipsAll() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/tours/me", .json(200, #"{"tours":{"learn-team":{"version":1,"status":"done"}}}"#))
        t.on("PUT", "/v1/tours/me/learn-money", .json(200, #"{"tours":{"learn-team":{"version":1,"status":"done"},"learn-money":{"version":1,"status":"done"}}}"#))
        for topic in [LearnCatalog.overview] + LearnCatalog.topics {
            t.on("PUT", "/v1/tours/me/\(topic.id)", .json(200, #"{"tours":{"learn-team":{"version":1,"status":"done"},"learn-money":{"version":1,"status":"done"}}}"#))
        }
        let model = LearnCenterModel(api: makeClient(t))
        await model.load()
        #expect(model.doneCount == 1)
        let money = try #require(LearnCatalog.topic(id: "learn-money"))
        #expect(await model.mark(money, done: true))
        let body = json(try #require(t.requests(to: "/v1/tours/me/learn-money").first))
        #expect(body["status"] as? String == "done" && body["version"] as? Int == 1)
        #expect(model.doneCount == 2)
        await model.skipAll()
        #expect(model.skippedAll)
        // The overview and the six topics not answered; never the two done ones.
        let skipped = t.requests.filter { $0.httpMethod == "PUT" }.dropFirst()
        #expect(skipped.count == 7)
        #expect(skipped.allSatisfy { json($0)["status"] as? String == "skipped" })
        #expect(t.requests(to: "/v1/tours/me/learn-team").isEmpty)
    }
}

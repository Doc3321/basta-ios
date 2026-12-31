import Foundation
import Testing
@testable import EponaKit

// The Business hub: which entries show (role × the business's features), status mapping, the
// quote board's moves, templates, the rules' threshold, factor percentages, bidi formatting,
// and the view models against a canned API.

private let ownerPermissions: Set<String> = [
    "chain:read", "chain:manage", "shop:read", "shop:manage", "pos:sell", "ai:use", "settings:manage",
    "clients:read", "clients:write", "payments:read", "payments:manage", "audit:read", "ops:read",
]

private func caps(_ permissions: Set<String>, role: String = "manager") -> Capabilities {
    Capabilities(permissions: permissions, role: role)
}

@Suite("Business hub gating")
struct HubGatingTests {
    @Test func ownerWithUnknownLayoutSeesEverything() {
        let entries = BusinessHub.entries(caps(ownerPermissions, role: "owner"), features: nil)
        #expect(entries == HubEntry.allCases)
    }

    @Test func switchedOffFeaturesHide() {
        let on: Set<String> = ["chain", "quotes", "broadcasts"]
        let entries = BusinessHub.entries(caps(ownerPermissions, role: "owner"), features: on)
        #expect(entries.contains(.quotes))
        #expect(entries.contains(.transfers))
        #expect(entries.contains(.factors))  // chain is enough for the factors
        #expect(entries.contains(.broadcasts) && entries.contains(.campaigns))
        #expect(!entries.contains(.invoices))
        #expect(!entries.contains(.giftCards))
        #expect(!entries.contains(.subscriptions))
        #expect(!entries.contains(.waOrdering))
        #expect(!entries.contains(.stallToday))
    }

    @Test func permissionsDecideWithinAFeature() {
        // A branch manager: reads the chain and the shop, can't move stock or read the audit log.
        let manager = caps(["chain:read", "shop:read", "ops:read"])
        let entries = BusinessHub.entries(manager, features: nil)
        #expect(entries.contains(.transfers))
        #expect(entries.contains(.rules))
        #expect(entries.contains(.quotes))
        #expect(!entries.contains(.supplySplit))  // needs shop:manage too
        #expect(!entries.contains(.audit))  // owners / finance (audit:read)
        #expect(!entries.contains(.invoices))  // payments:read
        #expect(!entries.contains(.broadcasts))  // clients:read
        #expect(!entries.contains(.stallToday))  // settings:manage
        #expect(!entries.contains(.stands))  // shop:manage over every stand
    }

    @Test func financeSeesFinance() {
        let finance = caps(["payments:read", "audit:read", "chain:read", "finance:read"])
        let groups = BusinessHub.sections(finance, features: nil)
        let finances = groups.first { $0.section == .finance }?.entries ?? []
        // The payments ledger joins the money screens (`payments:read`).
        #expect(finances == [.profit, .dayEnd, .invoices, .exports, .audit, .payments])
    }

    @Test func profitIsForOwnersAndFinance() {
        // Owners by role (like the web's `canSeeProfit`), others only with `finance:read`.
        let owner = caps(["chain:read", "ops:read"], role: "owner")
        #expect(BusinessHub.entries(owner, features: ["pos"]).contains(.profit))
        let manager = caps(["chain:read", "shop:read", "shop:manage", "ops:read"])
        #expect(!BusinessHub.entries(manager, features: nil).contains(.profit))
        let finance = caps(["finance:read"])
        #expect(BusinessHub.entries(finance, features: ["pos"]).contains(.profit))
        // Only where the till is on.
        #expect(!BusinessHub.entries(finance, features: ["chain"]).contains(.profit))
        #expect(HubEntry.forWebPath("/ops/profit") == .profit)
    }

    @Test func discountsAreForWhoeverFollowsTheStands() {
        // "כמה סה״כ הנחות": owners and `ops:read`, where the till is on (the web's More).
        let manager = caps(["chain:read", "ops:read"])
        #expect(BusinessHub.entries(manager, features: ["pos"]).contains(.discounts))
        #expect(!BusinessHub.entries(manager, features: ["chain"]).contains(.discounts))
        #expect(!BusinessHub.entries(caps(["finance:read"]), features: ["pos"]).contains(.discounts))
        #expect(BusinessHub.entries(caps([], role: "owner"), features: ["pos"]).contains(.discounts))
        #expect(HubEntry.forWebPath("/ops/discounts?from=2026-10-01&to=2026-10-09") == .discounts)
        #expect(DeepLink.route(forWebPath: "/en/ops/discounts") == .hub(.discounts))
    }

    @Test func standEmployeesGetNoHub() {
        let employee = caps(["station:self", "pos:sell"], role: "stall_employee")
        #expect(employee.employee)
        #expect(BusinessHub.entries(employee, features: nil).isEmpty)
    }

    @Test func sectionsKeepOrderAndDropEmpty() {
        let groups = BusinessHub.sections(caps(["shop:read", "clients:read"]), features: ["quotes", "broadcasts"])
        #expect(groups.map(\.section) == [.sales, .marketing])
        #expect(groups[0].entries == [.quotes])
        #expect(groups[1].entries == [.broadcasts, .campaigns])
    }

    @Test func enabledKeysIgnoreClientOnlyAndOff() {
        let keys = BusinessHub.enabledKeys([
            FeatureOut(key: "quotes", enabled: true, placement: .office),
            FeatureOut(key: "invoicing", enabled: true, placement: .both),
            FeatureOut(key: "orders", enabled: true, placement: .client),
            FeatureOut(key: "gift_cards", enabled: false, placement: .both),
        ])
        #expect(keys == ["quotes", "invoicing"])
    }

    @Test func notificationLinksOpenScreens() {
        #expect(HubEntry.forWebPath("/chain/transfers#6f1d") == .transfers)
        #expect(HubEntry.forWebPath("/en/exports") == .exports)
        #expect(HubEntry.forWebPath("/quotes?x=1") == .quotes)
        #expect(HubEntry.forWebPath("/chain") == nil)
        #expect(HubEntry.forWebPath("/chain/branches") == .stands)
        #expect(HubEntry.forWebPath("https://evil.example/quotes") == nil)
        #expect(HubEntry.forWebPath(nil) == nil)
    }
}

@Suite("Business status mapping")
struct BusinessStatusTests {
    @Test func quoteStagesAndTones() {
        #expect(QuoteStage.of(.draft) == .drafts)
        #expect(QuoteStage.of(.viewed) == .waiting)
        #expect(QuoteStage.of(.depositPaid) == .won)
        #expect(QuoteStage.of(.closed) == .done)
        #expect(QuoteStage.of(.expired) == .lost)
        #expect(StatusTone.quote(.accepted) == .success)
        #expect(StatusTone.quote(.declined) == .danger)
        #expect(StatusTone.quote(.sent) == .info)
    }

    @Test func quoteMovesMirrorTheAPI() {
        #expect(QuoteMoves.allowed(from: .draft) == [.declined])
        #expect(QuoteMoves.allowed(from: .sent) == [.declined, .expired, .accepted])
        #expect(QuoteMoves.allowed(from: .accepted) == [.depositPaid, .scheduled, .declined])
        #expect(QuoteMoves.allowed(from: .closed).isEmpty)
        #expect(QuoteMoves.can(.expired, to: .draft))
        #expect(!QuoteMoves.can(.draft, to: .accepted))
        #expect(QuoteMoves.canSend(.viewed))
        #expect(!QuoteMoves.canSend(.accepted))
    }

    @Test func invoiceRules() throws {
        let failed = try decode(InvoiceDocumentOut.self, Samples.invoice(status: "failed"))
        let issued = try decode(InvoiceDocumentOut.self, Samples.invoice(status: "issued"))
        let anonymous = try decode(InvoiceDocumentOut.self, Samples.invoice(status: "issued", phone: nil))
        #expect(InvoiceRules.canRetry(failed))
        #expect(!InvoiceRules.canRetry(issued))
        #expect(InvoiceRules.canResend(issued))
        #expect(!InvoiceRules.canResend(anonymous))
        #expect(!InvoiceRules.hasPdf(failed))
        #expect(StatusTone.invoice(.failed) == .danger)
        #expect(StatusTone.invoice(.issuing) == .info)
    }

    @Test func otherTones() {
        #expect(StatusTone.severity("critical") == .danger)
        #expect(StatusTone.severity("warning") == .warning)
        #expect(StatusTone.severity("info") == .info)
        #expect(StatusTone.broadcast(.sent) == .success)
        #expect(StatusTone.broadcast(.scheduled) == .info)
        #expect(StatusTone.subscription("paused") == .warning)
        #expect(StatusTone.giftCard("void") == .danger)
    }

    @Test func subscriptionActions() throws {
        #expect(SubscriptionRules.actions(status: "active") == [.skip, .pause, .cancel])
        #expect(SubscriptionRules.actions(status: "paused") == [.resume, .cancel])
        #expect(SubscriptionRules.actions(status: "cancelled").isEmpty)
        let sub = try decode(ShopSubscriptionOut.self, Samples.subscription())
        #expect(SubscriptionRules.nextSkippable(sub)?.day == LocalDate("2026-10-09"))
    }

    @Test func giftCards() {
        #expect(GiftCardRules.normalize(" ab12-cd34 ef ") == "AB12CD34EF")
        #expect(GiftCardRules.masked("1234") == "\u{2066}•••• 1234\u{2069}")
    }
}

@Suite("Business formatting")
struct BusinessFormattingTests {
    @Test func factorEffectsAreSignedAndIsolated() {
        #expect(FactorsLogic.effect(1.18) == "\u{2066}+18%\u{2069}")
        #expect(FactorsLogic.effect(0.82) == "\u{2066}\u{2212}18%\u{2069}")
        #expect(FactorsLogic.effect(1.001) == "\u{2066}0%\u{2069}")
        #expect(FactorsLogic.share(0.184) == "\u{2066}18%\u{2069}")
        #expect(FactorsLogic.accuracy(12.4) == 88)
        #expect(FactorsLogic.accuracy(nil) == nil)
        #expect(FactorsLogic.gain(mape: 12, baseline: 20) == 8)
    }

    @Test func churnIsAPercentage() {
        #expect(SubscriptionRules.churnText(0.045, locale: .he) == "\u{2066}4.5%\u{2069}")
        #expect(SubscriptionRules.churnText(nil, locale: .he) == nil)
    }

    @Test func ruleThresholdDisplayAndClamp() throws {
        let type = try decode(RuleTypeOut.self, Samples.ruleType)
        let rule = try decode(RuleOut.self, Samples.rule(enabled: true))
        let param = try #require(RuleLogic.mainParam(type))
        #expect(param.key == "min_units")  // the time-of-day param is skipped
        #expect(RuleLogic.value(rule, param) == 5)
        #expect(RuleLogic.display(5, param, locale: .he) == "5")
        let pct = ParamOut(key: "max_pct", kind: "pct", defaultValue: 15, min: 1, max: 100)
        #expect(RuleLogic.display(15, pct, locale: .he) == "\u{2066}15%\u{2069}")
        let money = ParamOut(key: "tolerance_agorot", kind: "agorot", defaultValue: 100, min: 0, max: 100_000)
        #expect(RuleLogic.display(1500, money, locale: .he) == "\u{2067}\u{2066}15\u{2069}\u{00A0}₪\u{2069}")
        #expect(RuleLogic.display(1500, money, locale: .en) == "₪15")
        #expect(RuleLogic.step(money) == 100)
        let body = RuleLogic.withValue(rule, param, 5000)
        #expect(body.params?["min_units"]?.number == 1000)  // clamped to the max
        #expect(body.params?["from_minute"]?.number == 660)  // other params untouched
        #expect(body.channels == ["inapp", "push"])
        #expect(RuleLogic.toggled(rule, on: false).enabled == false)
    }

    @Test func broadcastTemplates() throws {
        let quick = try decode(QuickMessage.self, Samples.quick)
        let partial = BroadcastText.fill(quick.textHe, values: ["item": " חלות "])
        #expect(partial == "נשארו רק {count} חלות, מבצע עד שייגמר!")
        #expect(BroadcastText.missing(quick, values: ["item": "חלות"]) == ["count"])
        #expect(BroadcastText.fill(quick.textHe, values: ["item": "חלות", "count": "12"]) == "נשארו רק 12 חלות, מבצע עד שייגמר!")
        let quiet = SendCheckOut(allowed: false, block: .quietHours, nextAllowed: nil, overridable: true)
        let shabbat = SendCheckOut(allowed: false, block: .shabbat, nextAllowed: nil, overridable: false)
        #expect(BroadcastText.needsUrgent(quiet) && !BroadcastText.blocked(quiet))
        #expect(BroadcastText.blocked(shabbat) && !BroadcastText.needsUrgent(shabbat))
    }

    @Test func exportRangesFollowTheJerusalemWeek() throws {
        let today = try #require(LocalDate("2026-10-07"))  // a Wednesday
        #expect(ExportRange.today.dates(today: today).start == today)
        #expect(ExportRange.today.dates(today: today).end == today)
        #expect(ExportRange.yesterday.dates(today: today).start == LocalDate("2026-10-06"))
        #expect(ExportRange.week.dates(today: today).start == LocalDate("2026-10-04"))  // Sunday
        #expect(ExportRange.month.dates(today: today).start == LocalDate("2026-10-01"))
    }

    @Test func downloadNamesStayInTheFolder() {
        #expect(DownloadedFile.filename(fromDisposition: "attachment; filename=\"quote-12.pdf\"", fallback: "x.pdf") == "quote-12.pdf")
        #expect(DownloadedFile.filename(fromDisposition: "attachment; filename=\"../../etc/passwd\"", fallback: "x.pdf") == "passwd")
        #expect(DownloadedFile.filename(fromDisposition: nil, fallback: "x.pdf") == "x.pdf")
        #expect(DownloadedFile.filename(fromDisposition: "attachment; filename=\"..\"", fallback: "x.pdf") == "x.pdf")
    }

    @Test func fileSizes() {
        #expect(FileSize.text(340_000) == "340 KB")
        #expect(FileSize.text(1_250_000) == "1.3 MB")
        #expect(FileSize.text(nil) == nil)
    }
}

@MainActor
@Suite("Business view models")
struct BusinessModelTests {
    @Test func hubReadsTheLayout() async {
        let t = MockTransport()
        t.on("GET", "/v1/app-features", .json(200, Samples.features))
        let model = BusinessHubModel(api: makeClient(t))
        #expect(model.features == nil)
        await model.load()
        #expect(model.features == ["chain", "quotes"])
        let groups = model.sections(caps(ownerPermissions, role: "owner"))
        #expect(groups.flatMap(\.entries).contains(.quotes))
        #expect(!groups.flatMap(\.entries).contains(.invoices))
    }

    @Test func bellMarksReadOptimistically() async {
        let t = MockTransport()
        t.on("GET", "/v1/ops/notifications", .json(200, Samples.notifications))
        t.on("POST", "/v1/ops/notifications/6f1d1c1e-0000-4000-8000-000000000001/read", .json(204, ""))
        t.on("POST", "/v1/ops/notifications/read-all", .json(204, ""))
        let inbox = InboxModel(api: makeClient(t))
        await inbox.load()
        #expect(inbox.unread == 2)
        let first = inbox.items[0]
        await inbox.markRead(first)
        #expect(inbox.unread == 1)
        #expect(inbox.items[0].read)
        await inbox.markAllRead()
        #expect(inbox.unread == 0)
        #expect(inbox.items.allSatisfy { $0.read })
        #expect(t.requests(to: "/v1/ops/notifications/read-all").first?.value(forHTTPHeaderField: "x-epona-csrf") == "1")
    }

    @Test func transferSendsTheSuggestionAndDropsIt() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/ops/rebalance", .json(200, #"{"at":"2026-10-04T06:30:00Z","suggestions":[\#(Samples.suggestion)]}"#))
        t.on("GET", "/v1/ops/alerts", .json(200, #"{"alerts":[],"unread":0}"#))
        t.on("POST", "/v1/ops/rebalance/transfer", .json(200, #"{"quantity":6,"transfers":["6f1d1c1e-0000-4000-8000-000000000099"]}"#))
        let model = TransfersModel(api: makeClient(t))
        await model.load()
        #expect(model.suggestions.count == 1)
        let ok = await model.transfer(model.suggestions[0], quantity: 4)
        #expect(ok)
        #expect(model.suggestions.isEmpty)
        #expect(model.lastMoved == 6)
        let req = try #require(t.requests(to: "/v1/ops/rebalance/transfer").first)
        #expect(req.url?.query == "quantity=4")
        #expect((json(req)["product_id"] as? String)?.lowercased() == "6f1d1c1e-0000-4000-8000-000000000011")
    }

    @Test func staleTransferIsRemovedWithItsProblem() async {
        let t = MockTransport()
        t.on("GET", "/v1/ops/rebalance", .json(200, #"{"at":"2026-10-04T06:30:00Z","suggestions":[\#(Samples.suggestion)]}"#))
        t.on("GET", "/v1/ops/alerts", .json(200, #"{"alerts":[],"unread":0}"#))
        t.on("POST", "/v1/ops/rebalance/transfer", problem(409, "ops-suggestion-stale"))
        let model = TransfersModel(api: makeClient(t))
        await model.load()
        let ok = await model.transfer(model.suggestions[0])
        #expect(!ok)
        #expect(model.suggestions.isEmpty)
        #expect(model.problem?.problem?.key == "ops-suggestion-stale")
    }

    @Test func ruleSwitchSendsTheWholeRule() async {
        let t = MockTransport()
        t.on("GET", "/v1/ops/rules", .json(200, #"{"can_manage":true,"catalog":[\#(Samples.ruleType)],"providers":["shop"],"rules":[\#(Samples.rule(enabled: true))]}"#))
        t.on("PUT", "/v1/ops/rules/6f1d1c1e-0000-4000-8000-000000000021", .json(200, Samples.rule(enabled: false)))
        let model = RulesModel(api: makeClient(t))
        await model.load()
        #expect(model.canManage)
        await model.setEnabled(model.rules[0], false)
        #expect(model.rules[0].isOn == false)
        let body = json(t.requests(to: "/v1/ops/rules/6f1d1c1e-0000-4000-8000-000000000021")[0])
        #expect(body["enabled"] as? Bool == false)
        #expect(body["type"] as? String == "stock_low")
        #expect((body["params"] as? [String: Any])?["min_units"] as? Double == 5)
        #expect(body["channels"] as? [String] == ["inapp", "push"])
    }

    @Test func broadcastLaterIsNeverUrgent() async {
        let t = MockTransport()
        t.on("POST", "/v1/broadcasts", .json(201, Samples.broadcast))
        let model = BroadcastsModel(api: makeClient(t), locale: { .he })
        model.body = "  פתוחים היום עד 18:00  "
        model.channels = ["sms", "push"]
        model.urgent = true
        model.later = true
        model.sendAt = fixedNow.addingTimeInterval(7200)
        let out = await model.send()
        #expect(out != nil)
        let body = json(t.requests(to: "/v1/broadcasts")[0])
        #expect(body["body"] as? String == "פתוחים היום עד 18:00")
        #expect(body["urgent"] as? Bool == false)
        #expect(body["channels"] as? [String] == ["push", "sms"])
        #expect(body["send_at"] as? String == "2026-10-04T08:30:00.000Z")
        #expect(model.body.isEmpty)  // the composer resets after sending
        #expect(model.history.count == 1)
    }

    @Test func shabbatRefusalIsShown() async {
        let t = MockTransport()
        t.on("POST", "/v1/broadcasts", problem(409, "broadcast-blocked"))
        let model = BroadcastsModel(api: makeClient(t), locale: { .he })
        model.body = "שבת שלום"
        let out = await model.send()
        #expect(out == nil)
        #expect(model.problem?.problem?.key == "broadcast-blocked")
        #expect(model.body == "שבת שלום")  // nothing lost
    }

    @Test func quoteMoveUpdatesTheBoard() async {
        let t = MockTransport()
        t.on("GET", "/v1/quotes", .json(200, "[\(Samples.quoteCard)]"))
        t.on("POST", "/v1/quotes/6f1d1c1e-0000-4000-8000-000000000031/status", .json(200, Samples.quote(status: "accepted")))
        let model = QuotesModel(api: makeClient(t))
        await model.load()
        #expect(model.count(.waiting) == 1)
        #expect(model.pipelineAgorot == 450_000)
        let out = await model.move(model.quotes[0].id, to: .accepted)
        #expect(out?.status == .accepted)
        #expect(model.count(.won) == 1)
        #expect(json(t.requests(to: "/v1/quotes/6f1d1c1e-0000-4000-8000-000000000031/status")[0])["status"] as? String == "accepted")
    }

    @Test func invoiceRetryClearsTheFailure() async {
        let t = MockTransport()
        t.on("GET", "/v1/invoicing/documents", .json(200, #"{"failed":1,"items":[\#(Samples.invoice(status: "failed"))],"sum_total_agorot":11700,"sum_vat_agorot":1700,"total":1}"#))
        t.on("POST", "/v1/invoicing/documents/6f1d1c1e-0000-4000-8000-000000000041/retry", .json(200, Samples.invoice(status: "pending")))
        let model = InvoicesModel(api: makeClient(t), today: { LocalDate(year: 2026, month: 10, day: 7) })
        model.status = .failed
        await model.load()
        let query = t.requests(to: "/v1/invoicing/documents")[0].url?.query ?? ""
        #expect(query.contains("status=failed"))
        #expect(query.contains("from=2026-10-01"))
        #expect(query.contains("to=2026-10-07"))
        await model.retry(model.docs[0])
        #expect(model.docs[0].status == .pending)
        #expect(model.page?.failed == 0)
    }

    @Test func skipSendsTheNextCycle() async {
        let t = MockTransport()
        t.on("GET", "/v1/subscriptions", .json(200, "[\(Samples.subscription())]"))
        t.on("GET", "/v1/subscriptions/stats", .json(200, Samples.subStats))
        t.on("POST", "/v1/subscriptions/6f1d1c1e-0000-4000-8000-000000000051/actions", .json(200, Samples.subscription()))
        let model = SubscriptionsModel(api: makeClient(t))
        await model.load()
        #expect(model.stats?.mrrAgorot == 52_000)
        let ok = await model.act(model.items[0], .skip)
        #expect(ok)
        let body = json(t.requests(to: "/v1/subscriptions/6f1d1c1e-0000-4000-8000-000000000051/actions")[0])
        #expect(body["action"] as? String == "skip")
        #expect(body["day"] as? String == "2026-10-09")
    }

    @Test func giftCodeIsShownOnceThenForgotten() async throws {
        let t = MockTransport()
        t.on("POST", "/v1/gift-cards", .json(201, #"{"card":\#(Samples.giftCard),"code":"EPNA-7K2Q-91XZ"}"#))
        t.on("GET", "/v1/gift-cards", .json(200, #"{"items":[\#(Samples.giftCard)],"stats":{"active":1,"outstanding_agorot":20000,"redeemed_agorot":0,"sold_agorot":20000}}"#))
        let model = GiftCardsModel(api: makeClient(t))
        let ok = await model.issue(amountAgorot: 20000, buyer: "  ", recipient: "נועה", message: nil)
        #expect(ok)
        #expect(model.issued?.code == "EPNA-7K2Q-91XZ")
        let post = try #require(t.requests(to: "/v1/gift-cards").first { $0.httpMethod == "POST" })
        let body = json(post)
        #expect(body["amount_agorot"] as? Int == 20000)
        #expect(body["buyer_name"] == nil)  // blank names aren't sent
        #expect(body["recipient_name"] as? String == "נועה")
        model.forgetIssued()
        #expect(model.issued == nil)
    }

    @Test func waToggleSendsOnlyTheSwitch() async {
        let t = MockTransport()
        t.on("PUT", "/v1/commerce/settings", .json(200, Samples.commerce(on: true)))
        let model = WaOrderingModel(api: makeClient(t))
        await model.setOn(true)
        #expect(model.on)
        let body = json(t.requests(to: "/v1/commerce/settings")[0])
        #expect(body.keys.sorted() == ["wa_ordering"])
    }

    @Test func todaysHoursAreForTodayOnly() async {
        let t = MockTransport()
        t.on("POST", "/v1/stall/changes", .json(200, #"{"date":"2026-10-04","end":"14:00","id":"6f1d1c1e-0000-4000-8000-000000000061","kind":"special","note":null,"place":null,"start":"08:00"}"#))
        t.on("GET", "/v1/stall", .json(200, Samples.stallSetup))
        let model = StallTodayModel(api: makeClient(t), today: { LocalDate(year: 2026, month: 10, day: 4) })
        let ok = await model.saveToday(start: "08:00", end: "14:00", place: nil, placeName: "שוק הכרמל")
        #expect(ok)
        let body = json(t.requests(to: "/v1/stall/changes")[0])
        #expect(body["date"] as? String == "2026-10-04")
        #expect(body["kind"] as? String == "special")
        #expect(body["place_name"] as? String == "שוק הכרמל")
        #expect(model.setup?.status.open == true)
    }

    @Test func exportRequestCarriesTheForm() async {
        let t = MockTransport()
        t.on("POST", "/v1/ops/exports", .json(202, Samples.exportJob(status: "queued")))
        let model = ExportsModel(api: makeClient(t))
        let today = LocalDate(year: 2026, month: 10, day: 7)
        let range = ExportRange.week.dates(today: today)
        let ok = await model.request(OpsExportIn(kind: .cashGaps, start: range.start, end: range.end, format: "pdf", locale: .en))
        #expect(ok)
        #expect(model.waiting)
        let body = json(t.requests(to: "/v1/ops/exports")[0])
        #expect(body["kind"] as? String == "cash_gaps")
        #expect(body["start"] as? String == "2026-10-04")
        #expect(body["format"] as? String == "pdf")
        #expect(body["locale"] as? String == "en")
    }
}

// MARK: samples

func decode<T: Decodable>(_ type: T.Type, _ text: String) throws -> T {
    try APICoding.decoder().decode(T.self, from: Data(text.utf8))
}

enum Samples {
    static let quick = #"{"fields":["count","item"],"kind":"last_items","text_en":"Only {count} {item} left, on offer until they're gone!","text_he":"נשארו רק {count} {item}, מבצע עד שייגמר!"}"#

    static let features = """
    [{"config":{},"description_en":null,"description_he":null,"enabled":true,"group":"services","icon":"map-pinned","key":"chain","kind":"builtin","label_en":"Chain","label_he":"רשת","placement":"office","position":1},
     {"config":{},"description_en":null,"description_he":null,"enabled":true,"group":"services","icon":"f","key":"quotes","kind":"builtin","label_en":"Quotes","label_he":"הצעות","placement":"office","position":2},
     {"config":{},"description_en":null,"description_he":null,"enabled":false,"group":"services","icon":"r","key":"invoicing","kind":"builtin","label_en":"Invoicing","label_he":"חשבוניות","placement":"both","position":3}]
    """

    static let notifications = """
    {"items":[
      {"body_en":"Roses low at Ra'anana","body_he":"ורדים נגמרים ברעננה","created_at":"2026-10-04T06:00:00Z","id":"6f1d1c1e-0000-4000-8000-000000000001","kind":"alert","read":false,"severity":"warning","title_en":"Stock low","title_he":"מלאי נמוך","url":"/chain/transfers#x"},
      {"body_en":null,"body_he":null,"created_at":"2026-10-04T05:00:00Z","id":"6f1d1c1e-0000-4000-8000-000000000002","kind":"export","read":false,"severity":"info","title_en":"Export ready","title_he":"הדוח מוכן","url":"/exports"}
     ],"unread":2}
    """

    static let suggestion = """
    {"day":"2026-10-04","message_en":"Move 6 roses from Herzliya","message_he":"להעביר 6 ורדים מהרצליה","moves":[{"from_branch":"הרצליה","from_branch_id":"6f1d1c1e-0000-4000-8000-000000000013","km":4.2,"quantity":6,"source_remaining":20,"source_velocity":1.5,"surplus":9}],"need":6,"product":"ורדים","product_id":"6f1d1c1e-0000-4000-8000-000000000011","quantity":6,"to_branch":"רעננה","to_branch_id":"6f1d1c1e-0000-4000-8000-000000000012"}
    """

    static let ruleType = """
    {"available":true,"channels":["inapp","push"],"dedup_minutes":240,"describe_en":"Stock low","describe_he":"מלאי נמוך","group":"stock","key":"stock_low","name_en":"Stock low","name_he":"מלאי נמוך",
     "params":[{"default":660,"key":"from_minute","kind":"minute","label_en":"Check from","label_he":"לבדוק החל מ-","max":1439,"min":0},
               {"default":5,"key":"min_units","kind":"int","label_en":"At most left","label_he":"נשארו לכל היותר","max":1000,"min":0}],
     "rebalance":true,"requires":[],"scopes":["business","branch"],"severity":"warning","wraps":null}
    """

    static func rule(enabled: Bool) -> String {
        """
        {"available":true,"channels":["inapp","push"],"dedup_minutes":240,"describe_en":"At most 5 left","describe_he":"נשארו 5 לכל היותר","enabled":\(enabled),"fired_7d":3,
         "id":"6f1d1c1e-0000-4000-8000-000000000021","name":null,"params":{"from_minute":660,"min_units":5},"position":1,"quiet_end":null,"quiet_start":null,
         "roles":["owner"],"scope_ids":[],"scope_kind":"business","severity":"warning","type":"stock_low"}
        """
    }

    static let broadcast = """
    {"ai_drafted":false,"audience":"all","body":"פתוחים היום עד 18:00","channels":["push","sms"],"created_at":"2026-10-04T06:30:00Z","demo":false,"id":"6f1d1c1e-0000-4000-8000-000000000071","kind":"custom","occasion_key":null,"product_ids":[],"send_at":"2026-10-04T08:30:00Z","sent_at":null,"stats":{"push":0,"recipients":0,"skipped":0,"sms":0,"whatsapp":0},"status":"scheduled","tag":null,"title":"","urgent":false,"url":null}
    """

    static let quoteCard = """
    {"change_request":null,"company_name":"מלון השרון","contact_name":"אורית","deposit_agorot":135000,"event_date":"2026-11-12","event_type":"wedding","id":"6f1d1c1e-0000-4000-8000-000000000031","number":12,"sent_at":"2026-10-01T08:00:00Z","status":"viewed","title":"חתונה בגן","total_agorot":450000,"updated_at":"2026-10-02T08:00:00Z","venue":"גן אירועים","viewed_at":"2026-10-02T08:00:00Z"}
    """

    static func quote(status: String) -> String {
        """
        {"accepted_at":null,"accepted_name":null,"change_request":null,"client_id":null,"company_name":"מלון השרון","company_vat_id":null,"contact_email":null,"contact_name":"אורית","contact_phone":"+972541234567",
         "created_at":"2026-10-01T08:00:00Z","delivery_fee_agorot":0,"deposit_agorot":135000,"deposit_document_id":null,"deposit_paid_at":null,"deposit_pct":30,"discount_agorot":0,"event_date":"2026-11-12","event_time":"18:00",
         "event_type":"wedding","events":[],"final_document_id":null,"has_signature":false,"id":"6f1d1c1e-0000-4000-8000-000000000031","intro":null,"lines":[{"description":"זר כלה","quantity":1,"total_agorot":450000,"unit_agorot":450000}],
         "link_expires_at":null,"locale":"he","net_agorot":384615,"number":12,"photos":[],"prices_include_vat":true,"public_path":null,"sent_at":null,"setup_fee_agorot":0,"status":"\(status)","terms":null,"title":"חתונה בגן",
         "total_agorot":450000,"updated_at":"2026-10-02T08:00:00Z","valid_until":null,"vat_agorot":65385,"vat_rate_bps":1700,"venue":"גן אירועים","viewed_at":null}
        """
    }

    static func invoice(status: String, phone: String? = "+972541234567") -> String {
        let phoneJSON = phone.map { "\"\($0)\"" } ?? "null"
        return """
        {"allocation_number":null,"allocation_required":false,"attempts":2,"branch_id":null,"branch_name":"רעננה","client_id":null,"created_at":"2026-10-04T06:30:00Z","credit_of_id":null,"credited_by_id":null,
         "customer_email":null,"customer_name":"יעל","customer_phone":\(phoneJSON),"customer_vat_id":null,"delivered_at":null,"delivery_channel":null,"demo":true,"doc_type":"invoice_receipt",
         "id":"6f1d1c1e-0000-4000-8000-000000000041","issue_date":"2026-10-04","issued_at":null,"last_error":"timeout","lines":[],"net_agorot":10000,"number":null,"payment_method":"card",
         "prices_include_vat":true,"provider":"demo","remarks":null,"source_id":"x","source_type":"pos_sale","status":"\(status)","total_agorot":11700,"vat_agorot":1700,"vat_rate_bps":1700}
        """
    }

    static func subscription() -> String {
        """
        {"address":null,"anchor_date":"2026-10-02","cancel_reason":null,"cancelled_at":null,"card_message":null,"client_id":"6f1d1c1e-0000-4000-8000-000000000052","company_name":"משרדי אלון","created_at":"2026-09-01T08:00:00Z",
         "customer_name":"דנה","customer_phone":null,"frequency":"weekly","fulfilment":"delivery","id":"6f1d1c1e-0000-4000-8000-000000000051","invoice_email":null,"invoice_name":null,"invoice_tax_id":null,"monthly_agorot":52000,
         "name":"זר שבועי","next":[{"day":"2026-10-04","order_id":"6f1d1c1e-0000-4000-8000-000000000053","reason":null,"state":"ordered"},{"day":"2026-10-09","order_id":null,"reason":null,"state":"planned"}],
         "paused_until":null,"payment_mode":"later","place":"","plan_id":null,"price_agorot":12000,"status":"active","weekday":5}
        """
    }

    static let subStats = """
    {"active":4,"cancelled_30d":0,"churn_30d":0.0,"failed":[],"mrr_agorot":52000,"new_30d":1,"paused":0,"upcoming":[]}
    """

    static let giftCard = """
    {"activated_at":"2026-10-04T06:30:00Z","balance_agorot":20000,"buyer_name":null,"created_at":"2026-10-04T06:30:00Z","expires_on":"2031-10-04","id":"6f1d1c1e-0000-4000-8000-000000000081","initial_agorot":20000,"last4":"91XZ","message":null,"recipient_name":"נועה","reissued_from_id":null,"source":"office","status":"active","token":"t","void_reason":null,"voided_at":null}
    """

    static func commerce(on: Bool) -> String {
        """
        {"features":["wa_ordering"],"gift_expiry_years":5,"gift_max_agorot":100000,"gift_min_agorot":5000,"gift_presets":[10000,20000],"own_number":true,"sub_lead_days":2,"wa_confirm_by_reply":true,"wa_new_customers":true,"wa_ordering":\(on)}
        """
    }

    static let stallSetup = """
    {"changes":[],"closed_on_holidays":true,"enabled":true,"holidays":[],"live":{"on":false,"place":null,"started_at":null,"until":null},"places":[],"slots":[],
     "status":{"business":"פרחי השרון","closure":null,"current":{"ends_at":"2026-10-04T11:00:00Z","place":{"name":"שוק הכרמל"},"source":"special","starts_at":"2026-10-04T05:00:00Z"},"live":false,"next":null,"open":true,"today":[],"week":[]}}
    """

    static func exportJob(status: String) -> String {
        """
        {"created_at":"2026-10-04T06:30:00Z","error":null,"filename":null,"finished_at":null,"format":"pdf","id":"6f1d1c1e-0000-4000-8000-000000000091","kind":"cash_gaps","params":{},"size":null,"status":"\(status)"}
        """
    }
}

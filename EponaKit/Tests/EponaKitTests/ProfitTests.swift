import Foundation
import Testing
@testable import EponaKit

/// The profit calculator: its periods in Israel's calendar (mirrors `profit-logic.test.ts`), the
/// cost field, and the model against a canned API.
struct ProfitTests {
    private let today = LocalDate(year: 2026, month: 10, day: 6)

    @Test func periodsEndToday() {
        let t = ProfitLogic.range(.today, today: today)
        #expect(t.start == today && t.end == today)
        let w = ProfitLogic.range(.week, today: today)
        #expect(w.start == LocalDate(year: 2026, month: 9, day: 30) && w.end == today)
        let m = ProfitLogic.range(.month, today: today)
        #expect(m.start == LocalDate(year: 2026, month: 9, day: 7) && m.end == today)
        let tm = ProfitLogic.range(.thisMonth, today: today)
        #expect(tm.start == LocalDate(year: 2026, month: 10, day: 1) && tm.end == today)
    }

    @Test func periodsCrossYearsAndUseJerusalemsDay() {
        let jan = LocalDate(year: 2027, month: 1, day: 3)
        #expect(ProfitLogic.range(.week, today: jan).start == LocalDate(year: 2026, month: 12, day: 28))
        #expect(ProfitLogic.range(.thisMonth, today: jan).start == LocalDate(year: 2027, month: 1, day: 1))
        // 22:30Z on 31 Oct is already 1 Nov in Jerusalem (IST, UTC+2).
        let late = APIDateTime.parse("2026-10-31T22:30:00Z")!
        let r = ProfitLogic.range(.thisMonth, now: late)
        #expect(r.start == LocalDate(year: 2026, month: 11, day: 1) && r.end == LocalDate(year: 2026, month: 11, day: 1))
    }

    @Test func costFieldMirrorsTheWeb() {
        #expect(ProfitLogic.costEdit("4.5", saved: nil) == ProfitCostEdit(value: 450, invalid: false, changed: true))
        #expect(ProfitLogic.costEdit("4.50", saved: 450).changed == false)
        #expect(ProfitLogic.costEdit("", saved: 450) == ProfitCostEdit(value: nil, invalid: false, changed: true))
        #expect(ProfitLogic.costEdit("  ", saved: nil).changed == false)
        #expect(ProfitLogic.costEdit("abc", saved: 450) == ProfitCostEdit(value: nil, invalid: true, changed: false))
        #expect(ProfitLogic.costText(nil) == "")
        #expect(ProfitLogic.costText(400) == "4")
        #expect(ProfitLogic.costText(450) == "4.50")
        #expect(ProfitLogic.vatPercent(1800) == 18)
    }

    static let body = """
    {"start": "2026-09-07", "end": "2026-10-06", "vat_bps": 1800, "exempt": false,
     "totals": {"revenue_agorot": 11800, "vat_agorot": 1800, "net_revenue_agorot": 10000, "goods_agorot": 4000,
                "waste_agorot": 500, "labor_agorot": 2000, "expenses_agorot": 1000, "net_agorot": 2500,
                "units": 10, "margin_pct": 25.0, "per_unit_agorot": 250},
     "stands": [], "missing_cost": ["00000000-0000-0000-0000-00000000000b"],
     "products": [{"product_id": "00000000-0000-0000-0000-00000000000b", "name_he": "ורד", "name_en": "Rose",
                   "price_agorot": 1180, "cost_agorot": null, "units": 10, "avg_price_agorot": 1180,
                   "revenue_agorot": 11800, "net_revenue_agorot": 10000, "goods_agorot": 0, "waste_units": 0,
                   "waste_agorot": 0, "share_agorot": 3000, "net_agorot": 7000, "per_unit_agorot": 700}]}
    """

    @Test func summaryTilesAddUpTheCosts() throws {
        let out = try APICoding.decoder().decode(ProfitOut.self, from: Data(Self.body.utf8))
        // goods 4,000 + waste 500 + workers 2,000 + expenses 1,000; VAT apart.
        #expect(ProfitLogic.costs(out.totals) == 7500)
        let t = out.totals
        #expect(t.revenueAgorot - t.vatAgorot - ProfitLogic.costs(t) == t.netAgorot)
    }

    @Test func summaryAndBonusesDecode() throws {
        var obj = try #require(try JSONSerialization.jsonObject(with: Data(Self.body.utf8)) as? [String: Any])
        var totals = try #require(obj["totals"] as? [String: Any])
        totals["bonuses_agorot"] = 300
        obj["totals"] = totals
        obj["summary"] = ["revenue_agorot": 11800, "flowers_agorot": 3000, "wages_agorot": 2000, "bonuses_agorot": 300,
                          "expenses_agorot": 1000, "net_agorot": 5500, "worker_days": 2, "daily_wage_agorot": 35000]
        let out = try APICoding.decoder().decode(ProfitOut.self, from: JSONSerialization.data(withJSONObject: obj))
        let s = try #require(out.summary)
        #expect(s.revenueAgorot - s.flowersAgorot - s.wagesAgorot - s.bonusesAgorot - s.expensesAgorot == s.netAgorot)
        #expect(ProfitLogic.costs(out.totals) == 7800)
        // Older servers: no summary, no bonuses.
        let old = try APICoding.decoder().decode(ProfitOut.self, from: Data(Self.body.utf8))
        #expect(old.summary == nil && old.totals.bonusesAgorot == nil)
    }

    private static let rose = UUID(uuidString: "00000000-0000-0000-0000-00000000000b")!
    private static let tulip = UUID(uuidString: "00000000-0000-0000-0000-00000000000c")!
    private static let dana = UUID(uuidString: "7a100000-0000-4000-8000-000000000001")!
    private static let setup = """
    {"products": [{"product_id": "00000000-0000-0000-0000-00000000000b", "name_he": "ורד", "name_en": "Rose",
                   "price_agorot": 1500, "cost_agorot": 600},
                  {"product_id": "00000000-0000-0000-0000-00000000000c", "name_he": "צבעוני", "name_en": "Tulip",
                   "price_agorot": 2000, "cost_agorot": null}],
     "daily_wage_agorot": 0,
     "workers": [{"worker_id": "7a100000-0000-4000-8000-000000000001", "name": "דנה", "daily_wage_agorot": 40000}],
     "can_set_prices": true}
    """

    @Test func priceListSendsOnlyChanges() throws {
        let s = try APICoding.decoder().decode(ProfitSetupOut.self, from: Data(Self.setup.utf8))
        let same = ProfitLogic.priceListItems(s.products, prices: [Self.rose: "15"], costs: [Self.rose: "6"], canSetPrices: true)
        #expect(same.items.isEmpty && same.invalid.isEmpty)
        let r = ProfitLogic.priceListItems(
            s.products, prices: [Self.rose: "16.5", Self.tulip: "20"], costs: [Self.rose: "", Self.tulip: "8"], canSetPrices: true)
        #expect(r.items == [
            PriceListItemIn(productId: Self.rose, priceAgorot: 1650, costAgorot: nil, clearCost: true),
            PriceListItemIn(productId: Self.tulip, priceAgorot: nil, costAgorot: 800),
        ])
        // A blank price is not an amount; without the right to set prices they're ignored.
        #expect(ProfitLogic.priceListItems(s.products, prices: [Self.rose: ""], costs: [:], canSetPrices: true).invalid == [Self.rose])
        #expect(ProfitLogic.priceListItems(s.products, prices: [Self.rose: "99"], costs: [:], canSetPrices: false).items.isEmpty)
    }

    @Test func wagesSuggest350AndBlankMeansTheBusinesss() throws {
        let s = try APICoding.decoder().decode(ProfitSetupOut.self, from: Data(Self.setup.utf8))
        #expect(ProfitLogic.dailyWageText(0) == "350")
        #expect(ProfitLogic.dailyWageText(32_000) == "320")
        let body = try #require(ProfitLogic.wages(business: "350", workers: s.workers, typed: [Self.dana: " "]))
        #expect(body.dailyWageAgorot == 35_000)
        #expect(body.workers == [WageWorkerIn(workerId: Self.dana, dailyWageAgorot: nil)])
        #expect(ProfitLogic.wages(business: "", workers: s.workers, typed: [:]) == nil)
        let kept = try #require(ProfitLogic.wages(business: "350", workers: s.workers, typed: [:]))
        #expect(kept.workers?.first?.dailyWageAgorot == 40_000)
    }

    @Test @MainActor func setupModelSavesThePriceListAndWages() async throws {
        let transport = MockTransport()
        transport.on("GET", "/v1/stall-ops/profit/setup", .json(200, Self.setup))
        transport.on("PUT", "/v1/stall-ops/profit/price-list", .json(200, Self.setup))
        transport.on("PUT", "/v1/stall-ops/profit/wages", .json(200, Self.setup))
        let model = ProfitSetupModel(api: makeClient(transport))
        await model.load()
        #expect(model.dailyWage == "350")
        #expect(model.prices[Self.rose] == "15" && model.costs[Self.tulip] == "")
        #expect(model.priceChanges.isEmpty)
        model.costs[Self.tulip] = "7"
        #expect(await model.savePrices())
        let sent = try #require(transport.requests(to: "/v1/stall-ops/profit/price-list").first)
        let items = json(sent)["items"] as? [[String: Any]]
        #expect(items?.count == 1)
        #expect(items?.first?["cost_agorot"] as? Int == 700)
        #expect(items?.first?["price_agorot"] == nil)

        model.workerWages[Self.dana] = ""
        #expect(await model.saveWages())
        let wages = try #require(transport.requests(to: "/v1/stall-ops/profit/wages").first)
        #expect(json(wages)["daily_wage_agorot"] as? Int == 35_000)
        let workers = json(wages)["workers"] as? [[String: Any]]
        #expect(workers?.first?["daily_wage_agorot"] is NSNull)
    }

    @Test @MainActor func modelLoadsThePeriodAndSavesACost() async throws {
        let transport = MockTransport()
        transport.on("GET", "/v1/stall-ops/profit", .json(200, Self.body))
        transport.on("PUT", "/v1/stall-ops/profit/costs", .json(200, #"{"updated": 1}"#))
        let model = ProfitModel(api: makeClient(transport), now: { fixedNow })
        #expect(model.period == .current)
        model.period = .month
        model.extraText = "150"
        await model.load()
        let profit = try #require(model.profit)
        #expect(profit.totals.netAgorot == 2500)
        let query = try #require(transport.requests(to: "/v1/stall-ops/profit").last?.url)
        let items = URLComponents(url: query, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(items.first { $0.name == "start" }?.value == "2026-09-05")
        #expect(items.first { $0.name == "end" }?.value == "2026-10-04")
        #expect(items.first { $0.name == "extra_agorot" }?.value == "15000")
        #expect(!items.contains { $0.name == "branch_id" })

        let ok = await model.saveCost(profit.products[0], agorot: nil, locale: "he")
        #expect(ok)
        #expect(model.savedCost == "ורד")
        let sent = try #require(transport.requests(to: "/v1/stall-ops/profit/costs").first)
        let costs = json(sent)["costs"] as? [[String: Any]]
        #expect(costs?.count == 1)
        #expect(costs?.first?["cost_agorot"] is NSNull)
    }
}

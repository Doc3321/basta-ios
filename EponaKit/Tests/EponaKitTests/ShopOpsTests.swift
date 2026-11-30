import Foundation
import Testing
@testable import EponaKit

// The shop's back room (the web's `/shop/deliveries`, `/production`, `/shifts`, `/workers`,
// `/setup`): periods, the share text, gating and deep links, and the view models against a
// canned API.

private let noon: @Sendable () -> Date = { JerusalemTime.start(of: LocalDate(year: 2026, month: 11, day: 12)).addingTimeInterval(12 * 3600) }
private let shiftID = "5c000000-0000-4000-8000-000000000001"
private let workerID = UUID(uuidString: "6f1d0c4e-2b7a-4d8e-9a1b-3c5d7e9f1a2b")!

private func shiftJSON(closed: String? = nil, fixed: Bool = false, diff: String = "null") -> String {
    """
    {"id": "\(shiftID)", "branch_id": "7c000000-0000-4000-8000-000000000001", "client_uuid": "shift-1",
     "worker_id": "\(workerID.uuidString.lowercased())", "member_id": null, "person_name": "דנה",
     "opened_at": "2026-11-12T06:00:00Z", "closed_at": \(closed.map { "\"\($0)\"" } ?? "null"), "hours": 4.5,
     "opening_float_agorot": 20000, "counted_cash_agorot": null, "expected_cash_agorot": 45000,
     "difference_agorot": \(diff), "cash_agorot": 25000, "bit_agorot": 12000, "card_agorot": 0,
     "cash_refunds_agorot": 0, "sales": 14, "tips_agorot": 0, "fixed": \(fixed), "fix_note": \(fixed ? "\"שכחה\"" : "null")}
    """
}

@Suite("Shop back room")
@MainActor
struct ShopOpsTests {
    @Test func periodsEndTodayInJerusalem() {
        let today = LocalDate(year: 2026, month: 11, day: 12)
        #expect(ShopPeriod.range(.day, today: today, custom: (today, today)) == (today, today))
        #expect(ShopPeriod.range(.week, today: today, custom: (today, today)).start == LocalDate(year: 2026, month: 11, day: 6))
        #expect(ShopPeriod.range(.month, today: today, custom: (today, today)).start == LocalDate(year: 2026, month: 10, day: 14))
        let a = LocalDate(year: 2026, month: 11, day: 1)
        // Chosen dates in either order.
        #expect(ShopPeriod.range(.custom, today: today, custom: (today, a)) == (a, today))
    }

    @Test func shareTextAndFixRules() throws {
        let json = """
        [{"order_id": "5a000000-0000-4000-8000-000000000001", "number": 12, "status": "ready", "window_start": 540,
          "window_end": 600, "zone_name": null, "name": "יעל", "phone": "+972541234567", "address": "הרצל 5",
          "city": "נתניה", "gift": true, "recipient_name": "נועה", "recipient_phone": "+972527654321",
          "card_message": "מזל טוב", "notes": null, "items": "2 × ורד", "total_agorot": 18000,
          "payment_status": "paid", "payment_method": "online", "courier_worker_id": null, "courier_name": null}]
        """
        let rows = try decode([ShopDeliveryOut].self, json)
        #expect(rows[0].toName == "נועה")  // a gift goes to the recipient
        #expect(rows[0].fullAddress == "הרצל 5, נתניה")
        let text = ShopOpsLogic.shareText(rows, cardLabel: "ברכה")
        #expect(text.contains("#12"))
        #expect(text.contains("נועה"))
        #expect(text.contains("הרצל 5, נתניה"))
        #expect(text.contains("ברכה: מזל טוב"))
        #expect(!text.contains("יעל"))
        #expect(ShopOpsLogic.window(start: nil, end: 600) == nil)

        let shift = try decode(PosShiftOut.self, shiftJSON())
        #expect(!ShopOpsLogic.canFix(shift, closedAt: shift.openedAt.addingTimeInterval(3600), note: "  "))
        #expect(!ShopOpsLogic.canFix(shift, closedAt: shift.openedAt.addingTimeInterval(-60), note: "שכחה"))
        #expect(ShopOpsLogic.canFix(shift, closedAt: shift.openedAt.addingTimeInterval(3600), note: "שכחה"))
        #expect(ShopOpsLogic.differenceTone(0) == .success)
        #expect(ShopOpsLogic.differenceTone(-500) == .danger)
        #expect(ShopOpsLogic.differenceTone(300) == .warning)
        #expect(ShopOpsLogic.differenceTone(nil) == nil)
    }

    @Test func productionDefaultsToTomorrowAndSteps() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/shop/production", .json(200, """
        {"day": "2026-11-13", "orders": 3, "groups": [{"slot_key": "s1", "window_start": 540, "window_end": 600,
          "place": "נתניה", "total": 5, "rows": [{"product_id": "p1", "name": "ג׳חנון", "options_label": "עם ביצה",
          "quantity": 5, "orders": 3}]}], "totals": [{"product_id": "p1", "name": "ג׳חנון", "options_label": "עם ביצה",
          "quantity": 5, "orders": 3}]}
        """))
        let model = ProductionModel(api: makeClient(t), locale: "en", now: noon())
        #expect(model.day == LocalDate(year: 2026, month: 11, day: 13))
        await model.load()
        #expect(model.production?.groups.first?.rows.first?.quantity == 5)
        let q = try #require(t.requests(to: "/v1/shop/production").last?.url?.query)
        #expect(q.contains("day=2026-11-13") && q.contains("locale=en"))
        model.step(-1)
        #expect(model.day == LocalDate(year: 2026, month: 11, day: 12))
    }

    @Test func deliveriesFilterByCourier() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/shop/deliveries", .json(200, "[]"))
        let model = DeliveriesModel(api: makeClient(t), locale: "he", now: noon())
        model.courier = workerID
        await model.load()
        #expect(model.loaded && model.rows.isEmpty)
        let q = try #require(t.requests(to: "/v1/shop/deliveries").last?.url?.query)
        #expect(q.contains("worker_id=\(workerID.uuidString.lowercased())") && q.contains("locale=he"))
    }

    @Test func fixingAShiftReplacesItAndLeavesNow() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/shop/shifts", .json(200, "[\(shiftJSON())]"))
        t.on("GET", "/v1/shop/shifts/now", .json(200, "[\(shiftJSON())]"))
        t.on("POST", "/v1/shop/shifts/\(shiftID)/fix", .json(200, shiftJSON(closed: "2026-11-12T14:00:00Z", fixed: true, diff: "-500")))
        let model = ShopShiftsModel(api: makeClient(t), now: noon)
        await model.load()
        #expect(model.shifts?.count == 1 && model.onShift.count == 1)
        let range = try #require(t.requests(to: "/v1/shop/shifts").first?.url?.query)
        #expect(range.contains("start=2026-11-06") && range.contains("end=2026-11-12"))
        let shift = try #require(model.shifts?.first)
        #expect(!(await model.fix(shift, closedAt: shift.openedAt.addingTimeInterval(3600), countedAgorot: nil, note: " ")))
        #expect(t.requests(to: "/v1/shop/shifts/\(shiftID)/fix").isEmpty)
        #expect(await model.fix(shift, closedAt: shift.openedAt.addingTimeInterval(8 * 3600), countedAgorot: 44500, note: " שכחה "))
        let body = json(try #require(t.requests(to: "/v1/shop/shifts/\(shiftID)/fix").first))
        #expect(body["note"] as? String == "שכחה")
        #expect(body["counted_cash_agorot"] as? Int == 44500)
        #expect(model.shifts?.first?.fixed == true)
        #expect(model.onShift.isEmpty)
    }

    @Test func leaderboardOnlyForOwnersAndTheWorkerReport() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/shop/workers", .json(200, "[]"))
        t.on("GET", "/v1/shop/worker-report/leaderboard", .json(200, """
        {"start": "2026-11-06", "end": "2026-11-12", "rows": [{"kind": "worker", "id": "\(workerID.uuidString.lowercased())",
          "name": "דנה", "revenue_agorot": 120000, "sales": 30, "average_agorot": 4000, "items": 40, "hours": 20.5,
          "per_hour_agorot": 5853, "tips_agorot": 0, "voids": 1, "voided_agorot": 1500, "voids_done": 0, "refunds_done": 0,
          "cash_difference_agorot": -200, "commission_estimate_agorot": null, "wage_estimate_agorot": 82000}]}
        """))
        let manager = WorkerBoardModel(api: makeClient(t), showBoard: false, now: noon)
        await manager.load()
        #expect(manager.board == nil)
        #expect(t.requests(to: "/v1/shop/worker-report/leaderboard").isEmpty)
        let owner = WorkerBoardModel(api: makeClient(t), showBoard: true, now: noon)
        await owner.load()
        #expect(owner.board?.rows.first?.perHourAgorot == 5853)

        t.on("GET", "/v1/shop/worker-report", .json(200, """
        {"kind": "worker", "id": "\(workerID.uuidString.lowercased())", "name": "דנה", "revenue_agorot": 120000,
         "sales": 30, "average_agorot": 4000, "items": 40, "hours": 20.5, "per_hour_agorot": null, "tips_agorot": 0,
         "voids": 1, "voided_agorot": 1500, "voids_done": 0, "refunds_done": 0, "cash_difference_agorot": -200,
         "commission_estimate_agorot": null, "wage_estimate_agorot": null, "start": "2026-11-12", "end": "2026-11-12",
         "by_product": [{"name": "ורד", "quantity": 12, "revenue_agorot": 18000}],
         "by_day": [{"key": "2026-11-12", "revenue_agorot": 120000, "count": 30}], "shifts": [\(shiftJSON())]}
        """))
        let report = WorkerReportModel(api: makeClient(t), workerID: workerID, now: noon)
        report.period = .day
        await report.load()
        #expect(report.detail?.shifts.count == 1)
        let q = try #require(t.requests(to: "/v1/shop/worker-report").last?.url?.query)
        #expect(q.contains("worker_id=\(workerID.uuidString.lowercased())") && q.contains("start=2026-11-12"))
    }

    @Test func templatesInstallOnceAndSayWhenTheShopIsOff() async throws {
        let tpl = """
        {"key": "bouquet", "name_he": "זר בהרכבה", "name_en": "Build a bouquet", "description_he": "ד", "description_en": "d",
         "kind": "configurable", "category_he": "פרחים", "category_en": "Flowers", "recommended": %@, "options": 3,
         "preorder": false, "template": {}}
        """
        let list = "[\(tpl.replacingOccurrences(of: "%@", with: "false").replacingOccurrences(of: "bouquet", with: "jachnun")), \(tpl.replacingOccurrences(of: "%@", with: "true"))]"
        let t = MockTransport()
        t.on("GET", "/v1/shop/templates", .json(200, list))
        t.on("POST", "/v1/shop/templates/bouquet/install", .json(201, #"{"key": "bouquet", "product_id": "5d000000-0000-4000-8000-000000000001"}"#))
        let model = ShopTemplatesModel(api: makeClient(t))
        await model.load()
        #expect(model.ordered.map(\.key) == ["bouquet", "jachnun"])  // the business type's own first
        #expect(await model.install(model.ordered[0]))
        #expect(model.added?.key == "bouquet")

        t.on("POST", "/v1/shop/templates/jachnun/install", problem(409, "shop-unavailable"))
        #expect(!(await model.install(model.ordered[1])))
        #expect(model.unavailable && model.problem == nil)
        #expect(!(await model.install(model.ordered[0])))  // nothing more until the shop is on
    }

    @Test func hubGatingAndDeepLinks() {
        let owner = Capabilities(permissions: ["shop:read", "shop:manage"], role: "owner")
        let reader = Capabilities(permissions: ["shop:read"], role: "manager")
        let all = BusinessHub.entries(owner, features: ["shop", "pos"])
        #expect([HubEntry.deliveries, .production, .shopShifts, .shopWorkers, .shopSetup].allSatisfy(all.contains))
        // The till's screens need `pos`; the order screens `shop`.
        #expect(!BusinessHub.entries(owner, features: ["shop"]).contains(.shopShifts))
        #expect(!BusinessHub.entries(owner, features: ["pos"]).contains(.deliveries))
        // shop:read sees the run and the list, not the managers' screens.
        let read = BusinessHub.entries(reader, features: ["shop", "pos"])
        #expect(read.contains(.deliveries) && read.contains(.production))
        #expect(!read.contains(.shopShifts) && !read.contains(.shopWorkers) && !read.contains(.shopSetup))
        #expect(HubEntry.shopShifts.section == .operations)

        #expect(DeepLink.route(forWebPath: "/shop/deliveries") == .hub(.deliveries))
        #expect(DeepLink.route(forWebPath: "/en/shop/production?day=2026-11-13") == .hub(.production))
        #expect(DeepLink.route(forWebPath: "/shop/shifts") == .hub(.shopShifts))
        #expect(DeepLink.route(forWebPath: "/shop/workers") == .hub(.shopWorkers))
        #expect(DeepLink.route(forWebPath: "/shop/setup#loyalty") == .hub(.shopSetup))
        #expect(DeepLink.route(forWebPath: "/shop/workers/\(workerID.uuidString.lowercased())") == .shopWorker(workerID))
        #expect(DeepLink.route(forWebPath: "/shop/workers/not-an-id") == .hub(.shopWorkers))
        #expect(DeepLink.route(forWebPath: "/shop") == .orders)
    }
}

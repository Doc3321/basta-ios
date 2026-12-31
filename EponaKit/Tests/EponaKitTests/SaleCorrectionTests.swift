import Foundation
import Testing
@testable import EponaKit

/// Mirrors the web's `components/control/sale-edit-logic.test.ts`.
@Suite("Sale correction draft")
struct SaleEditLogicTests {
    static let rose = UUID(uuidString: "7b000000-0000-4000-8000-0000000000a1")!
    static let tulip = UUID(uuidString: "7b000000-0000-4000-8000-0000000000a2")!
    static let bouquet = SaleProductOut(id: UUID(uuidString: "7b000000-0000-4000-8000-0000000000a3")!, name: "זר", priceAgorot: 3000)

    static let roses = SaleLineSnapshot(line: 0, productId: rose, name: "ורד", quantity: 2, unitPriceAgorot: 1000, totalAgorot: 2000)

    func edit(quantity: Int? = nil, method: PayMethod = .cash, reason: String = "", amount: String = "",
              added: [SaleDraftAdded] = []) -> SaleDraft {
        var d = SaleEditLogic.draft(items: [Self.roses], method: .cash)
        if let quantity { d.lines[0].quantity = quantity }
        d.method = method
        d.reason = reason
        d.amount = amount
        d.added = added
        return d
    }

    @Test func twoRosesBecomeOne() {
        let d = edit(quantity: 1, reason: "נרשמו 2 במקום 1")
        #expect(SaleEditLogic.total(d) == 1000)
        #expect(SaleEditLogic.problem(d, saleMethod: .cash) == nil)
        let body = SaleEditLogic.editBody(d, clientUUID: "edit-1234")
        #expect(body.clientUuid == "edit-1234")
        #expect(body.lines == [SaleLineIn(line: 0, quantity: 1)])
        #expect(body.method == .cash)
        #expect(body.totalAgorot == nil)
        #expect(body.reason == "נרשמו 2 במקום 1")
    }

    @Test func asksForAReasonAChangeAndAnItem() {
        #expect(SaleEditLogic.problem(edit(), saleMethod: .cash) == .unchanged)
        #expect(SaleEditLogic.problem(edit(quantity: 1), saleMethod: .cash) == .reason)
        #expect(SaleEditLogic.problem(edit(quantity: 0, reason: "אין"), saleMethod: .cash) == .empty)
    }

    @Test func changingTheMethodOrAddingABouquet() {
        #expect(SaleEditLogic.problem(edit(method: .bit, reason: "שולם בביט"), saleMethod: .cash) == nil)
        let swapped = edit(quantity: 0, reason: "זר ולא ורדים",
                           added: [SaleDraftAdded(key: "a", productId: Self.tulip, name: "זר", quantity: 1, price: 3000)])
        #expect(SaleEditLogic.total(swapped) == 3000)
        #expect(SaleEditLogic.editBody(swapped, clientUUID: "e-123456").lines == [
            SaleLineIn(line: 0, quantity: 0),
            SaleLineIn(productId: Self.tulip, quantity: 1, unitPriceAgorot: 3000),
        ])
    }

    @Test func readsPricesTypedWithACommaOrAShekelSign() {
        #expect(SaleEditLogic.priceAgorot("12,5") == 1250)
        #expect(SaleEditLogic.priceAgorot("₪ 30") == 3000)
        #expect(SaleEditLogic.priceAgorot("") == nil)
        #expect(SaleEditLogic.priceAgorot("abc") == nil)
        #expect(SaleEditLogic.shekelsText(1250) == "12.5")
        #expect(SaleEditLogic.shekelsText(1205) == "12.05")
        #expect(SaleEditLogic.shekelsText(1000) == "10")
    }

    @Test func theAmountMayOnlyBeLowered() {
        #expect(SaleEditLogic.amountAgorot("15.5") == 1550)
        #expect(SaleEditLogic.amountAgorot("₪ 1,200") == 120_000)
        #expect(SaleEditLogic.amountAgorot("abc") == nil)
        let lower = edit(reason: "הנחה בפועל", amount: "15")
        #expect(SaleEditLogic.total(lower) == 1500)
        #expect(SaleEditLogic.editBody(lower, clientUUID: "e-123456").totalAgorot == 1500)
        #expect(SaleEditLogic.problem(edit(reason: "יותר", amount: "25"), saleMethod: .cash) == .amount)
    }

    @Test func aDiscountedLineKeepsItsShareOfTheDiscount() {
        let line = SaleLineSnapshot(line: 0, productId: Self.rose, name: "ורד", quantity: 4, unitPriceAgorot: 1000, totalAgorot: 3600)
        var d = SaleEditLogic.draft(items: [line], method: .cash)
        d.lines[0].quantity = 2
        #expect(SaleEditLogic.total(d) == 1800)
    }

    @Test func offersCashBitAndPayBoxCardOnlyWhenTheSaleAlreadyIs() {
        #expect(SaleEditLogic.methods(for: .cash) == [.cash, .bit, .paybox])
        #expect(SaleEditLogic.methods(for: .card) == [.cash, .bit, .paybox, .card])
        #expect(SaleEditLogic.ticketMethod(.card) == nil)
        #expect(SaleEditLogic.ticketMethod(.bit) == .bit)
    }

    @Test func aQuickReasonFillsAnEmptyReasonAndLeadsATypedOne() {
        let quick = ["אמצעי תשלום שגוי", "מחיר שגוי"]
        #expect(SaleEditLogic.pickReason("", text: "מחיר שגוי", quick: quick) == "מחיר שגוי")
        #expect(SaleEditLogic.pickReason("אמצעי תשלום שגוי", text: "מחיר שגוי", quick: quick) == "מחיר שגוי")
        #expect(SaleEditLogic.pickReason("הלקוח ביקש", text: "מחיר שגוי", quick: quick) == "מחיר שגוי. הלקוח ביקש")
        #expect(SaleEditLogic.pickReason("מחיר שגוי. הלקוח ביקש", text: "מחיר שגוי", quick: quick) == "מחיר שגוי. הלקוח ביקש")
    }

    @Test func swappingTheProduct() {
        let d = SaleEditLogic.swap(edit(reason: "זה היה זר"), line: 0, product: Self.bouquet, key: "k1")
        #expect(d.lines[0].quantity == 0)
        #expect(d.added == [SaleDraftAdded(key: "k1", productId: Self.bouquet.id, name: "זר", quantity: 2, price: 3000, replaces: 0)])
        #expect(SaleEditLogic.total(d) == 6000)
        #expect(SaleEditLogic.problem(d, saleMethod: .cash) == nil)
        #expect(SaleEditLogic.editBody(d, clientUUID: "e-123456").lines == [
            SaleLineIn(line: 0, quantity: 0),
            SaleLineIn(productId: Self.bouquet.id, quantity: 2, unitPriceAgorot: 3000),
        ])
        let back = SaleEditLogic.unswap(d, line: 0)
        #expect(back.lines[0].quantity == 2)
        #expect(back.added.isEmpty)
        // Swapping back to the recorded product is an undo.
        let undone = SaleEditLogic.swap(d, line: 0, product: SaleProductOut(id: Self.rose, name: "ורד", priceAgorot: 1000), key: "k2")
        #expect(undone.added.isEmpty)
    }

    @Test func theRequestSendsTheDetailsOrTheCancel() {
        let sale = UUID(uuidString: "7d000000-0000-4000-8000-000000000001")!
        let d = edit(quantity: 1, method: .card, reason: "נרשמו 2")
        let asked = SaleEditLogic.ticketSale(d, saleID: sale, cancel: false)
        #expect(asked.action == .edit)
        #expect(asked.method == nil)
        #expect(asked.lines == [SaleLineIn(line: 0, quantity: 1)])
        let cancel = SaleEditLogic.ticketSale(d, saleID: sale, cancel: true)
        #expect(cancel.action == .cancel)
        #expect(cancel.lines == nil)
    }
}

enum SaleSample {
    static let worker = "7e100000-0000-4000-8000-000000000001"
    static let saleID = "7d000000-0000-4000-8000-000000000001"

    static func sale(method: String = "cash", locked: Bool = false, lockedBy: String = "null", mustReport: Bool = false,
                     proof: String = "null", request: String = "null", status: String = "completed") -> String {
        """
        {"id":"\(saleID)","client_uuid":"sale-abc","sold_at":"2026-10-04T06:30:00Z","day":"2026-10-04",
         "branch_id":"7c000000-0000-4000-8000-000000000001","branch_name":"מחנה 80","worker_id":"\(worker)","worker_name":"דנה",
         "method":"\(method)","total_agorot":2000,"tip_agorot":0,
         "items":[{"line":0,"product_id":"7b000000-0000-4000-8000-0000000000a1","name":"ורד","quantity":2,"unit_price_agorot":1000,"total_agorot":2000,"added":false}],
         "status":"\(status)","proof_status":\(proof),"proof_review":null,"auto_verified":false,"corrected":false,"corrections":[],
         "locked":\(locked),"locked_by":\(lockedBy),"editable":\(!locked),"must_report":\(mustReport),"report_reasons":[],"request_status":\(request)}
        """
    }

    static func list(_ sales: String...) -> String {
        """
        {"day":"2026-10-04","count":\(sales.count),"total_agorot":2000,
         "products":[{"id":"7b000000-0000-4000-8000-0000000000a3","name":"זר","price_agorot":3000}],
         "sales":[\(sales.joined(separator: ","))]}
        """
    }

    static let report = """
    {"id":"7f500000-0000-4000-8000-000000000001","kind":"waste","status":"pending","worker_id":"\(worker)","worker_name":"דנה",
     "branch_id":"7c000000-0000-4000-8000-000000000001","branch_name":"מחנה 80","product_id":"7b000000-0000-4000-8000-0000000000a1",
     "product_he":"ורד","product_en":"Rose","product_photo_url":null,"quantity":3,"reason":"wilted","note":null,"photo_url":null,
     "created_at":"2026-10-04T06:00:00Z","decided_at":null,"decision_note":null}
    """

    static let ticket = """
    {"messages":[],"supply_request":null,"ticket":{"assignee_name":null,"assignee_user_id":null,"body":"x","branch_id":null,"branch_name":"מחנה 80",
     "can_close":false,"can_decide":false,"counted":null,"created_at":"2026-10-04T06:00:00Z","decided_at":null,"decided_by_name":null,
     "decision_note":null,"expected":null,"id":"7f600000-0000-4000-8000-000000000001","kind":"sale_edit","last_activity_at":"2026-10-04T06:00:00Z",
     "link_status":"pending","link_type":"sale_request","message_count":0,"opener_name":"דנה","opener_worker_id":null,"photo_url":null,
     "priority":"normal","product_en":null,"product_he":null,"product_id":null,"quantity":null,"sale_id":null,"status":"open",
     "stock_mode":null,"title":"","unread":false}}
    """
}

@MainActor
@Suite("Sale corrections and stock reports")
struct SaleCorrectionModelTests {
    @Test func managerListsTheDayAndCorrectsWithOneKeyAcrossRetries() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/stall-ops/sales", .json(200, SaleSample.list(SaleSample.sale())))
        t.on("POST", "/v1/stall-ops/sales/\(SaleSample.saleID)/edit", problem(409, "sale-day-locked"), .json(200, SaleSample.sale()))
        let api = makeClient(t)
        let list = EmployeeSalesModel(api: api, workerID: UUID(uuidString: SaleSample.worker)!)
        await list.load()
        let data = try #require(list.data)
        #expect(data.sales.count == 1)
        #expect(t.requests(to: "/v1/stall-ops/sales").first?.url?.query?.contains("worker_id=\(SaleSample.worker)") == true)

        let edit = SaleEditModel(api: api, sale: data.sales[0], products: data.products)
        #expect(!edit.canSave)
        edit.editor.setQuantity(line: 0, 1)
        edit.editor.pick(reason: "כמות שגויה", quick: ["כמות שגויה"])
        #expect(edit.canSave)
        #expect(await edit.save() == false)
        #expect(edit.dayLocked)
        #expect(await edit.save())
        let posts = t.requests(to: "/v1/stall-ops/sales/\(SaleSample.saleID)/edit")
        #expect(posts.count == 2)
        let first = json(posts[0]), second = json(posts[1])
        #expect(first["client_uuid"] as? String == second["client_uuid"] as? String)
        #expect(first["reason"] as? String == "כמות שגויה")
        let lines = try #require(first["lines"] as? [[String: Any]])
        #expect(lines.first?["quantity"] as? Int == 1)
        #expect(lines.first?["unit_price_agorot"] == nil)
    }

    /// Clearing the price field must not save the digit that was in it last.
    @Test func aClearedPriceIsNeverSaved() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/stall-ops/sales", .json(200, SaleSample.list(SaleSample.sale())))
        let api = makeClient(t)
        let list = EmployeeSalesModel(api: api, workerID: UUID(uuidString: SaleSample.worker)!)
        await list.load()
        let data = try #require(list.data)
        let editor = SaleDraftEditor(sale: data.sales[0], products: data.products)
        editor.pick(reason: "מחיר שגוי", quick: ["מחיר שגוי"])
        editor.setPrice(line: 0, text: "12.")
        #expect(editor.problem == nil)
        editor.setPrice(line: 0, text: "")
        #expect(editor.problem == .price)
        editor.setPrice(line: 0, text: String(repeating: "9", count: 30))
        #expect(editor.problem == .price)
        editor.setPrice(line: 0, text: "7")
        #expect(editor.problem == nil)
    }

    @Test func cancelNeedsAReason() async throws {
        let t = MockTransport()
        t.on("POST", "/v1/stall-ops/sales/\(SaleSample.saleID)/cancel", .json(200, SaleSample.sale(status: "cancelled")))
        let sale = try APICoding.decoder().decode(ManagedSaleOut.self, from: Data(SaleSample.sale().utf8))
        let cancel = SaleCancelModel(api: makeClient(t), sale: sale)
        #expect(!cancel.ready)
        cancel.pick(reason: "נרשמה פעמיים", quick: ["נרשמה פעמיים", "המכירה לא התקיימה"])
        #expect(await cancel.confirm())
        #expect(json(t.requests(to: "/v1/stall-ops/sales/\(SaleSample.saleID)/cancel")[0])["reason"] as? String == "נרשמה פעמיים")
    }

    @Test func theEmployeeReportsAMistakeAsARequest() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/station/sales", .json(200, SaleSample.list(SaleSample.sale(method: "bit", mustReport: true))))
        t.on("POST", "/v1/station/tickets", .json(201, SaleSample.ticket))
        let api = makeClient(t)
        let mine = MySalesModel(api: api)
        await mine.load()
        #expect(mine.owed == 1)
        let sale = try #require(mine.data?.sales.first)
        #expect(SaleRowLogic.canReport(sale))
        #expect(SaleRowLogic.missingPhoto(sale))

        let report = SaleReportModel(api: api, sale: sale, products: mine.data?.products ?? [])
        report.editor.draft.method = .cash
        report.editor.draft.reason = "שילם במזומן"
        #expect(report.ready)
        #expect(await report.send())
        let body = json(t.requests(to: "/v1/station/tickets")[0])
        #expect(body["kind"] as? String == "sale_edit")
        #expect(body["body"] as? String == "שילם במזומן")
        let asked = try #require(body["sale"] as? [String: Any])
        #expect((asked["sale_id"] as? String)?.lowercased() == SaleSample.saleID)
        #expect(asked["action"] as? String == "edit")
        #expect(asked["method"] as? String == "cash")

        // "נרשמה פעמיים": a cancel with its own reason.
        let twice = SaleReportModel(api: api, sale: sale, products: [])
        twice.cancel = true
        #expect(!twice.ready)
        twice.reason = "נרשמה פעמיים"
        #expect(await twice.send())
        let cancel = try #require(json(t.requests(to: "/v1/station/tickets")[1])["sale"] as? [String: Any])
        #expect(cancel["action"] as? String == "cancel")
        #expect(cancel["lines"] == nil)
    }

    @Test func lockedOrPendingSalesCantBeReported() throws {
        let locked = try APICoding.decoder().decode(ManagedSaleOut.self, from: Data(SaleSample.sale(locked: true, lockedBy: "\"station\"").utf8))
        #expect(!SaleRowLogic.canReport(locked))
        #expect(!SaleRowLogic.reopensInDayEnd(locked))
        let pending = try APICoding.decoder().decode(ManagedSaleOut.self, from: Data(SaleSample.sale(request: "\"pending\"").utf8))
        #expect(!SaleRowLogic.canReport(pending))
        let held = try APICoding.decoder().decode(ManagedSaleOut.self, from: Data(SaleSample.sale(mustReport: true, proof: "\"flagged\"").utf8))
        #expect(!SaleRowLogic.missingPhoto(held))
    }

    @Test func stockReportsAreApprovedWithANote() async {
        let t = MockTransport()
        t.on("GET", "/v1/stall-ops/stock-reports", .json(200, "[\(SaleSample.report)]"), .json(200, "[]"))
        t.on("POST", "/v1/stall-ops/stock-reports/7f500000-0000-4000-8000-000000000001/decide", .json(200, SaleSample.report))
        let model = StockReportsModel(api: makeClient(t))
        await model.load()
        #expect(model.pendingCount == 1)
        let report = model.reports![0]
        #expect(report.kind == .waste)
        #expect(report.product(locale: "en") == "Rose")
        model.notes[report.id] = "  ראיתי  "
        #expect(await model.decide(report, approve: true))
        let body = json(t.requests(to: "/v1/stall-ops/stock-reports/7f500000-0000-4000-8000-000000000001/decide")[0])
        #expect(body["approve"] as? Bool == true)
        #expect(body["note"] as? String == "ראיתי")
        #expect(model.pendingCount == 0)
        #expect(model.decided == true)
        #expect(t.requests(to: "/v1/stall-ops/stock-reports").first?.url?.query == "status=pending")
    }

    @Test func theRequestsQueueAsksForTheChosenStatus() async {
        let t = MockTransport()
        t.on("GET", "/v1/stall-ops/sale-corrections", .json(200, "[]"))
        t.on("POST", "/v1/stall-ops/sale-corrections/7f700000-0000-4000-8000-000000000001/decide", problem(409, "sale-request-decided"))
        let model = SaleCorrectionRequestsModel(api: makeClient(t))
        model.status = .approved
        await model.load()
        #expect(t.requests(to: "/v1/stall-ops/sale-corrections").first?.url?.query == "status=approved")
        #expect(model.requests?.isEmpty == true)
    }
}

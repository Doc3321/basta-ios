import CryptoKit
import Foundation
import Testing
@testable import EponaKit

enum StallSample {
    static let rose = "7b000000-0000-4000-8000-000000000001"
    static let bouquet = "7b000000-0000-4000-8000-000000000002"

    /// Issued 50 roses, sold 40 → 10 expected; bouquets 5 issued, 2 sold, 1 waste → 2 expected.
    static let station = """
    {"branch_id":"7c000000-0000-4000-8000-000000000001","branch_name":"חדרה","by_method":{"cash":40000,"bit":12000},
     "close":null,"day":"2026-10-04","discounts_count":1,
     "expenses":[{"amount_agorot":2000,"category":"שקיות","created_at":"2026-10-04T06:00:00Z","has_photo":true,"id":"7f100000-0000-4000-8000-000000000001","note":null}],
     "last_sale_at":"2026-10-04T06:20:00Z","left":12,"opening_float_agorot":10000,
     "products":[
      {"category":"פרחים","counted":null,"expected":10,"issued":50,"kind":"רד","missing":null,"name_en":"Red rose","name_he":"ורד אדום","product_id":"\(rose)","received":0,"returned":0,"sold":40,"supplied":50,"transfer_in":0,"transfer_out":0,"waste":0},
      {"category":"זרים","counted":null,"expected":2,"issued":5,"kind":"זר","missing":null,"name_en":"Bridal bouquet","name_he":"זר כלה","product_id":"\(bouquet)","received":0,"returned":0,"sold":2,"supplied":5,"transfer_in":0,"transfer_out":0,"waste":1}],
     "requests":[],"sales_agorot":52000,"sales_count":42,"shift_open":true,"sold":42,"station_id":"7f200000-0000-4000-8000-000000000001",
     "status":"open","supplied":55,"worker_id":"7a100000-0000-4000-8000-000000000001","worker_name":"דנה"}
    """

    static func close(missing: Int, cashGap: Int) -> String {
        """
        {"approved_at":null,"branch_id":"7c000000-0000-4000-8000-000000000001","branch_name":"חדרה","day":"2026-10-04",
         "expected":{"cash":48000,"bit":12000,"paybox":0,"card":0},"expenses_agorot":2000,"gaps":{"cash":\(cashGap),"bit":0,"paybox":0,"card":0},
         "id":"7f300000-0000-4000-8000-000000000001","missing_units":\(missing),"net_agorot":50000,"note":null,"photo_exif_at":null,
         "products":[{"category":null,"counted":7,"expected":10,"kind":null,"missing":3,"name_en":"Red rose","name_he":"ורד אדום","product_id":"\(rose)"}],
         "reopen_reason":null,"reopened_at":null,"reported":{"cash":\(48000 + cashGap),"bit":12000,"paybox":0,"card":0},"sales_agorot":52000,
         "scope":"station","station_id":"7f200000-0000-4000-8000-000000000001","status":"submitted","submitted_at":"2026-10-04T15:00:00Z",
         "till_photo_id":"7f400000-0000-4000-8000-000000000001","worker_id":"7a100000-0000-4000-8000-000000000001","worker_name":"דנה","z_photo_id":null}
        """
    }

    static func file(_ n: Int) -> String {
        #"{"content_type":"image/jpeg","filename":"photo.jpg","id":"7f40000\#(n)-0000-4000-8000-000000000001","purpose":"stall_photo","size":1200,"status":"pending","url":"/api/v1/files/x"}"#
    }

    static func proof(_ status: String) -> String {
        #"{"duplicate":false,"id":"7f500000-0000-4000-8000-000000000001","reasons":[],"sale_client_uuid":"sale-abc12345","status":"\#(status)"}"#
    }

    static func qr(_ status: String) -> String {
        """
        {"amount_agorot":4500,"client_uuid":"sale-qr123456","demo":true,"expires_at":"2026-10-04T06:50:00Z","id":"7f600000-0000-4000-8000-000000000001",
         "method":\(status == "paid" ? #""bit""# : "null"),"paid_at":\(status == "paid" ? #""2026-10-04T06:31:00Z""# : "null"),
         "pay_url":"https://flowers.eponaapp.com/pay/gateway/t","provider":"demo","sale_id":null,"status":"\(status)"}
        """
    }

    static func supply(_ id: Int, status: String = "pending", quantity: Int = 20) -> String {
        """
        {"approved_quantity":null,"branch_id":"7c000000-0000-4000-8000-000000000001","branch_name":"חדרה","created_at":"2026-10-04T06:00:00Z","day":"2026-10-04",
         "decided_at":null,"decision_note":null,"id":"7f70000\(id)-0000-4000-8000-000000000001","note":null,"product_id":"\(rose)","product_name":"ורד אדום",
         "quantity":\(quantity),"received_at":null,"received_quantity":null,"source_branch_id":null,"status":"\(status)","worker_id":"7a100000-0000-4000-8000-000000000001","worker_name":"דנה"}
        """
    }
}

func queue() -> OfflineQueue {
    OfflineQueue(storage: MemoryQueueStorage(), cipher: QueueCipher(key: SymmetricKey(size: .bits256)))
}

@Suite("Close of day math")
struct CloseMathTests {
    let rose = UUID(uuidString: StallSample.rose)!
    let bouquet = UUID(uuidString: StallSample.bouquet)!

    @Test func issuedFiftySoldFortyCountedSevenIsThreeMissing() {
        var lines = [
            CloseCountLine(productId: rose, name: "ורד אדום", expected: 10),
            CloseCountLine(productId: bouquet, name: "זר כלה", expected: 2),
        ]
        #expect(CloseMath.missingTotal(lines) == 0)  // pre-filled with what's expected
        lines[0].counted = 7
        lines[1].counted = 4  // two more bouquets than expected: never cancels the roses
        #expect(CloseMath.missingTotal(lines) == 3)
        #expect(CloseMath.shortages(lines).map(\.name) == ["ורד אדום"])
        #expect(lines[1].missing == -2)
    }

    @Test func cashExpectedIncludesTheFloatLessExpenses() {
        let expected = CloseMath.expected(sales: ["cash": 40000, "bit": 12000], floatAgorot: 10000, expensesAgorot: 2000)
        #expect(expected[.cash] == 48000)
        #expect(expected[.bit] == 12000)
        #expect(expected[.paybox] == 0 && expected[.card] == 0)
        let gaps = CloseMath.gaps(expected: expected, reported: [.cash: 47000, .bit: 12000])
        #expect(gaps[.cash] == -1000)
        #expect(CloseMath.kind(gaps[.cash]!) == .short)
        #expect(CloseMath.kind(gaps[.bit]!) == .even)
        #expect(CloseMath.kind(500) == .over)
        #expect(CloseMath.kind(-50, tolerance: 100) == .even)
        #expect(CloseMath.ordered(["card": 0, "cash": -1000, "bit": 200]).map(\.0) == [.cash, .bit])
    }
}

@Suite("Card is off at the till")
struct CardFlagTests {
    @Test func theTillOffersNoCardWhileItIsOff() {
        #expect(!PaymentFlags.cardEnabled)
        #expect(PayMethod.offered == [.cash, .bit, .paybox])
        // Old and replayed sales still decode.
        #expect(PayMethod(rawValue: "card") == .card)
    }
}

@Suite("כמה סה״כ הנחות: periods and bars")
struct DiscountsReportLogicTests {
    let today = LocalDate(year: 2026, month: 10, day: 9)

    @Test func periodsMatchTheWeb() {
        #expect(DiscountsLogic.range(.today, today: today) == (today, today))
        let y = LocalDate(year: 2026, month: 10, day: 8)
        #expect(DiscountsLogic.range(.yesterday, today: today) == (y, y))
        #expect(DiscountsLogic.range(.week, today: today).from == LocalDate(year: 2026, month: 10, day: 3))
        #expect(DiscountsLogic.range(.month, today: today).from == LocalDate(year: 2026, month: 10, day: 1))
        let from = LocalDate(year: 2026, month: 9, day: 1)
        #expect(DiscountsLogic.range(.custom, today: today, custom: (from, today)).from == from)
    }

    @Test func customPeriodsUpToAYear() {
        #expect(DiscountsLogic.days(from: LocalDate(year: 2026, month: 10, day: 1), to: today) == 9)
        #expect(DiscountsLogic.valid(from: LocalDate(year: 2025, month: 10, day: 9), to: today))
        #expect(!DiscountsLogic.valid(from: LocalDate(year: 2025, month: 10, day: 8), to: today))
        #expect(!DiscountsLogic.valid(from: today, to: LocalDate(year: 2026, month: 10, day: 1)))
    }

    @Test func barsAgainstTheLargest() {
        #expect(DiscountsLogic.bar(500, largest: 1000) == 0.5)
        #expect(DiscountsLogic.bar(1, largest: 100_000) == 0.02)
        #expect(DiscountsLogic.bar(0, largest: 1000) == 0)
    }
}

@Suite("Discounts with a reason")
struct DiscountTests {
    let reasons = [
        DiscountReason(key: "soldier", he: "חייל/ת", en: "Soldier"),
        DiscountReason(key: "other", he: "אחר", en: "Other", noteRequired: true),
    ]

    @Test func percentAndAmountAgainstTheListPrice() {
        let item = PosCatalogItem(productId: UUID(), nameHe: "זר", nameEn: "Bouquet", priceAgorot: 10000)
        #expect(DiscountRules.listPrice(item) == 10000)
        let d = DiscountRules.line(listPrice: 10000, unitPrice: 10000, quantity: 2, extra: 4000)
        #expect(d.amount == 4000 && d.pctBps == 2000)  // 20%
        #expect(DiscountRules.amount(lineAgorot: 20000, percent: 15) == 3000)
        #expect(DiscountRules.amount(lineAgorot: 999, percent: 150) == 999)
        // "Sell it for ₪150": ₪50 off a ₪200 line; never negative, never more than the line.
        #expect(DiscountRules.amount(lineAgorot: 20000, finalAgorot: 15000) == 5000)
        #expect(DiscountRules.amount(lineAgorot: 20000, finalAgorot: 25000) == 0)
        #expect(DiscountRules.amount(lineAgorot: 20000, finalAgorot: 0) == 20000)
        #expect(DiscountRules.maxAmount(lineAgorot: 20000, maxPct: 20) == 4000)
    }

    @Test func aSmallerSizeIsNotADiscount() {
        let small = ShopOptionGroupIn(key: "size", nameHe: "גודל", choices: [
            ShopChoiceIn(key: "s", nameHe: "קטן", deltaAgorot: -2000), ShopChoiceIn(key: "l", nameHe: "גדול", deltaAgorot: 3000),
        ], required: true)
        let item = PosCatalogItem(productId: UUID(), nameHe: "זר", nameEn: "", priceAgorot: 10000, options: [small])
        #expect(DiscountRules.listPrice(item) == 8000)
        var cart = Cart()
        cart.add(item, choices: ["size": ["s"]])
        #expect(cart.lines[0].discountPctBps == 0)
    }

    @Test func maxPercentAndReasonAreEnforced() {
        #expect(DiscountRules.issue(amount: 0, pctBps: 0, reason: nil, note: "", maxPct: 20) == nil)
        #expect(DiscountRules.issue(amount: 500, pctBps: 500, reason: nil, note: "", maxPct: 20) == .reasonRequired)
        #expect(DiscountRules.issue(amount: 500, pctBps: 500, reason: reasons[1], note: " ", maxPct: 20) == .noteRequired)
        #expect(DiscountRules.issue(amount: 500, pctBps: 2001, reason: reasons[0], note: "", maxPct: 20) == .overLimit(maxPct: 20))
        #expect(DiscountRules.issue(amount: 500, pctBps: 2000, reason: reasons[0], note: "", maxPct: 20) == nil)
        let damaged = DiscountReason(key: "damaged", he: "זר פגום", noLimit: true)
        #expect(DiscountRules.issue(amount: 500, pctBps: 6000, reason: damaged, note: "", maxPct: 20) == nil)
    }

    @Test func cartCarriesTheDiscountToTheSale() {
        let item = PosCatalogItem(productId: UUID(), nameHe: "זר", nameEn: "Bouquet", priceAgorot: 10000)
        var cart = Cart()
        cart.add(item)
        cart.add(item)
        let id = cart.lines[0].id
        cart.setDiscount(id, agorot: 3000, reason: "soldier", note: "  ")
        #expect(cart.totalAgorot == 17000)
        #expect(cart.discountAgorot == 3000)
        #expect(cart.lines[0].discountPctBps == 1500)
        #expect(!cart.qrAllowed)
        let sale = cart.saleItems(locale: .he)[0]
        #expect(sale.discountAgorot == 3000 && sale.discountReason == "soldier" && sale.discountNote == nil)
        cart.setQuantity(id, 1)
        #expect(cart.lines[0].discountAgorot == 3000)
        cart.setDiscount(id, agorot: 50000, reason: "soldier", note: nil)
        #expect(cart.lines[0].discountAgorot == 10000)  // never above the line
        cart.setDiscount(id, agorot: 0, reason: "soldier", note: nil)
        #expect(cart.saleItems(locale: .he)[0].discountReason == nil)
        #expect(cart.qrAllowed)
    }
}

@Suite("Codes and proof rules")
struct CodeTests {
    @Test func barcodeSkuAndQRFindTheProduct() {
        let id = UUID()
        let items = [
            PosCatalogItem(productId: id, nameHe: "ורד", nameEn: "Rose", priceAgorot: 1000, barcode: "7290000000017", sku: "ROSE-R"),
            PosCatalogItem(productId: UUID(), nameHe: "כרטיס", nameEn: "Card", priceAgorot: 500, barcode: "012345678905"),
        ]
        #expect(ProductCode.find("7290000000017", in: items)?.productId == id)
        #expect(ProductCode.find(" rose-r ", in: items)?.productId == id)
        #expect(ProductCode.find("epona:product:\(id.uuidString.lowercased())", in: items)?.productId == id)
        #expect(ProductCode.find("0012345678905", in: items)?.nameEn == "Card")  // EAN-13 of a UPC-A
        #expect(ProductCode.find("7290000000000", in: items) == nil)
        #expect(ProductCode.find("", in: items) == nil)
    }

    @Test func photoRequiredFollowsTheBusinessRules() {
        let rules = PosProofRulesOut(photoMethods: ["bit", "paybox"], cashThresholdAgorot: 50000)
        #expect(ProofRules.photoRequired(method: .bit, totalAgorot: 100, rules: rules))
        #expect(ProofRules.photoRequired(method: .paybox, totalAgorot: 100, rules: rules))
        #expect(!ProofRules.photoRequired(method: .card, totalAgorot: 100, rules: rules))
        #expect(!ProofRules.photoRequired(method: .cash, totalAgorot: 49999, rules: rules))
        #expect(ProofRules.photoRequired(method: .cash, totalAgorot: 50000, rules: rules))
        // No rules yet: Bit and PayBox still need their photo (the web's photoRequired).
        #expect(ProofRules.photoRequired(method: .bit, totalAgorot: 100, rules: nil))
        #expect(ProofRules.photoRequired(method: .paybox, totalAgorot: 100, rules: nil))
        #expect(!ProofRules.photoRequired(method: .cash, totalAgorot: 10_000_000, rules: nil))
        #expect(ProofBadge(.needsReview) == .review)
        #expect(!ProofBadge(.processing).isFinal && ProofBadge(.flagged).isFinal)
    }
}

@MainActor
@Suite("Employee station")
struct StationModelTests {
    @Test func phoneSignInIsTheSecondFactor() async {
        let t = MockTransport()
        t.on("POST", "/v1/station/auth/start", .json(202, #"{"expires_in":600,"sent":true}"#))
        t.on("POST", "/v1/station/auth/verify", .json(200, #"{"next":"/station"}"#))
        let employeeMe = Sample.ownerMe.replacingOccurrences(
            of: #""permissions":["chain:read","chain:manage","shop:read","shop:manage","pos:sell","ai:use","settings:manage"],"role":"owner""#,
            with: #""permissions":["pos:sell","station:self"],"role":"staff""#)
        t.on("GET", "/v1/auth/me", .json(200, employeeMe))
        let session = SessionModel(api: makeClient(t), store: MemorySecureStore())
        await session.startPhoneSignIn(phone: "054-111-1111")
        #expect(session.phoneCodeSent)
        await session.verifyPhoneSignIn(phone: "054-111-1111", code: "123 456")
        #expect(session.phase == .signedIn)
        #expect(session.capabilities.employee)
        #expect(json(t.requests(to: "/v1/station/auth/start")[0])["phone"] as? String == "0541111111")
        #expect(json(t.requests(to: "/v1/station/auth/verify")[0])["code"] as? String == "123456")
    }

    @Test func wasteWithAPhotoAndOfflineSupplyRequest() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/station", .json(200, StallSample.station))
        t.on("GET", "/v1/station/supply-requests", .json(200, "[]"))
        t.on("POST", "/v1/files", .json(201, StallSample.file(1)))
        t.on("POST", "/v1/station/waste", .json(200, StallSample.station))
        let q = queue()
        let model = StationModel(api: makeClient(t), queue: q)
        await model.load()
        #expect(model.station?.left == 12)
        #expect(model.products.first?.name(locale: "he") == "ורד אדום")
        let rose = UUID(uuidString: StallSample.rose)!
        #expect(await model.record(.waste, product: rose, quantity: 2, reason: "פרח פגום", note: "", photo: Data([0xFF, 0xD8, 0xFF])))
        let upload = try #require(t.requests(to: "/v1/files").first)
        #expect(upload.url?.query == "purpose=stall_photo")
        #expect(upload.value(forHTTPHeaderField: "content-type")?.hasPrefix("multipart/form-data; boundary=") == true)
        let waste = json(try #require(t.requests(to: "/v1/station/waste").first))
        #expect((waste["photo_id"] as? String)?.lowercased() == "7f400001-0000-4000-8000-000000000001")
        #expect(waste["reason"] as? String == "פרח פגום")
        #expect(waste["note"] == nil)

        t.setOffline(true)
        #expect(await model.requestSupply(product: rose, quantity: 20, note: nil))
        #expect(model.queuedWrites == 1)
        let queued = try #require(await q.all.first)
        #expect(queued.kind == .supply)
        t.setOffline(false)
        t.on("POST", "/v1/station/supply-requests", .json(201, StallSample.supply(1)))
        await model.load()
        #expect(model.queuedWrites == 0)
        let sent = t.requests(to: "/v1/station/supply-requests").filter { $0.httpMethod == "POST" }
        #expect(sent.count == 2)
        #expect(json(sent[0])["client_uuid"] as? String == json(sent[1])["client_uuid"] as? String)
    }

    @Test func closeMyDayPrefillsShowsGapsAndReplaysOffline() async throws {
        let station = try APICoding.decoder().decode(StationOut.self, from: Data(StallSample.station.utf8))
        let t = MockTransport()
        t.on("POST", "/v1/files", .json(201, StallSample.file(1)))
        let q = queue()
        let close = CloseDayModel(station: station, api: makeClient(t), queue: q, locale: .he)
        #expect(close.lines.map(\.counted) == [10, 2])
        #expect(close.missingUnits == 0)
        close.setCount(UUID(uuidString: StallSample.rose)!, 7)
        #expect(close.missingUnits == 3)
        #expect(close.expected[.cash] == 48000)  // 40000 cash + 10000 float − 2000 expense
        close.expenses.append(.init(amountAgorot: 1500, category: "קפה"))
        #expect(close.expected[.cash] == 46500)
        close.reported = [.cash: 46000, .bit: 12000]
        #expect(close.gaps[.cash] == -500)

        await close.attach(.till, jpeg: Data([1, 2, 3]), takenAt: fixedNow)
        #expect(close.till.fileID != nil)
        t.setOffline(true)
        await close.submit()
        #expect(close.phase == .queued)
        let queued = try #require(await q.all.first)
        #expect(queued.kind == .close && queued.id == close.clientUUID)

        t.setOffline(false)
        t.on("POST", "/v1/station/close", .json(200, StallSample.close(missing: 3, cashGap: -500)))
        _ = await q.flush(using: makeClient(t))
        let bodies = t.requests(to: "/v1/station/close").map(json)
        #expect(bodies.count == 2)
        #expect(bodies.allSatisfy { $0["client_uuid"] as? String == close.clientUUID })
        let body = bodies[1]
        #expect((body["counts"] as? [[String: Any]])?.first?["counted"] as? Int == 7)
        #expect((body["reported"] as? [String: Any])?["cash"] as? Int == 46000)
        #expect(body["photo_exif_at"] as? String == "2026-10-04T06:30:00.000Z")
        #expect((body["expenses"] as? [[String: Any]])?.first?["category"] as? String == "קפה")
    }

    /// Nothing typed for Bit, PayBox or card is "as recorded", never a missing day's Bit.
    @Test func blankMethodsCloseAsRecorded() async throws {
        let station = try APICoding.decoder().decode(StationOut.self, from: Data(StallSample.station.utf8))
        let t = MockTransport()
        t.on("POST", "/v1/station/close", .json(200, StallSample.close(missing: 0, cashGap: 0)))
        let close = CloseDayModel(station: station, api: makeClient(t), queue: queue(), locale: .he)
        #expect(close.cashUntyped)
        close.reported[.cash] = close.expected[.cash]
        #expect(!close.cashUntyped)
        #expect(close.gaps.values.allSatisfy { $0 == 0 })
        await close.submit()
        let body = json(try #require(t.requests(to: "/v1/station/close").first))
        let reported = try #require(body["reported"] as? [String: Any])
        #expect(reported["bit"] as? Int == close.expected[.bit])
        #expect(reported["cash"] as? Int == close.expected[.cash])
    }

    /// Sales kept on the phone go out before the close; while one can't, the close waits behind it.
    @Test func theCloseNeverOvertakesAWaitingSale() async throws {
        let station = try APICoding.decoder().decode(StationOut.self, from: Data(StallSample.station.utf8))
        let t = MockTransport()
        t.on("POST", "/v1/pos/sales", problem(503, "busy"), .json(201, "{}"))
        t.on("POST", "/v1/station/close", .json(200, StallSample.close(missing: 0, cashGap: 0)))
        let q = queue()
        try await q.enqueue(QueuedWrite(id: "sale-1", kind: .sale, method: .post, path: "/v1/pos/sales", body: Data("{}".utf8)))
        let close = CloseDayModel(station: station, api: makeClient(t), queue: q, locale: .he)
        await close.submit()
        #expect(close.phase == .queued)
        #expect(t.requests(to: "/v1/station/close").isEmpty)
        #expect(await q.all.map(\.kind) == [.sale, .close])

        _ = await q.flush(using: makeClient(t))
        #expect(await q.all.isEmpty)
        #expect(t.requests(to: "/v1/station/close").count == 1)
    }

    /// A close kept offline: refused later → back to the form with the reason; sent → its result.
    @Test func aWaitingCloseNeverStaysStuck() async throws {
        let station = try APICoding.decoder().decode(StationOut.self, from: Data(StallSample.station.utf8))
        let t = MockTransport()
        t.on("POST", "/v1/station/close", problem(409, "stand-day-closed"))
        let q = queue()
        let close = CloseDayModel(station: station, api: makeClient(t), queue: q, locale: .he)
        close.reported[.cash] = 12_300
        t.setOffline(true)
        await close.submit()
        #expect(close.phase == .queued)
        t.setOffline(false)
        await close.checkQueued()
        #expect(close.phase == .queued)
        _ = await q.flush(using: makeClient(t))
        await close.checkQueued()
        #expect(close.phase == .editing)
        #expect(close.problem?.problem?.key == "stand-day-closed")
        #expect(close.reported[.cash] == 12_300)
        #expect(await q.all.isEmpty)
    }

    @Test func boardShowsTheTopAndTheRowsNextToMine() {
        #expect(StallBoard.around(mine: 16, count: 40).map(\.index) == [0, 1, 2, 15, 16, 17])
        #expect(StallBoard.around(mine: 16, count: 40).map(\.gap) == [false, false, false, true, false, false])
        #expect(StallBoard.around(mine: 0, count: 2).map(\.index) == [0, 1])
        #expect(StallBoard.around(mine: nil, count: 9).map(\.index) == [0, 1, 2])
        #expect(StallBoard.around(mine: nil, count: 0).isEmpty)
    }

    @Test func closeOnlineShowsTheServersResult() async throws {
        let station = try APICoding.decoder().decode(StationOut.self, from: Data(StallSample.station.utf8))
        let t = MockTransport()
        t.on("POST", "/v1/station/close", .json(200, StallSample.close(missing: 3, cashGap: -500)))
        let close = CloseDayModel(station: station, api: makeClient(t), queue: queue(), locale: .he)
        await close.submit()
        guard case .done(let out) = close.phase else {
            Issue.record("expected done")
            return
        }
        #expect(out.missingUnits == 3)
        #expect(CloseMath.ordered(out.gaps).map(\.1) == [-500])
        #expect(out.products.first?.missing == 3)
    }
}

@MainActor
@Suite("Payment proof and Pay by QR")
struct PaymentModelTests {
    @Test func photoGoesUpWithTheSaleKeyAndTheBadgeFollowsTheCheck() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/pos/payment-proof/rules", .json(200, #"{"cash_threshold_agorot":null,"gallery_allowed":false,"gateway":"demo","gateway_demo":true,"gps_enabled":true,"photo_methods":["bit","paybox"]}"#))
        t.on("POST", "/v1/pos/payment-proofs", .json(201, StallSample.proof("processing")))
        t.on("GET", "/v1/pos/payment-proofs/sale-abc12345", .json(200, StallSample.proof("verified")))
        let model = PaymentProofModel(api: makeClient(t), queue: queue())
        await model.loadRules()
        #expect(model.needsPhoto(.bit, totalAgorot: 4500))
        #expect(!model.needsPhoto(.cash, totalAgorot: 4500))
        let badge = await model.attach(saleUUID: "sale-abc12345", jpeg: Data([1, 2, 3]), capturedAt: fixedNow, location: (32.1, 34.9, 15))
        #expect(badge == .checking)
        let req = try #require(t.requests(to: "/v1/pos/payment-proofs").first)
        let query = Dictionary(uniqueKeysWithValues: (URLComponents(url: req.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        #expect(query["sale_uuid"] == "sale-abc12345")
        #expect(query["source"] == "camera")
        #expect(query["captured_at"] == "2026-10-04T06:30:00.000Z")
        #expect(query["lat"] == "32.1" && query["accuracy_m"] == "15.0")
        #expect(String(data: req.httpBody ?? Data(), encoding: .isoLatin1)?.contains("name=\"file\"") == true)
        await model.watch("sale-abc12345", every: .milliseconds(1), attempts: 3)
        #expect(model.badges["sale-abc12345"] == .verified)
    }

    @Test func offlinePhotosWaitEncryptedAndResume() async throws {
        let t = MockTransport()
        let storage = MemoryQueueStorage()
        let q = OfflineQueue(storage: storage, cipher: QueueCipher(key: SymmetricKey(size: .bits256)))
        let model = PaymentProofModel(api: makeClient(t), queue: q)
        t.setOffline(true)
        let jpeg = Data("JPEGDATA-that-must-not-be-readable".utf8)
        #expect(await model.attach(saleUUID: "sale-abc12345", jpeg: jpeg, capturedAt: nil) == .queued)
        #expect(model.pending == 1)
        let sealed = try #require(storage.raw)
        #expect(sealed.range(of: jpeg) == nil)  // AES-GCM on disk, never the photo in clear
        // A second attempt for the same sale doesn't queue twice.
        _ = await model.attach(saleUUID: "sale-abc12345", jpeg: jpeg, capturedAt: nil)
        #expect(await q.all.count == 1)

        t.setOffline(false)
        t.on("POST", "/v1/pos/payment-proofs", .json(201, StallSample.proof("processing")))
        await model.flush()
        #expect(model.pending == 0)
        #expect(model.badges["sale-abc12345"] == .checking)
        let replay = try #require(t.requests(to: "/v1/pos/payment-proofs").last)
        #expect(replay.url?.query?.contains("sale_uuid=sale-abc12345") == true)
    }

    @Test func refusedPhotoIsShownNotQueued() async {
        let t = MockTransport()
        t.on("POST", "/v1/pos/payment-proofs", problem(409, "proof-reviewed"))
        let model = PaymentProofModel(api: makeClient(t), queue: queue())
        #expect(await model.attach(saleUUID: "sale-abc12345", jpeg: Data([1]), capturedAt: nil) == .refused)
        #expect(model.pending == 0)
        #expect(model.problem?.problem?.status == 409)
    }

    @Test func payByQRTurnsPaid() async throws {
        let t = MockTransport()
        t.on("POST", "/v1/pos/qr-checkouts", .json(201, StallSample.qr("pending")))
        t.on("GET", "/v1/pos/qr-checkouts/7f600000-0000-4000-8000-000000000001", .json(200, StallSample.qr("pending")), .json(200, StallSample.qr("paid")))
        let model = QrCheckoutModel(api: makeClient(t))
        var cart = Cart()
        cart.add(PosCatalogItem(productId: UUID(uuidString: StallSample.rose)!, nameHe: "ורד", nameEn: "Rose", priceAgorot: 4500))
        await model.start(items: cart.qrItems(locale: .he), branch: nil, shift: "shift-abc12345", clientUUID: "sale-qr123456")
        #expect(model.status == .pending)
        #expect(model.payURL?.host == "flowers.eponaapp.com")
        let body = json(try #require(t.requests(to: "/v1/pos/qr-checkouts").first))
        #expect(body["client_uuid"] as? String == "sale-qr123456")
        #expect((body["items"] as? [[String: Any]])?.first?["unit_price_agorot"] as? Int == 4500)
        await model.watch(every: .milliseconds(1))
        #expect(model.paid)
        #expect(t.requests(to: "/v1/pos/qr-checkouts/7f600000-0000-4000-8000-000000000001").count == 2)
    }
}

@MainActor
@Suite("Managers")
struct OpsModelTests {
    @Test func supplyQueueDecisions() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/stall-ops/supply-requests", .json(200, "[\(StallSample.supply(1)),\(StallSample.supply(2))]"))
        t.on("POST", "/v1/stall-ops/supply-requests/7f700001-0000-4000-8000-000000000001/decide", .json(200, StallSample.supply(1, status: "partial")))
        let ops = OpsModel(api: makeClient(t))
        await ops.loadSupply()
        #expect(ops.supply.count == 2)
        #expect(await ops.decide(try #require(ops.supply.first), quantity: 12))
        #expect(ops.supply.count == 1)
        let body = json(try #require(t.requests(to: "/v1/stall-ops/supply-requests/7f700001-0000-4000-8000-000000000001/decide").first))
        #expect(body["approved_quantity"] as? Int == 12)
        #expect(t.requests(to: "/v1/stall-ops/supply-requests").first?.url?.query == "status=pending")
    }

    @Test func branchCloseNeedsForceWhileStationsAreOpen() async {
        let t = MockTransport()
        t.on("POST", "/v1/stall-ops/closes/branch", problem(409, "stations-open"))
        let ops = OpsModel(api: makeClient(t))
        #expect(await ops.closeBranch(UUID()) == nil)
        #expect(ops.stationsOpen)
    }

    /// Yesterday's list closes yesterday, never today by default.
    @Test func branchCloseIsForTheDayOnTheScreen() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/stall-ops/closes", .json(200, "[]"))
        t.on("POST", "/v1/stall-ops/closes/branch", problem(409, "stations-open"))
        let ops = OpsModel(api: makeClient(t))
        await ops.showCloses(day: LocalDate("2026-10-03"))
        #expect(ops.closesLoaded)
        #expect(t.requests(to: "/v1/stall-ops/closes").first?.url?.query == "day=2026-10-03")
        _ = await ops.closeBranch(UUID())
        let body = json(try #require(t.requests(to: "/v1/stall-ops/closes/branch").first))
        #expect(body["day"] as? String == "2026-10-03")
    }

    /// The bulk approval covers the stand on the screen only.
    @Test func bulkApprovalKeepsTheStandFilter() async throws {
        let t = MockTransport()
        let stand = UUID()
        t.on("GET", "/v1/payment-proofs", .json(200, "[]"))
        t.on("GET", "/v1/payment-proofs/summary", .json(200, #"{"flagged":0,"needs_review":2,"awaiting_photo":0,"verified_today":0}"#))
        t.on("POST", "/v1/payment-proofs/review-bulk", .json(200, #"{"updated":2,"remaining":0}"#))
        let ops = OpsModel(api: makeClient(t))
        await ops.showProofs(.all, branch: stand)
        #expect(ops.proofFilter == .all)
        #expect(await ops.approveAllProofs(status: "needs_review", note: nil) == 2)
        let body = json(try #require(t.requests(to: "/v1/payment-proofs/review-bulk").first))
        #expect((body["branch_id"] as? String)?.lowercased() == stand.uuidString.lowercased())
    }

    @Test func liveTotalsSumRecordedAndGateway() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/payments/live-totals", .json(200, """
        {"amount_agorot":61000,"branches":[],"count":30,"day":"2026-10-04","flagged":1,"gateway_agorot":9000,
         "methods":[{"amount_agorot":40000,"channel":"recorded","count":20,"method":"cash"},{"amount_agorot":12000,"channel":"recorded","count":6,"method":"bit"},{"amount_agorot":9000,"channel":"gateway","count":4,"method":"bit"}],
         "workers":[]}
        """))
        let ops = OpsModel(api: makeClient(t))
        await ops.loadTotals()
        let rows = ops.totalsByMethod
        #expect(rows.map(\.method) == ["cash", "bit"])
        #expect(rows[1].amountAgorot == 21000 && rows[1].gatewayAgorot == 9000)
    }
}

@MainActor
@Suite("Account deletion")
struct AccountDeletionTests {
    @Test func ownerWithMembersIsShownTheSteps() async {
        let t = MockTransport()
        t.on("GET", "/v1/auth/account/deletion", .json(200, """
        {"allowed":false,"blockers":[{"business_id":"6f1d1c1e-0000-4000-8000-000000000001","business_name":"פרחי השרון","other_members":3,"reason":"other_members"}],
         "leaves":[],"platform_admin":false,"suspends":[]}
        """))
        let model = AccountDeletionModel(api: makeClient(t), hasPassword: true, hasSms: true)
        await model.load()
        #expect(!model.allowed)
        #expect(model.assessment?.blockers.first?.reason == .otherMembers)
        model.continueToVerify()
        #expect(model.phase == .review)
    }

    @Test func staffDeletesAfterAFreshCode() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/auth/account/deletion", .json(200, #"{"allowed":true,"blockers":[],"leaves":[{"business_id":"6f1d1c1e-0000-4000-8000-000000000001","business_name":"פרחי השרון","role":"staff"}],"platform_admin":false,"suspends":[]}"#))
        t.on("POST", "/v1/auth/mfa/sms/send", .json(200, #"{"expires_in":600,"phone_hint":"•••• 1111"}"#))
        t.on("POST", "/v1/auth/reverify", .json(204, ""))
        t.on("POST", "/v1/auth/account/delete", .json(200, #"{"businesses_left":1,"businesses_suspended":0,"deleted_at":"2026-10-04T06:30:00Z"}"#))
        let model = AccountDeletionModel(api: makeClient(t), hasPassword: false, hasSms: true)
        await model.load()
        model.continueToVerify()
        #expect(model.phase == .verify)
        await model.sendCode()
        #expect(model.smsHint == "•••• 1111")
        #expect(await model.confirm(code: "123-456", password: "ignored"))
        #expect(model.phase == .deleted)
        let reverify = json(try #require(t.requests(to: "/v1/auth/reverify").first))
        #expect(reverify["code"] as? String == "123456")
        #expect(reverify["password"] == nil)  // phone sign-in accounts have no password
        #expect(json(try #require(t.requests(to: "/v1/auth/account/delete").first))["confirm"] as? Bool == true)
    }
}

@MainActor
@Suite("Till: discounts, barcodes, Pay by QR receipt")
struct TillStallTests {
    func till(_ t: MockTransport) -> PosModel {
        t.on("GET", "/v1/shop/branches", .json(200, Sample.branches))
        t.on("GET", "/v1/pos/catalog", .json(200, Sample.catalog))
        t.on("GET", "/v1/pos/workers", .json(200, "[]"))
        t.on("GET", "/v1/pos/shifts/current", .json(200, "null"))
        t.on("GET", "/v1/stall-ops/discount-reasons", .json(200, #"{"max_pct":20,"reasons":[{"he":"חייל/ת","en":"Soldier","key":"soldier","note_required":false},{"he":"אחר","en":"Other","key":"other","note_required":true}]}"#))
        return PosModel(api: makeClient(t), queue: queue(), store: MemorySecureStore(), locale: { .he }, now: { fixedNow })
    }

    @Test func aDiscountNeedsAReasonWithinTheMaximum() async throws {
        let t = MockTransport()
        t.on("POST", "/v1/pos/sales", .json(201, Sample.sale))
        let pos = till(t)
        await pos.load()
        await pos.loadDiscountReasons()
        #expect(pos.maxDiscountPct == 20)
        let card = try #require(pos.items.last)
        pos.add(card)
        pos.add(card)
        let id = try #require(pos.cart.lines.first?.id)
        pos.cart.setDiscount(id, agorot: 300, reason: nil, note: nil)  // 30% of ₪10
        #expect(pos.discountIssue(pos.cart.lines[0]) == .reasonRequired)
        #expect(await pos.pay(.cash) == nil)
        #expect(pos.problem?.problem?.key == "discount-reason-required")
        #expect(t.requests(to: "/v1/pos/sales").isEmpty)

        pos.cart.setDiscount(id, agorot: 300, reason: "soldier", note: nil)
        #expect(pos.discountIssue(pos.cart.lines[0]) == .overLimit(maxPct: 20))
        pos.cart.setDiscount(id, agorot: 200, reason: "other", note: nil)
        #expect(pos.discountIssue(pos.cart.lines[0]) == .noteRequired)
        pos.cart.setDiscount(id, agorot: 200, reason: "other", note: "שבור בקצה")
        #expect(pos.discountsReady)
        _ = try #require(await pos.pay(.paybox))
        let body = json(try #require(t.requests(to: "/v1/pos/sales").first))
        #expect(body["method"] as? String == "paybox")
        let item = try #require((body["items"] as? [[String: Any]])?.first)
        #expect(item["discount_agorot"] as? Int == 200)
        #expect(item["discount_reason"] as? String == "other")
        #expect(item["discount_note"] as? String == "שבור בקצה")
    }

    @Test func scannedCodesAndAQRSaleReceipt() async throws {
        let t = MockTransport()
        let pos = till(t)
        await pos.load()
        #expect(pos.item(forCode: "epona:product:7b000000-0000-4000-8000-000000000002")?.nameEn == "Card")
        #expect(pos.item(forCode: "nope") == nil)
        pos.add(try #require(pos.items.last))
        let checkout = try APICoding.decoder().decode(QrCheckoutOut.self, from: Data(StallSample.qr("paid").utf8))
        let receipt = pos.completeQrSale(checkout)
        #expect(receipt.id == "sale-qr123456")
        #expect(receipt.method == .bit)
        #expect(receipt.totalAgorot == 4500)
        #expect(pos.cart.isEmpty)
        #expect(pos.lastReceipt?.id == receipt.id)
    }
}

import Foundation
import Testing
@testable import EponaKit

// The shop's back office: order actions, the board's fulfilment filter and bulk moves, the
// product form (→ `ShopProductIn`) and the setup forms.

private func decodeOrder(_ json: String) throws -> ShopOrderOut {
    try APICoding.decoder().decode(ShopOrderOut.self, from: Data(json.utf8))
}

private func paidOrder(status: String = "ready", gift: Bool = false) -> String {
    Sample.order(status: status)
        .replacingOccurrences(of: #""payment_status":"unpaid""#, with: #""payment_status":"paid""#)
        .replacingOccurrences(of: #""gift":false"#, with: gift ? #""gift":true"# : #""gift":false"#)
        .replacingOccurrences(of: #""recipient_phone":null"#, with: gift ? #""recipient_phone":"+972541112222""# : #""recipient_phone":null"#)
}

private let productJSON = """
{"active":true,"allergens":"גלוטן","archived":false,"availability":{"kind":"weekdays","ranges":[],"weekdays":[5,4]},
 "barcode":"7290000000001","category_id":null,"daily_stock":40,"description_en":"","description_he":"ג׳חנון ביתי",
 "hidden":false,"id":"6f1d1c1e-0000-4000-8000-000000000009","kind":"מאפה","lead_minutes":90,"loyalty":true,"max_per_order":6,
 "name_en":"Jachnun","name_he":"ג׳חנון",
 "options":[{"choices":[{"delta_agorot":0,"key":"c1","name_en":"","name_he":"בלי"},{"delta_agorot":300,"key":"c2","name_en":"","name_he":"ביצה"}],
   "key":"g1","max":null,"multi":false,"name_en":"","name_he":"תוספת","required":true}],
 "photos":[{"id":"6f1d1c1e-0000-4000-8000-000000000010","status":"ready","url":"https://x/p.jpg"}],
 "pos_section_id":null,"pos_sold_out":false,"position":3,"price_agorot":2500,"sku":"JCH-1","tags":"שישי"}
"""

private func product() throws -> ShopProductDetailOut {
    try APICoding.decoder().decode(ShopProductDetailOut.self, from: Data(productJSON.utf8))
}

@Suite("Shop orders: actions")
struct OrderActionsTests {
    @Test func paidAndRefundFollowThePaymentStatus() throws {
        let unpaid = try decodeOrder(Sample.order(status: "new"))
        #expect(OrderActions.canMarkPaid(unpaid))
        #expect(!OrderActions.canRefund(unpaid))
        let paid = try decodeOrder(paidOrder())
        #expect(!OrderActions.canMarkPaid(paid))
        #expect(OrderActions.canRefund(paid))
        let cancelled = try decodeOrder(Sample.order(status: "cancelled"))
        #expect(!OrderActions.canMarkPaid(cancelled))
    }

    @Test func cardIsOfferedOnlyWhenTheTillTakesIt() {
        #expect(OrderActions.paidMethods.contains(.cash))
        #expect(OrderActions.paidMethods.contains(.card) == PaymentFlags.cardEnabled)
        #expect(!OrderActions.paidMethods.contains(.paybox))
    }

    @Test func recipientMessageNeedsAnOpenGiftWithAPhone() throws {
        #expect(!OrderActions.canMessageRecipient(try decodeOrder(paidOrder())))
        #expect(OrderActions.canMessageRecipient(try decodeOrder(paidOrder(gift: true))))
        #expect(!OrderActions.canMessageRecipient(try decodeOrder(paidOrder(status: "completed", gift: true))))
        #expect(OrderActions.message("  ") == nil)
        #expect(OrderActions.message(String(repeating: "א", count: 501)) == nil)
        #expect(OrderActions.message(" נגיע ב-10 ") == "נגיע ב-10")
    }

    @Test func theNoteIsSentOnlyWhenItChanged() {
        #expect(OrderActions.notePatch(original: nil, edited: "  ") == nil)
        #expect(OrderActions.notePatch(original: "לצלצל", edited: "לצלצל ") == nil)
        #expect(OrderActions.notePatch(original: "לצלצל", edited: "")?.staffNote == "")
        #expect(OrderActions.notePatch(original: nil, edited: "בלי בצל")?.staffNote == "בלי בצל")
    }

    @Test func pickupHidesTheDeliveryColumn() throws {
        let pickup = try decodeOrder(Sample.order(status: "ready"))
        let delivery = try decodeOrder(Sample.order(status: "ready", fulfilment: "delivery"))
        #expect(OrderFulfilmentFilter.pickup.matches(pickup))
        #expect(!OrderFulfilmentFilter.pickup.matches(delivery))
        #expect(OrderFulfilmentFilter.delivery.matches(delivery))
        #expect(!OrderFulfilmentFilter.pickup.columns(OrderFlow.columns).contains(.outForDelivery))
        #expect(OrderFulfilmentFilter.all.columns(OrderFlow.columns) == OrderFlow.columns)
    }
}

@MainActor
@Suite("Shop orders: board and sheet")
struct OrderModelsTests {
    @Test func bulkMovesAndReloads() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/shop/orders", .json(200, "[\(Sample.order(status: "new", number: 12)),\(Sample.order(status: "preparing", number: 13))]"))
        t.on("POST", "/v1/shop/orders/bulk-status", .json(200, #"{"changed":["7e000000-0000-4000-8000-000000000013"],"skipped":["7e000000-0000-4000-8000-000000000012"]}"#))
        let board = OrdersBoardModel(api: makeClient(t), now: fixedNow)
        await board.load()
        let ids = Set(board.orders.map(\.id))
        let out = try #require(await board.bulk(ids, to: .ready))
        #expect(out.changed.count == 1)
        #expect(out.skipped.count == 1)
        #expect(board.bulkTarget == .ready)
        let body = try #require(t.requests(to: "/v1/shop/orders/bulk-status").first?.httpBody)
        let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(json["status"] as? String == "ready")
        #expect((json["order_ids"] as? [String])?.count == 2)
    }

    @Test func refundProviderFailureKeepsTheOrderPaid() async throws {
        let t = MockTransport()
        let id = "7e000000-0000-4000-8000-000000000012"
        t.on("GET", "/v1/shop/orders/\(id)", .json(200, paidOrder()))
        t.on("POST", "/v1/shop/orders/\(id)/refund", problem(502, "provider-error"))
        let model = OrderDetailModel(api: makeClient(t), orderID: try #require(UUID(uuidString: id)))
        await model.load()
        #expect(await model.refund() == false)
        #expect(model.refundProviderFailed)
        #expect(model.order?.paymentStatus == "paid")
    }

    @Test func markPaidUpdatesTheBoard() async throws {
        let t = MockTransport()
        let id = "7e000000-0000-4000-8000-000000000012"
        t.on("GET", "/v1/shop/orders", .json(200, "[\(Sample.order(status: "ready"))]"))
        // The action's answer has no history, so the sheet reads the order again.
        t.on("GET", "/v1/shop/orders/\(id)", .json(200, paidOrder()))
        t.on("POST", "/v1/shop/orders/\(id)/paid", .json(200, paidOrder()))
        let board = OrdersBoardModel(api: makeClient(t), now: fixedNow)
        await board.load()
        let model = OrderDetailModel(api: makeClient(t), orderID: try #require(UUID(uuidString: id)), board: board)
        #expect(await model.markPaid(.cash))
        #expect(board.orders.first?.paymentStatus == "paid")
        let body = try #require(t.requests(to: "/v1/shop/orders/\(id)/paid").first?.httpBody)
        #expect(String(decoding: body, as: UTF8.self).contains(#""method":"cash""#))
    }
}

@Suite("Product form")
struct ProductFormTests {
    @Test func roundTripKeepsEveryField() throws {
        let p = try product()
        let body = try ProductForm(product: p).build().get()
        #expect(body.nameHe == "ג׳חנון")
        #expect(body.priceAgorot == 2500)
        #expect(body.dailyStock == 40)
        #expect(body.maxPerOrder == 6)
        #expect(body.leadMinutes == 90)
        #expect(body.availability?.kind == .weekdays)
        #expect(body.availability?.weekdays == [4, 5])
        #expect(body.options?.first?.choices.last?.deltaAgorot == 300)
        #expect(body.options?.first?.required == true)
        // PUT replaces everything: what the sheet doesn't show goes back unchanged.
        #expect(body.sku == "JCH-1")
        #expect(body.barcode == "7290000000001")
        #expect(body.kind == "מאפה")
        #expect(body.position == 3)
        #expect(body.photoIds?.count == 1)
    }

    @Test func refusesWhatTheAPIWould() throws {
        var form = ProductForm(product: try product())
        form.priceText = "abc"
        #expect(form.issue == .priceInvalid)
        form.priceText = "25"
        form.dailyStockText = "-1"
        #expect(form.issue == .dailyStockInvalid)
        form.dailyStockText = ""
        form.maxPerOrderText = "0"
        #expect(form.issue == .maxPerOrderInvalid)
        form.maxPerOrderText = ""
        form.weekdays = []
        #expect(form.issue == .weekdaysEmpty)
        form.availability = .always
        form.options[0].choices[0].nameHe = " "
        #expect(form.issue == .choiceNameMissing)
        form.options[0].choices[0].nameHe = "בלי"
        form.options[0].choices[1].deltaText = "-2.5"
        #expect(form.issue == nil)
        #expect(try form.build().get().options?.first?.choices.last?.deltaAgorot == -250)
    }

    @Test func newKeysNeverRepeat() {
        var form = ProductForm()
        form.addOption()
        form.addOption()
        #expect(Set(form.options.map(\.key)).count == 2)
        form.options[0].addChoice()
        form.options[0].choices.remove(at: 0)
        form.options[0].addChoice()
        #expect(Set(form.options[0].choices.map(\.key)).count == form.options[0].choices.count)
    }

    @Test func theDraftFillsOnlyEmptyFields() {
        var form = ProductForm()
        form.nameHe = "שלי"
        form.priceText = "30"
        form.apply(ProductDraftOut(nameHe: "הצעה", nameEn: "Draft", descriptionHe: "תיאור", tags: "חדש"))
        #expect(form.nameHe == "שלי")
        #expect(form.nameEn == "Draft")
        #expect(form.descriptionHe == "תיאור")
        #expect(form.tags == "חדש")
        #expect(form.priceText == "30")
    }

    @Test func leadTimeIsHoursOnTheSheet() {
        #expect(FormNumber.hoursToMinutes("1.5") == 90)
        #expect(FormNumber.hoursToMinutes("2,5") == 150)
        #expect(FormNumber.hoursToMinutes("") == 0)
        #expect(FormNumber.hoursToMinutes("x") == nil)
        #expect(FormNumber.minutesToHours(90) == "1.5")
        #expect(FormNumber.minutesToHours(0) == "")
    }
}

@Suite("Shop setup")
struct ShopSetupTests {
    private let fulfilmentJSON = """
    {"locations":[{"active":true,"address":"הרצל 1","branch_id":null,"id":"6f1d1c1e-0000-4000-8000-000000000021","name_en":"","name_he":"החנות","notes":null,
       "slots":[{"active":true,"capacity":null,"end_minute":600,"id":"6f1d1c1e-0000-4000-8000-000000000022","start_minute":480,"weekdays":[]}]}],
     "sale_days":[{"closed":false,"cutoff_days_before":1,"cutoff_minute":1320,"id":"6f1d1c1e-0000-4000-8000-000000000023","label_en":null,"label_he":null,"on_date":null,"weekday":5}],
     "zones":[{"active":true,"areas":["תל אביב","רמת גן"],"branch_id":null,"fee_agorot":2000,"free_over_agorot":null,"id":"6f1d1c1e-0000-4000-8000-000000000024",
       "min_order_agorot":5000,"name_en":"","name_he":"מרכז","slots":[],"weekdays":[]}]}
    """

    @Test func fulfilmentKeepsIds() throws {
        let out = try APICoding.decoder().decode(ShopFulfilmentOut.self, from: Data(fulfilmentJSON.utf8))
        let body = try FulfilmentForm(out).build().get()
        #expect(body.locations?.first?.id == out.locations.first?.id)
        #expect(body.locations?.first?.slots?.first?.id == out.locations.first?.slots.first?.id)
        #expect(body.saleDays?.first?.weekday == 5)
        #expect(body.zones?.first?.areas == ["תל אביב", "רמת גן"])
        #expect(body.zones?.first?.feeAgorot == 2000)
        #expect(body.zones?.first?.freeOverAgorot == nil)
    }

    @Test func fulfilmentRefusesBadRows() throws {
        let out = try APICoding.decoder().decode(ShopFulfilmentOut.self, from: Data(fulfilmentJSON.utf8))
        var form = FulfilmentForm(out)
        form.places[0].slots[0].endMinute = 480
        #expect(form.issue == .slotTimesInvalid)
        form.places[0].slots[0].endMinute = 600
        form.places[0].slots[0].capacityText = "0"
        #expect(form.issue == .capacityInvalid)
        form.places[0].slots[0].capacityText = ""
        form.zones.append(ZoneRow())
        #expect(form.issue == .zoneNameMissing)
    }

    @Test func zoneAreasDropEmptyPieces() {
        var zone = ZoneRow()
        zone.areasText = "חיפה, , קריות,"
        #expect(zone.areas == ["חיפה", "קריות"])
    }

    @Test func loyaltyAmountRewardNeedsAnAmount() {
        var form = LoyaltyProgramIn()
        form.rewardKind = "amount"
        #expect(throws: SetupIssue.self) { try LoyaltyRules.build(form, amountText: "").get() }
        #expect((try? LoyaltyRules.build(form, amountText: "15").get())?.rewardAmountAgorot == 1500)
        form.rewardKind = "free_item"
        #expect((try? LoyaltyRules.build(form, amountText: "15").get())?.rewardAmountAgorot == nil)
    }

    @Test func payLaterMethodsKeepWhatIsChosen() {
        #expect(ShopSettingsRules.methods(selected: []).contains("cash"))
        #expect(ShopSettingsRules.methods(selected: ["paybox"]).contains("paybox"))
        #expect(ShopSettingsRules.toggled("bit", in: ["cash", "bit"]) == ["cash"])
    }

    @Test func clockMinutesRoundTrip() {
        #expect(ClockMinutes.minutes(ClockMinutes.date(510)) == 510)
        #expect(ClockMinutes.minutes(ClockMinutes.date(1320)) == 1320)
    }
}

@Suite("Shop deep links and the hub")
struct ShopDeepLinkTests {
    @Test func catalogAndSetupOpenNatively() {
        #expect(DeepLink.route(forWebPath: "/shop/catalog") == .hub(.catalog))
        #expect(DeepLink.route(forWebPath: "/shop/catalog?product=6f1d") == .hub(.catalog))
        #expect(DeepLink.route(forWebPath: "/en/shop/setup#loyalty") == .hub(.shopSetup))
        #expect(DeepLink.route(forWebPath: "/shop") == .orders)
    }

    @Test func catalogIsForShopManagers() {
        let owner = Capabilities(permissions: ["shop:read", "shop:manage"], role: "owner")
        let reader = Capabilities(permissions: ["shop:read"], role: "manager")
        #expect(BusinessHub.entries(owner, features: ["shop"]).contains(.catalog))
        #expect(!BusinessHub.entries(owner, features: ["pos"]).contains(.catalog))
        #expect(!BusinessHub.entries(reader, features: ["shop"]).contains(.catalog))
        #expect(HubEntry.catalog.section == .operations)
    }
}

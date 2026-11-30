import Foundation
import Testing
@testable import EponaKit

// WP2: the quote builder's totals and save, quote links, invoicing credentials (write-only),
// credit notes, subscription plans and run, gift card reissue, the WhatsApp simulator, coupons
// and the Pay by QR gateway.

@MainActor
@Suite("WP2: quotes, invoicing, subscriptions, payments")
struct WP2Tests {
    @Test func quoteTotalsMirrorTheServer() {
        let lines = [QuoteLineIn(description: "זר כלה", quantity: 2, unitAgorot: 45_000)]
        let inclusive = QuoteTotals.compute(lines: lines, delivery: 10_000, setup: 0, discount: 5_000, inclusive: true, rateBps: 1800, depositPct: 30)
        #expect(inclusive.lines == 90_000)
        #expect(inclusive.subtotal == 95_000)
        #expect(inclusive.total == 95_000)
        #expect(inclusive.net == 80_508)
        #expect(inclusive.vat == 14_492)
        #expect(inclusive.deposit == 28_500)
        let exclusive = QuoteTotals.compute(lines: lines, delivery: 0, setup: 0, discount: 0, inclusive: false, rateBps: 1800, depositPct: 30)
        #expect(exclusive.vat == 16_200)
        #expect(exclusive.total == 106_200)
        #expect(exclusive.deposit == 31_900)
        let exempt = QuoteTotals.compute(lines: lines, delivery: 0, setup: 0, discount: 100_000, inclusive: true, rateBps: 0, depositPct: 30)
        #expect(exempt.total == 0)
        #expect(QuoteTotals.depositOf(150, pct: 30) == 45)
    }

    @Test func quoteLinksOpenTheQuote() {
        let id = UUID(uuidString: "6F1D1C1E-0000-4000-8000-000000000031")!
        #expect(DeepLink.route(forWebPath: "/quotes/6f1d1c1e-0000-4000-8000-000000000031") == .quote(id))
        #expect(DeepLink.route(forWebPath: "/quotes/new") == .hub(.quotes))
        #expect(DeepLink.route(forWebPath: "/quotes") == .hub(.quotes))
    }

    @Test func builderValidatesAndCreatesWithTheTemplate() async throws {
        let t = MockTransport()
        t.on("POST", "/v1/quotes", .json(201, Samples.quote(status: "draft")))
        let model = QuoteBuilderModel(api: makeClient(t), today: LocalDate(year: 2026, month: 10, day: 4))
        #expect(await model.save() == nil)
        #expect(model.titleMissing)
        #expect(model.linesMissing)
        model.title = "חתונה בגן"
        model.contactPhone = "054-123-4567"
        model.lines = [DraftLine(description: "זר כלה", quantity: "2", price: "450"), DraftLine()]
        model.depositPct = "250"
        let out = await model.save()
        #expect(out != nil)
        let body = json(try #require(t.requests(to: "/v1/quotes").first))
        #expect(body["title"] as? String == "חתונה בגן")
        #expect(body["deposit_pct"] as? Int == 100)
        #expect(body["valid_until"] as? String == "2026-10-18")
        let lines = try #require(body["lines"] as? [[String: Any]])
        #expect(lines.count == 1)  // the empty line is dropped
        #expect(lines[0]["unit_agorot"] as? Int == 45_000)
    }

    @Test func invoicingCredentialsAreSentOnceAndForgotten() async throws {
        let t = MockTransport()
        t.on("PUT", "/v1/invoicing/credentials", .json(200, WP2Samples.invoicingSettings(connected: true)))
        let model = InvoicingSettingsModel(api: makeClient(t))
        model.provider = .morning
        model.key = "key-1234"
        #expect(!model.canConnect)  // Morning needs the secret too
        model.secret = "s3cret"
        let ok = await model.connect()
        #expect(ok)
        #expect(model.key.isEmpty)
        #expect(model.secret.isEmpty)
        #expect(model.settings?.connected == true)
        let body = json(try #require(t.requests(to: "/v1/invoicing/credentials").first))
        #expect(body["provider"] as? String == "morning")
        #expect(body["secret"] as? String == "s3cret")
    }

    @Test func creditNoteRules() throws {
        let doc = try APICoding.decoder().decode(InvoiceDocumentOut.self, from: Data(Samples.invoice(status: "issued").utf8))
        #expect(InvoiceDocRules.canCredit(doc, allowed: [.receipt, .creditNote]) == (doc.docType != .creditNote))
        #expect(!InvoiceDocRules.canCredit(doc, allowed: [.receipt]))
        #expect(InvoiceDocRules.manualTypes([.receipt, .creditNote]) == [.receipt])
    }

    @Test func runNowReportsTheCount() async {
        let t = MockTransport()
        t.on("POST", "/v1/subscriptions/run", .json(200, #"{"created":3,"failed":0}"#))
        t.on("GET", "/v1/subscriptions", .json(200, "[]"))
        t.on("GET", "/v1/subscriptions/stats", .json(200, Samples.subStats))
        t.on("GET", "/v1/subscription-plans", .json(200, "[]"))
        let model = SubscriptionsModel(api: makeClient(t))
        let ok = await model.runNow()
        #expect(ok)
        #expect(model.lastRun?.created == 3)
        #expect(model.plansLoaded)
    }

    @Test func reissueShowsTheNewCodeOnce() async {
        let t = MockTransport()
        t.on("POST", "/v1/gift-cards/6f1d1c1e-0000-4000-8000-000000000081/reissue", .json(200, #"{"card":\#(Samples.giftCard),"code":"EPNA-NEW1-CODE"}"#))
        t.on("GET", "/v1/gift-cards", .json(200, #"{"items":[\#(Samples.giftCard)],"stats":{"active":1,"outstanding_agorot":20000,"redeemed_agorot":0,"sold_agorot":20000}}"#))
        let model = GiftCardsModel(api: makeClient(t))
        await model.load()
        let ok = await model.reissue(model.cards[0], reason: "  ")
        #expect(ok)
        #expect(model.issued?.code == "EPNA-NEW1-CODE")
        model.forgetIssued()
        #expect(model.issued == nil)
    }

    @Test func simulatorAppendsTheExchange() async {
        let t = MockTransport()
        t.on("POST", "/v1/commerce/wa-ordering/simulate", .json(200, WP2Samples.simulated))
        let model = WaOrderingModel(api: makeClient(t))
        let ok = await model.simulate("  2 זרים לשישי  ", notOrder: "-")
        #expect(ok)
        #expect(model.chat.count == 2)
        #expect(model.chat[0].fromCustomer)
        #expect(model.chat[0].text == "2 זרים לשישי")
        #expect(model.chat[1].buttons == ["כן"])
        #expect(model.last?.outcome == "ready")
    }

    @Test func couponCodes() {
        #expect(CouponRules.validCode("SPRING-10"))
        #expect(!CouponRules.validCode("ab"))
        #expect(!CouponRules.validCode("קוד"))
        #expect(CouponRules.validPercent("100") == 100)
        #expect(CouponRules.validPercent("0") == nil)
    }

    @Test func gatewayFieldsAreWriteOnly() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/payments/gateway", .json(200, WP2Samples.gateway(connected: false)))
        t.on("PUT", "/v1/payments/gateway/credentials", .json(200, WP2Samples.gateway(connected: true)))
        let model = GatewayModel(api: makeClient(t))
        await model.load()
        model.choose(.grow)
        #expect(model.keys == ["user_id", "page_code"])
        model.fields = ["user_id": "u1"]
        #expect(!model.canSave)
        model.fields["page_code"] = " p2 "
        #expect(await model.save())
        #expect(model.fields.isEmpty)
        #expect(model.gateway?.connected == true)
        let body = json(try #require(t.requests(to: "/v1/payments/gateway/credentials").first))
        #expect((body["fields"] as? [String: String])?["page_code"] == "p2")
    }
}

enum WP2Samples {
    static func invoicingSettings(connected: Bool) -> String {
        """
        {"address":null,"allowed_doc_types":["receipt","tax_invoice","invoice_receipt","credit_note"],"auto_mode":"off","business_kind":"licensed","connected":\(connected),"credentials_hint":"••34","email":null,"footer_note":null,"last_test_at":null,"last_test_message":null,"last_test_ok":null,"legal_name":"פרחי השרון","phone":null,"prices_include_vat":true,"provider":"morning","rules":{"allocation_threshold_agorot":1000000,"next_threshold_agorot":null,"next_threshold_on":null,"vat_rate_bps":1800},"sandbox":false,"send_to_customer":true,"vat_id":"515151515"}
        """
    }

    static let simulated = """
    {"buttons":["כן"],"card_message":"","day":"2026-10-09","delivery_fee_agorot":0,"fulfilment":"pickup","lines":[{"line_total_agorot":30000,"name":"זר ורדים","options_label":"","quantity":2}],"outcome":"ready","parsed":{"address":"","card_message":"","date":"2026-10-09","fulfilment":"pickup","is_order":true,"items":[{"options":[],"phrase":"זרים","quantity":2}],"language":"he","place":"","time":""},"place":"הדוכן","reason":"","reply":"2 × זר ורדים, ₪300. לאשר?","subtotal_agorot":30000,"total_agorot":30000,"window_end":null,"window_start":null}
    """

    static func gateway(connected: Bool) -> String {
        """
        {"account_hint":\(connected ? "\"••p2\"" : "null"),"connected":\(connected),"demo":\(!connected),"last_test_at":null,"last_test_message":null,"last_test_ok":null,"provider":"\(connected ? "grow" : "demo")","required_fields":{"grow":["user_id","page_code"],"payplus":["api_key","secret_key","payment_page_uid"],"cardcom":["terminal_number","api_name"]},"sandbox":false}
        """
    }
}

import Foundation

// WP2: the quote builder, invoicing documents and settings, subscription plans, gift card
// reissue, the WhatsApp ordering simulator, the payments tabs and the Pay by QR gateway. Every
// path, body and answer as in `packages/api-client/openapi.json`.

extension API {
    // MARK: the quote builder (`quotes/router.py`; `shop:read` to read, `shop:manage` to write)

    public static func createQuote(_ body: QuoteCreateIn) -> Endpoint<QuoteOut> { .json(.post, "/v1/quotes", body) }
    /// Replaces every field of the quote (drafts, sent, viewed, declined and expired ones).
    public static func updateQuote(_ quote: UUID, _ body: QuoteIn) -> Endpoint<QuoteOut> {
        .json(.put, "/v1/quotes/\(id(quote))", body)
    }
    /// 204.
    public static func deleteQuote(_ quote: UUID) -> Endpoint<NoContent> { .init(.delete, "/v1/quotes/\(id(quote))") }
    public static func duplicateQuote(_ quote: UUID) -> Endpoint<QuoteOut> { .init(.post, "/v1/quotes/\(id(quote))/duplicate") }
    /// "Describe the event" (`quote_draft` credits; 402 `credits-exhausted`).
    public static func draftQuoteLines(_ body: QuoteDraftIn) -> Endpoint<QuoteDraftOut> { .json(.post, "/v1/quotes/draft", body) }
    public static func listQuoteTemplates() -> Endpoint<[QuoteTemplateOut]> { .init(.get, "/v1/quotes/templates") }
    public static func createQuoteTemplate(_ body: QuoteTemplateIn) -> Endpoint<QuoteTemplateOut> {
        .json(.post, "/v1/quotes/templates", body)
    }
    /// 204.
    public static func deleteQuoteTemplate(_ template: UUID) -> Endpoint<NoContent> {
        .init(.delete, "/v1/quotes/templates/\(id(template))")
    }
    public static func listQuoteCustomers(query: String?) -> Endpoint<[QuoteCustomerOut]> {
        let text = query?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return .init(.get, "/v1/quotes/customers", query: [q("q", text.isEmpty ? nil : text)].compactMap { $0 })
    }
    public static func listQuoteFulfilments(from: LocalDate? = nil, to: LocalDate? = nil) -> Endpoint<[QuoteFulfilmentOut]> {
        .init(.get, "/v1/quotes/fulfilments", query: [q("from", from), q("to", to)].compactMap { $0 })
    }
    /// The deposit or final document for an accepted quote (through the invoicing provider).
    public static func invoiceQuote(_ quote: UUID, _ body: QuoteInvoiceIn) -> Endpoint<QuoteOut> {
        .json(.post, "/v1/quotes/\(id(quote))/invoice", body)
    }
    /// The catalog for the builder's and the plan editor's product pickers (`ShopProductOut`, subset).
    public static func listCatalogProductsWP2() -> Endpoint<[WP2CatalogProduct]> { .init(.get, "/v1/shop/products") }

    // MARK: invoicing (`invoicing/router.py`; `payments:read`, writes `payments:manage`)

    public static func createInvoiceDocument(_ body: ManualDocumentIn) -> Endpoint<InvoiceDocumentOut> {
        .json(.post, "/v1/invoicing/documents", body)
    }
    public static func creditInvoiceDocument(_ doc: UUID, _ body: CreditIn) -> Endpoint<InvoiceDocumentOut> {
        .json(.post, "/v1/invoicing/documents/\(id(doc))/credit", body)
    }
    public static func getInvoicingSettings() -> Endpoint<InvoicingSettingsOut> { .init(.get, "/v1/invoicing/settings") }
    public static func updateInvoicingSettings(_ body: InvoicingSettingsIn) -> Endpoint<InvoicingSettingsOut> {
        .json(.put, "/v1/invoicing/settings", body)
    }
    /// Write-only: stored encrypted, never returned.
    public static func setInvoicingCredentials(_ body: InvoicingCredentialsIn) -> Endpoint<InvoicingSettingsOut> {
        .json(.put, "/v1/invoicing/credentials", body)
    }
    public static func clearInvoicingCredentials() -> Endpoint<InvoicingSettingsOut> { .init(.delete, "/v1/invoicing/credentials") }
    public static func testInvoicingConnection() -> Endpoint<ConnectionTestOut> { .init(.post, "/v1/invoicing/test-connection") }

    // MARK: subscription plans (`commerce/router.py`; `shop:read`, writes `shop:manage`)

    public static func listSubscriptionPlans() -> Endpoint<[SubPlanOut]> { .init(.get, "/v1/subscription-plans") }
    public static func createSubscriptionPlan(_ body: SubPlanIn) -> Endpoint<SubPlanOut> {
        .json(.post, "/v1/subscription-plans", body)
    }
    public static func updateSubscriptionPlan(_ plan: UUID, _ body: SubPlanIn) -> Endpoint<SubPlanOut> {
        .json(.patch, "/v1/subscription-plans/\(id(plan))", body)
    }
    /// 204: the plan is archived (its subscribers keep their subscriptions).
    public static func archiveSubscriptionPlan(_ plan: UUID) -> Endpoint<NoContent> {
        .init(.delete, "/v1/subscription-plans/\(id(plan))")
    }
    /// Creates the coming deliveries' orders now (the cron does it by itself too).
    public static func runSubscriptionCycles() -> Endpoint<SubRunOut> { .init(.post, "/v1/subscriptions/run") }

    // MARK: gift cards, WhatsApp ordering (`commerce/router.py`)

    /// The old code stops working; the balance moves to a new code, in this answer only.
    public static func reissueGiftCard(_ card: UUID, _ body: GiftReasonIn) -> Endpoint<GiftIssuedOut> {
        .json(.post, "/v1/gift-cards/\(id(card))/reissue", body)
    }
    /// The reply a customer would get (`wa_order_parse` credits); nothing is saved.
    public static func simulateWaOrder(_ body: WaSimulateIn) -> Endpoint<WaSimulateOut> {
        .json(.post, "/v1/commerce/wa-ordering/simulate", body)
    }

    // MARK: the payments tabs (`payments/router.py`, `sales`)

    public static func getSalesSummary(days: Int) -> Endpoint<SalesOut> {
        .init(.get, "/v1/sales/summary", query: [URLQueryItem(name: "days", value: String(days))])
    }
    public static func getChallengeLeaderboard(_ product: UUID) -> Endpoint<LeaderboardOut> {
        .init(.get, "/v1/challenges/\(id(product))/leaderboard")
    }
    public static func listCoupons() -> Endpoint<[CouponOut]> { .init(.get, "/v1/coupons") }
    public static func createCoupon(_ body: CouponIn) -> Endpoint<CouponOut> { .json(.post, "/v1/coupons", body) }
    public static func updateCoupon(_ coupon: UUID, _ body: CouponIn) -> Endpoint<CouponOut> {
        .json(.put, "/v1/coupons/\(id(coupon))", body)
    }
    public static func listSellableProducts() -> Endpoint<[ProductOut]> { .init(.get, "/v1/products") }

    // MARK: the Pay by QR gateway (`payment_proof/router.py`; `payments:manage`)

    public static func getPaymentGateway() -> Endpoint<GatewayOut> { .init(.get, "/v1/payments/gateway") }
    /// Write-only: stored encrypted, never returned.
    public static func setPaymentGatewayCredentials(_ body: GatewayCredentialsIn) -> Endpoint<GatewayOut> {
        .json(.put, "/v1/payments/gateway/credentials", body)
    }
    public static func clearPaymentGatewayCredentials() -> Endpoint<GatewayOut> {
        .init(.delete, "/v1/payments/gateway/credentials")
    }
    public static func testPaymentGateway() -> Endpoint<GatewayTestOut> { .init(.post, "/v1/payments/gateway/test") }
}

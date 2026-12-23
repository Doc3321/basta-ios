import Foundation

/// A file the API answers with raw bytes (a quote or invoice PDF, an export): the bytes and the
/// name to save them under.
public struct DownloadedFile: Sendable, Hashable {
    public let data: Data
    public let filename: String
    public let contentType: String?

    public init(data: Data, filename: String, contentType: String?) {
        self.data = data
        self.filename = filename
        self.contentType = contentType
    }

    /// `attachment; filename="quote-12.pdf"` → `quote-12.pdf`; the fallback otherwise. Only the
    /// last path component is kept, so a header can never point outside the temp folder.
    public static func filename(fromDisposition header: String?, fallback: String) -> String {
        guard let header, let range = header.range(of: "filename=") else { return fallback }
        var name = String(header[range.upperBound...])
        if let semicolon = name.firstIndex(of: ";") { name = String(name[..<semicolon]) }
        name = name.trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
        name = (name as NSString).lastPathComponent
        return name.isEmpty || name == "." || name == ".." ? fallback : name
    }
}

extension APIClient {
    /// Downloads a binary answer (PDF, XLSX, CSV) through the session.
    public func download(_ endpoint: Endpoint<NoContent>, fallbackName: String) async throws(APIError) -> DownloadedFile {
        let (data, response) = try await raw(request(for: endpoint))
        let name = DownloadedFile.filename(
            fromDisposition: response.value(forHTTPHeaderField: "content-disposition"), fallback: fallbackName)
        return DownloadedFile(data: data, filename: name, contentType: response.value(forHTTPHeaderField: "content-type"))
    }
}

extension API {
    // MARK: the business's features (`hub/router.py`)

    /// The business's type, for its layout.
    public static func getOnboarding() -> Endpoint<OnboardingOut> { .init(.get, "/v1/onboarding") }
    public static func listAppFeatures() -> Endpoint<[FeatureOut]> { .init(.get, "/v1/app-features") }

    // MARK: the bell (`ops_rules/router.py`)

    public static func listOpsNotifications(unreadOnly: Bool = false, limit: Int = 50) -> Endpoint<NotificationsOut> {
        .init(.get, "/v1/ops/notifications", query: [
            URLQueryItem(name: "unread_only", value: unreadOnly ? "true" : "false"),
            URLQueryItem(name: "limit", value: String(limit)),
        ])
    }
    public static func countOpsNotifications() -> Endpoint<UnreadOut> { .init(.get, "/v1/ops/notifications/unread") }
    public static func readOpsNotification(_ notification: UUID) -> Endpoint<NoContent> {
        .init(.post, "/v1/ops/notifications/\(id(notification))/read")
    }
    public static func readAllOpsNotifications() -> Endpoint<NoContent> { .init(.post, "/v1/ops/notifications/read-all") }
    /// The caller's unread critical alerts of the last day (the big red banner; any member).
    public static func listUrgentNotifications() -> Endpoint<UrgentOut> { .init(.get, "/v1/ops/notifications/urgent") }

    // MARK: smart transfers

    public static func listRebalanceSuggestions() -> Endpoint<RebalanceOut> { .init(.get, "/v1/ops/rebalance") }
    /// The server recomputes the suggestion first, so `quantity` can never exceed what the source
    /// can give now (409 `ops-suggestion-stale` when it isn't needed any more).
    public static func makeRebalanceTransfer(_ suggestion: SuggestionOut, quantity: Int? = nil) -> Endpoint<TransferOut> {
        .json(.post, "/v1/ops/rebalance/transfer", suggestion, query: [q("quantity", quantity)].compactMap { $0 })
    }
    public static func listOpsAlerts(openOnly: Bool = true, withTransfer: Bool = false) -> Endpoint<OpsAlertsOut> {
        .init(.get, "/v1/ops/alerts", query: [
            URLQueryItem(name: "open_only", value: openOnly ? "true" : "false"),
            URLQueryItem(name: "with_transfer", value: withTransfer ? "true" : "false"),
        ])
    }
    public static func transferFromOpsAlert(_ alert: UUID, _ body: TransferIn = TransferIn()) -> Endpoint<TransferOut> {
        .json(.post, "/v1/ops/alerts/\(id(alert))/transfer", body)
    }

    // MARK: supply split

    public static func splitOpsSupply(_ body: SupplyIn) -> Endpoint<SupplyPlanOut> { .json(.post, "/v1/ops/supply/split", body) }
    public static func listOpsSupplyPlans() -> Endpoint<SupplyPlansOut> { .init(.get, "/v1/ops/supply") }
    public static func applyOpsSupplyPlan(_ plan: UUID) -> Endpoint<SupplyPlanOut> { .init(.post, "/v1/ops/supply/\(id(plan))/apply") }

    // MARK: learned factors, rules

    public static func getOpsFactors() -> Endpoint<FactorsOut> { .init(.get, "/v1/ops/factors") }
    public static func listOpsRules() -> Endpoint<RulesOut> { .init(.get, "/v1/ops/rules") }
    public static func updateOpsRule(_ rule: UUID, _ body: RuleIn) -> Endpoint<RuleOut> {
        .json(.put, "/v1/ops/rules/\(id(rule))", body)
    }
    public static func createOpsRule(_ body: RuleIn) -> Endpoint<RuleOut> { .json(.post, "/v1/ops/rules", body) }
    /// 204.
    public static func deleteOpsRule(_ rule: UUID) -> Endpoint<NoContent> { .init(.delete, "/v1/ops/rules/\(id(rule))") }
    public static func previewOpsRule(_ body: PreviewIn) -> Endpoint<OpsPreviewOut> {
        .json(.post, "/v1/ops/rules/preview", body)
    }
    public static func runOpsRules() -> Endpoint<OpsRunOut> { .init(.post, "/v1/ops/rules/run") }

    // MARK: audit log and exports (`ops_rules/audit_router.py`)

    public static func listOpsAudit(
        action: String? = nil, branch: UUID? = nil, start: LocalDate? = nil, end: LocalDate? = nil,
        before: Date? = nil, limit: Int = 50
    ) -> Endpoint<OpsAuditOut> {
        .init(.get, "/v1/ops/audit", query: [
            q("action", action), q("branch_id", branch.map(id)), q("start", start), q("end", end),
            q("before", before.map(APIDateTime.format)), q("limit", limit),
        ].compactMap { $0 })
    }
    public static func listOpsExports() -> Endpoint<ExportJobsOut> { .init(.get, "/v1/ops/exports") }
    public static func createOpsExport(_ body: OpsExportIn) -> Endpoint<ExportJobOut> { .json(.post, "/v1/ops/exports", body) }
    public static func downloadOpsExport(_ job: UUID) -> Endpoint<NoContent> { .init(.get, "/v1/ops/exports/\(id(job))/file") }

    // MARK: broadcasts and the occasion calendar (`broadcasts/router.py`)

    public static func getBroadcastSetup() -> Endpoint<BroadcastSetupOut> { .init(.get, "/v1/broadcasts/setup") }
    public static func listBroadcasts() -> Endpoint<[BroadcastOut]> { .init(.get, "/v1/broadcasts") }
    public static func previewBroadcast(_ body: BroadcastIn) -> Endpoint<BroadcastPreviewOut> { .json(.post, "/v1/broadcasts/preview", body) }
    public static func createBroadcast(_ body: BroadcastIn) -> Endpoint<BroadcastOut> { .json(.post, "/v1/broadcasts", body) }
    public static func cancelBroadcast(_ broadcast: UUID) -> Endpoint<BroadcastOut> { .init(.post, "/v1/broadcasts/\(id(broadcast))/cancel") }
    public static func draftBroadcast(_ body: BroadcastDraftIn) -> Endpoint<BroadcastDraftOut> { .json(.post, "/v1/broadcasts/draft", body) }
    public static func listCampaigns() -> Endpoint<CampaignsOut> { .init(.get, "/v1/campaigns") }
    public static func dismissCampaign(_ key: String, _ body: DismissIn) -> Endpoint<NoContent> {
        .json(.post, "/v1/campaigns/\(key.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? key)/dismiss", body)
    }

    // MARK: where are we today (`stall/router.py`)

    public static func getStallSetup() -> Endpoint<StallSetupOut> { .init(.get, "/v1/stall") }
    public static func startStallLive(_ body: LiveIn) -> Endpoint<StallSetupOut> { .json(.post, "/v1/stall/live", body) }
    public static func stopStallLive() -> Endpoint<StallSetupOut> { .init(.delete, "/v1/stall/live") }
    public static func saveStallChange(_ body: ChangeIn) -> Endpoint<ChangeOut> { .json(.post, "/v1/stall/changes", body) }
    public static func deleteStallChange(_ change: UUID) -> Endpoint<NoContent> { .init(.delete, "/v1/stall/changes/\(id(change))") }

    // MARK: event quotes (`quotes/router.py`)

    public static func listQuotes() -> Endpoint<[QuoteCardOut]> { .init(.get, "/v1/quotes") }
    public static func getQuote(_ quote: UUID) -> Endpoint<QuoteOut> { .init(.get, "/v1/quotes/\(id(quote))") }
    public static func sendQuote(_ quote: UUID, _ body: QuoteSendIn) -> Endpoint<QuoteSendOut> {
        .json(.post, "/v1/quotes/\(id(quote))/send", body)
    }
    public static func moveQuote(_ quote: UUID, _ body: QuoteStatusIn) -> Endpoint<QuoteOut> {
        .json(.post, "/v1/quotes/\(id(quote))/status", body)
    }
    public static func getQuotePdf(_ quote: UUID) -> Endpoint<NoContent> { .init(.get, "/v1/quotes/\(id(quote))/pdf") }

    // MARK: invoices (`invoicing/router.py`)

    public static func listInvoiceDocuments(
        status: InvoiceStatus? = nil, docType: InvoiceDocType? = nil, start: LocalDate? = nil, end: LocalDate? = nil,
        search: String? = nil, limit: Int = 200
    ) -> Endpoint<InvoiceDocumentsOut> {
        let text = search?.trimmingCharacters(in: .whitespaces)
        return .init(.get, "/v1/invoicing/documents", query: [
            q("status", status?.rawValue), q("doc_type", docType?.rawValue), q("from", start), q("to", end),
            q("q", text?.isEmpty == false ? text : nil), q("limit", limit),
        ].compactMap { $0 })
    }
    public static func retryInvoiceDocument(_ doc: UUID) -> Endpoint<InvoiceDocumentOut> {
        .init(.post, "/v1/invoicing/documents/\(id(doc))/retry")
    }
    public static func resendInvoiceDocument(_ doc: UUID) -> Endpoint<InvoiceDocumentOut> {
        .init(.post, "/v1/invoicing/documents/\(id(doc))/resend")
    }
    public static func getInvoiceDocumentPdf(_ doc: UUID) -> Endpoint<NoContent> { .init(.get, "/v1/invoicing/documents/\(id(doc))/pdf") }

    // MARK: commerce plus (`commerce/router.py`)

    public static func getCommerceSettings() -> Endpoint<CommerceSettingsOut> { .init(.get, "/v1/commerce/settings") }
    public static func updateCommerceSettings(_ body: CommerceSettingsIn) -> Endpoint<CommerceSettingsOut> {
        .json(.put, "/v1/commerce/settings", body)
    }
    public static func listWaOrderDrafts(limit: Int = 50) -> Endpoint<[WaDraftOut]> {
        .init(.get, "/v1/commerce/wa-ordering/drafts", query: [URLQueryItem(name: "limit", value: String(limit))])
    }
    public static func listSubscriptions(status: String? = nil) -> Endpoint<[ShopSubscriptionOut]> {
        .init(.get, "/v1/subscriptions", query: [q("status", status)].compactMap { $0 })
    }
    public static func getSubscriptionStats() -> Endpoint<SubscriptionStatsOut> { .init(.get, "/v1/subscriptions/stats") }
    public static func actOnSubscription(_ sub: UUID, _ body: SubscriptionActionIn) -> Endpoint<ShopSubscriptionOut> {
        .json(.post, "/v1/subscriptions/\(id(sub))/actions", body)
    }
    public static func listGiftCards() -> Endpoint<GiftListOut> { .init(.get, "/v1/gift-cards") }
    public static func issueGiftCard(_ body: GiftIssueIn) -> Endpoint<GiftIssuedOut> { .json(.post, "/v1/gift-cards", body) }
    public static func lookupGiftCard(_ body: GiftCheckIn) -> Endpoint<GiftCheckOut> { .json(.post, "/v1/gift-cards/lookup", body) }
    public static func voidGiftCard(_ card: UUID, _ body: GiftReasonIn) -> Endpoint<GiftCardOut> {
        .json(.post, "/v1/gift-cards/\(id(card))/void", body)
    }
}

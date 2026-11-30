import Foundation

// Insights and decisions depth (WP4): briefing settings, filling stock from the forecast,
// re-fitting the learned factors, "worth ~₪X" estimates, dismissing a transfer alert, the full
// business backup, the device test push, and the broadcasts' opt-ins and sending rules.

extension API {
    // MARK: insights (`insights/router.py`)

    /// Who sees what, and the briefing settings (`settings`).
    public static func getInsightsSetup() -> Endpoint<InsightsSetupOut> { .init(.get, "/v1/insights/setup") }

    /// Owner (`settings:manage`): the briefing's time, channels, the AI sentence; the markdown
    /// rules go back unchanged.
    public static func saveInsightsSettings(_ body: InsightsSettingsIn) -> Endpoint<InsightsSettingsOut> {
        .json(.put, "/v1/insights/settings", body)
    }

    /// `shop:manage`: the day's recommended quantities become the shop's stock for that day
    /// (every branch, or one).
    public static func applyForecast(_ body: ApplyForecastIn) -> Endpoint<ApplyForecastOut> {
        .json(.post, "/v1/insights/forecast/apply", body)
    }

    // MARK: decisions (`decisions/router.py`)

    /// Up to 50 suggestions priced at once; the answer keeps the order asked.
    public static func estimateDecisions(_ body: DecisionEstimatesIn) -> Endpoint<DecisionEstimatesOut> {
        .json(.post, "/v1/decisions/estimates", body)
    }

    // MARK: operations (`ops_rules/router.py`, `audit_router.py`)

    /// Marks an alert handled (read + resolved); 204. Dismisses a raised transfer suggestion.
    public static func resolveOpsAlert(_ alert: UUID) -> Endpoint<NoContent> {
        .init(.post, "/v1/ops/alerts/\(id(alert))/resolve")
    }

    /// `chain:manage`: learn the factors again now (10 an hour per business).
    public static func fitOpsFactors() -> Endpoint<FactorsOut> { .init(.post, "/v1/ops/factors/fit") }

    /// Owner with a fresh second factor (403 `reverify-required`): every table of the business
    /// as CSV in one zip, built in the background (an `ops_export_jobs` row of kind
    /// `business_data`, listed with the other exports). 4 a day.
    public static func createBusinessBackup() -> Endpoint<ExportJobOut> { .init(.post, "/v1/ops/backup") }

    // MARK: push (`notifications/router.py`)

    /// Sends a test notification to the caller's devices; 404 when none is registered.
    public static func sendTestPush() -> Endpoint<PushTestOut> { .init(.post, "/v1/push/test") }

    // MARK: broadcasts (`broadcasts/router.py`)

    /// The customers and whether they agreed to get updates (`status`: opted_in, opted_out,
    /// none, all).
    public static func listBroadcastOptIns(query: String? = nil, status: String = "all") -> Endpoint<[BroadcastOptInRow]> {
        let trimmed = query?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return .init(.get, "/v1/broadcasts/optins", query: [
            q("q", trimmed.isEmpty ? nil : String(trimmed.prefix(80))),
            q("status", status),
        ].compactMap { $0 })
    }

    /// `clients:write`: records consent (with how it was given) or takes it back.
    public static func setBroadcastOptIn(_ client: UUID, _ body: BroadcastOptInIn) -> Endpoint<BroadcastOptInRow> {
        .json(.put, "/v1/broadcasts/optins/\(id(client))", body)
    }

    /// `settings:manage`: Shabbat mode and times, holidays, the SMS fallback.
    public static func saveBroadcastSettings(_ body: BroadcastSettingsIn) -> Endpoint<BroadcastSettingsOut> {
        .json(.put, "/v1/broadcasts/settings", body)
    }
}

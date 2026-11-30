import Foundation

/// Every live endpoint the business app calls, by its `operationId`. Paths are relative to
/// `https://app.<base>/api`.
public enum API {
    static func q(_ name: String, _ value: (any CustomStringConvertible)?) -> URLQueryItem? {
        value.map { URLQueryItem(name: name, value: $0.description) }
    }

    // MARK: auth (`app/modules/auth/router.py`)

    public static func getAuthOptions() -> Endpoint<AuthOptionsOut> { .init(.get, "/v1/auth/options") }
    public static func login(_ body: LoginIn) -> Endpoint<MeOut> { .json(.post, "/v1/auth/login", body) }
    /// Redeems the Google handoff code with the PKCE verifier; sets the session cookie.
    public static func exchangeNativeSignIn(_ body: NativeExchangeIn) -> Endpoint<MeOut> {
        .json(.post, "/v1/auth/native/exchange", body)
    }
    public static func signInWithApple(_ body: AppleSignInIn) -> Endpoint<MeOut> {
        .json(.post, "/v1/auth/apple", body)
    }
    public static func getMe() -> Endpoint<MeOut> { .init(.get, "/v1/auth/me") }
    public static func logout() -> Endpoint<NoContent> { .init(.post, "/v1/auth/logout") }
    public static func verifyMfa(_ body: MfaVerifyIn) -> Endpoint<MfaVerifyOut> {
        .json(.post, "/v1/auth/mfa/verify", body)
    }
    public static func sendSmsMfaCode() -> Endpoint<MfaSmsSentOut> { .init(.post, "/v1/auth/mfa/sms/send") }
    public static func startMfaSetup() -> Endpoint<MfaSetupOut> { .init(.post, "/v1/auth/mfa/setup") }
    public static func startSmsMfa(_ body: MfaPhoneIn) -> Endpoint<MfaSmsSentOut> {
        .json(.post, "/v1/auth/mfa/sms/setup", body)
    }
    public static func confirmSmsMfa(_ body: MfaPhoneConfirmIn) -> Endpoint<MfaVerifyOut> {
        .json(.post, "/v1/auth/mfa/sms/confirm", body)
    }
    public static func switchBusiness(_ body: SwitchBusinessIn) -> Endpoint<MeOut> {
        .json(.post, "/v1/auth/switch-business", body)
    }
    public static func forgotPassword(_ body: PasswordForgotIn) -> Endpoint<NoContent> {
        .json(.post, "/v1/auth/password/forgot", body)
    }
    public static func getCurrentTenant() -> Endpoint<TenantPublic> { .init(.get, "/v1/tenant") }
    public static func tenantIconPath(_ name: String = "icon-192") -> String { "/v1/tenant/icons/\(name).png" }

    // MARK: push (`app/modules/native/router.py`)

    public static func registerNativePushToken(_ body: NativeTokenIn) -> Endpoint<NoContent> {
        .json(.post, "/v1/push/native-tokens", body)
    }
    public static func removeNativePushToken(_ body: NativeTokenRemoveIn) -> Endpoint<NoContent> {
        .json(.post, "/v1/push/native-tokens/remove", body)
    }

    // MARK: chain (`app/modules/chain/router.py`)

    public static func getChainToday() -> Endpoint<TodayOut> { .init(.get, "/v1/chain/today") }
    public static func listChainBranches() -> Endpoint<BranchesOut> { .init(.get, "/v1/chain/branches") }
    public static func getChainBranch(_ id: UUID, start: LocalDate? = nil, end: LocalDate? = nil) -> Endpoint<BranchDetailOut> {
        .init(.get, "/v1/chain/branches/\(id.uuidString.lowercased())/detail",
              query: [q("start", start), q("end", end)].compactMap { $0 })
    }
    public static func listChainAlerts(openOnly: Bool = false) -> Endpoint<AlertsOut> {
        .init(.get, "/v1/chain/alerts", query: [URLQueryItem(name: "open_only", value: openOnly ? "true" : "false")])
    }
    public static func readChainAlert(_ id: UUID) -> Endpoint<NoContent> {
        .init(.post, "/v1/chain/alerts/\(id.uuidString.lowercased())/read")
    }
    public static func resolveChainAlert(_ id: UUID) -> Endpoint<NoContent> {
        .init(.post, "/v1/chain/alerts/\(id.uuidString.lowercased())/resolve")
    }
    public static func readAllChainAlerts() -> Endpoint<NoContent> { .init(.post, "/v1/chain/alerts/read-all") }
    public static func getPortfolio() -> Endpoint<PortfolioOut> { .init(.get, "/v1/portfolio") }
    public static func portfolioLogoPath(_ tenant: UUID) -> String {
        "/v1/portfolio/\(tenant.uuidString.lowercased())/logo.png"
    }

    // MARK: insights (`app/modules/insights/router.py`)

    public static func askBusiness(_ body: AskIn) -> Endpoint<AskOut> { .json(.post, "/v1/insights/ask", body) }
    public static func listBusinessAsks() -> Endpoint<[AskOut]> { .init(.get, "/v1/insights/asks") }
    public static func listBriefings() -> Endpoint<[BriefingOut]> { .init(.get, "/v1/insights/briefings") }
    public static func sendBriefingNow() -> Endpoint<BriefingOut> { .init(.post, "/v1/insights/briefings/today") }
    public static func getForecast(day: LocalDate? = nil, branch: UUID? = nil) -> Endpoint<ForecastOut> {
        .init(.get, "/v1/insights/forecast",
              query: [q("day", day), q("branch_id", branch?.uuidString.lowercased())].compactMap { $0 })
    }
    public static func getPurchasePlan(day: LocalDate? = nil, days: Int = 1, locale: String) -> Endpoint<PurchasePlanOut> {
        .init(.get, "/v1/insights/purchase-plan",
              query: [q("day", day), q("days", days), q("locale", locale)].compactMap { $0 })
    }
    /// The next order: a week from tomorrow by default (`insights/purchase.py::recommend_order`).
    public static func getOrderRecommendation(start: LocalDate? = nil, days: Int = 7, locale: String) -> Endpoint<OrderRecommendationOut> {
        .init(.get, "/v1/insights/order-recommendation",
              query: [q("start", start), q("days", days), q("locale", locale)].compactMap { $0 })
    }

    // MARK: shop (`app/modules/shop/router.py`)

    public static func listShopOrders(day: LocalDate?, branch: UUID? = nil) -> Endpoint<[ShopOrderOut]> {
        .init(.get, "/v1/shop/orders",
              query: [q("day", day), q("branch_id", branch?.uuidString.lowercased())].compactMap { $0 })
    }
    public static func setShopOrderStatus(_ id: UUID, _ body: ShopStatusIn) -> Endpoint<ShopOrderOut> {
        .json(.post, "/v1/shop/orders/\(id.uuidString.lowercased())/status", body)
    }
    public static func getShopReport(start: LocalDate, end: LocalDate, branch: UUID? = nil) -> Endpoint<ShopReportOut> {
        .init(.get, "/v1/shop/reports",
              query: [q("start", start), q("end", end), q("branch_id", branch?.uuidString.lowercased())].compactMap { $0 })
    }
    public static func listShopBranches() -> Endpoint<[BranchOut]> { .init(.get, "/v1/shop/branches") }
    public static func createShopBranch(_ body: BranchIn) -> Endpoint<BranchOut> { .json(.post, "/v1/shop/branches", body) }

    // MARK: till (`app/modules/shop/pos_router.py`). The PIN-switched worker rides along as
    // `x-epona-pos-worker` on every till call.

    public static let workerHeader = "x-epona-pos-worker"

    public static func getPosCatalog(branch: UUID?) -> Endpoint<PosCatalogOut> {
        .init(.get, "/v1/pos/catalog", query: [q("branch_id", branch?.uuidString.lowercased())].compactMap { $0 })
    }
    public static func listPosWorkers(branch: UUID?) -> Endpoint<[PosWorkerOut]> {
        .init(.get, "/v1/pos/workers", query: [q("branch_id", branch?.uuidString.lowercased())].compactMap { $0 })
    }
    public static func switchPosWorker(_ body: PosSwitchIn) -> Endpoint<PosSwitchOut> {
        .json(.post, "/v1/pos/workers/switch", body)
    }
    public static func getPosCurrentShift(worker: String?) -> Endpoint<PosShiftOut?> {
        Endpoint<PosShiftOut?>(.get, "/v1/pos/shifts/current").with(header: workerHeader, worker)
    }
    public static func posClockIn(_ body: ClockInIn, worker: String?) -> Endpoint<PosShiftOut> {
        Endpoint<PosShiftOut>.json(.post, "/v1/pos/shifts/clock-in", body).with(header: workerHeader, worker)
    }
    public static func posClockOut(_ body: ClockOutIn, worker: String?) -> Endpoint<PosShiftOut> {
        Endpoint<PosShiftOut>.json(.post, "/v1/pos/shifts/clock-out", body).with(header: workerHeader, worker)
    }
    public static func recordPosSale(_ body: PosSaleIn, worker: String?) -> Endpoint<PosSaleOut> {
        Endpoint<PosSaleOut>.json(.post, "/v1/pos/sales", body).with(header: workerHeader, worker)
    }
    public static func voidPosSale(_ id: UUID, _ body: PosVoidIn, worker: String?) -> Endpoint<PosSaleOut> {
        Endpoint<PosSaleOut>.json(.post, "/v1/pos/sales/\(id.uuidString.lowercased())/void", body)
            .with(header: workerHeader, worker)
    }
    public static func getPosSummary(branch: UUID?) -> Endpoint<PosSummaryOut> {
        .init(.get, "/v1/pos/summary", query: [q("branch_id", branch?.uuidString.lowercased())].compactMap { $0 })
    }
}

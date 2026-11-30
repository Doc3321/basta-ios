import Foundation

extension API {
    // MARK: deliveries and production (`shop/router.py`, `shop:read`)

    public static func getShopDeliveries(day: LocalDate, locale: String, worker: UUID? = nil) -> Endpoint<[ShopDeliveryOut]> {
        .init(.get, "/v1/shop/deliveries", query: [
            q("day", day), q("locale", locale == "en" ? "en" : "he"), q("worker_id", worker.map(id)),
        ].compactMap { $0 })
    }

    public static func getShopProduction(day: LocalDate, locale: String, branch: UUID? = nil) -> Endpoint<ProductionOut> {
        .init(.get, "/v1/shop/production", query: [
            q("day", day), q("locale", locale == "en" ? "en" : "he"), q("branch_id", branch.map(id)),
        ].compactMap { $0 })
    }

    // MARK: clock shifts and the workers' report (`shop/pos_router.py`)

    /// `shop:manage`: shifts that opened in the period.
    public static func listShopShifts(start: LocalDate, end: LocalDate, worker: UUID? = nil) -> Endpoint<[PosShiftOut]> {
        .init(.get, "/v1/shop/shifts", query: [
            q("start", start), q("end", end), q("worker_id", worker.map(id)),
        ].compactMap { $0 })
    }

    /// `shop:read`: who is on shift right now.
    public static func listShiftsNow() -> Endpoint<[PosShiftOut]> { .init(.get, "/v1/shop/shifts/now") }

    /// A forgotten clock-out, fixed with a reason (audited).
    public static func fixShopShift(_ shift: UUID, _ body: PosShiftFixIn) -> Endpoint<PosShiftOut> {
        .json(.post, "/v1/shop/shifts/\(id(shift))/fix", body)
    }

    /// `shop:manage`: one worker's period (estimates, not payroll).
    public static func getWorkerReport(worker: UUID, start: LocalDate, end: LocalDate) -> Endpoint<WorkerDetailOut> {
        .init(.get, "/v1/shop/worker-report", query: [
            q("worker_id", id(worker)), q("start", start), q("end", end),
        ].compactMap { $0 })
    }

    /// Owners only: everyone's sales for the period.
    public static func getWorkerLeaderboard(start: LocalDate, end: LocalDate) -> Endpoint<WorkerLeaderboardOut> {
        .init(.get, "/v1/shop/worker-report/leaderboard", query: [q("start", start), q("end", end)].compactMap { $0 })
    }

    // MARK: ready-made products (`stall/router.py`)

    public static func listShopTemplates() -> Endpoint<[ShopTemplateOut]> { .init(.get, "/v1/shop/templates") }

    /// Adds one as a product without a price (409 `shop-unavailable` before the shop is on).
    public static func installShopTemplate(key: String) -> Endpoint<TemplateInstallOut> {
        .init(.post, "/v1/shop/templates/\(key.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? key)/install")
    }
}

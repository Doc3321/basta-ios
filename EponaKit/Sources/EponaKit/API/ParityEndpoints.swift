import Foundation

extension API {
    // MARK: the profit calculator's running calculation, entries, reset and assistant
    // (`stall_ops/profit.py`, `profit_assistant.py`; `Models/ProfitExtras.swift`)

    /// "חישוב נוכחי": the calculation since the last "אפס מחשבון" (else the start of today);
    /// the answer's `since` says where it starts (`finance:read`).
    public static func getCurrentProfit(branch: UUID? = nil, extra: Int = 0) -> Endpoint<ProfitOut> {
        .init(.get, "/v1/stall-ops/profit", query: [
            URLQueryItem(name: "current", value: "true"), q("branch_id", branch.map(id)), q("extra_agorot", extra),
        ].compactMap { $0 })
    }
    /// Salaries and expenses added by hand in a period (`finance:read`, my stands).
    public static func listProfitEntries(start: LocalDate, end: LocalDate) -> Endpoint<[ProfitEntryOut]> {
        .init(.get, "/v1/stall-ops/profit/entries", query: [q("start", start), q("end", end)].compactMap { $0 })
    }
    /// A salary or an expense (`shop:manage`; a stand's, or the whole business's). 201, audited.
    public static func addProfitEntry(_ body: ProfitEntryIn) -> Endpoint<ProfitEntryOut> {
        .json(.post, "/v1/stall-ops/profit/entries", body)
    }
    public static func updateProfitEntry(_ entry: UUID, _ body: ProfitEntryIn) -> Endpoint<ProfitEntryOut> {
        .json(.put, "/v1/stall-ops/profit/entries/\(id(entry))", body)
    }
    public static func deleteProfitEntry(_ entry: UUID) -> Endpoint<NoContent> {
        .init(.delete, "/v1/stall-ops/profit/entries/\(id(entry))")
    }
    /// "אפס מחשבון": closes the running calculation into the history and starts a new one now
    /// (`shop:manage`, managers of every stand; nothing is deleted). Answers the history.
    public static func resetProfit() -> Endpoint<[ProfitResetOut]> { .init(.post, "/v1/stall-ops/profit/reset") }
    /// Earlier calculations, newest first (`finance:read`).
    public static func getProfitHistory() -> Endpoint<[ProfitResetOut]> { .init(.get, "/v1/stall-ops/profit/history") }
    /// "איפוס שכר": the base wage, the wages by type and every worker's own (`shop:manage`).
    public static func resetProfitWages() -> Endpoint<ProfitSetupOut> { .init(.post, "/v1/stall-ops/profit/wages/reset") }
    /// What the calculator still lacks, with ready answers from the business's own records.
    public static func getProfitAssistant() -> Endpoint<ProfitAssistantOut> { .init(.get, "/v1/stall-ops/profit/assistant") }
    /// The owner's own words → proposals to confirm (`profit_assistant` credits; 402
    /// `credits-exhausted`). Nothing is saved here.
    public static func readProfitFacts(_ body: ProfitAssistantReadIn) -> Endpoint<ProfitAssistantReadOut> {
        .json(.post, "/v1/stall-ops/profit/assistant/read", body)
    }

    // MARK: a stand's worker: replace, till PIN, own sign-in (`Models/WorkerAccess.swift`)

    /// "החלף עובד" (`ops:manage`, the stand in scope): 409 `worker-on-shift` until `close_shift`,
    /// 422 `replace-same-worker`, 409 `worker-inactive` / `stand-stock-changed`.
    public static func replaceStallWorker(branch: UUID, _ body: ReplaceWorkerIn) -> Endpoint<ReplaceWorkerOut> {
        .json(.post, "/v1/stall-ops/stands/\(id(branch))/replace-worker", body)
    }
    /// Sets or resets the worker's till PIN and lifts a lockout (`shop:manage`, audited;
    /// 422 `pin-weak`).
    public static func setShopWorkerPin(_ worker: UUID, _ body: WorkerPinIn) -> Endpoint<ShopWorkerOut> {
        .json(.put, "/v1/shop/workers/\(id(worker))/pin", body)
    }
    /// The worker's own sign-in (phone + SMS code) with a role (`staff:manage`).
    public static func grantEmployeeLogin(_ worker: UUID, _ body: EmployeeLoginIn) -> Endpoint<EmployeeLoginOut> {
        .json(.post, "/v1/stall-ops/workers/\(id(worker))/login", body)
    }
    /// Ends that sign-in here (the worker and their PIN stay). 204.
    public static func revokeEmployeeLogin(_ worker: UUID) -> Endpoint<NoContent> {
        .init(.delete, "/v1/stall-ops/workers/\(id(worker))/login")
    }

    // MARK: best sellers

    /// The managers' best sellers by product, type or category (`ops:read`, my stands).
    public static func getBestSellers(period: StallPeriod, groupBy: BestSellersGroup = .product,
                                      branch: UUID? = nil, worker: UUID? = nil) -> Endpoint<BestSellersOut> {
        .init(.get, "/v1/stall-ops/best-sellers", query: [
            q("period", period.rawValue), q("group_by", groupBy.rawValue),
            q("branch_id", branch.map(id)), q("worker_id", worker.map(id)),
        ].compactMap { $0 })
    }
    /// What I sold most (the employee's own, `station:self`).
    public static func getMyBestSellers(period: StallPeriod, groupBy: BestSellersGroup = .product) -> Endpoint<BestSellersOut> {
        .init(.get, "/v1/station/best-sellers", query: [
            q("period", period.rawValue), q("group_by", groupBy.rawValue),
        ].compactMap { $0 })
    }

    // MARK: the till's gift card check (`commerce/router.py::check_pos_gift_card`)

    /// The card's balance before taking it as payment (`pos:sell`, the `gift_cards` feature;
    /// rate limited, 404 `gift-card-not-found`). The sale itself sends the card in `instruments`.
    public static func checkPosGiftCard(_ body: GiftCheckIn, worker: String?) -> Endpoint<GiftCheckOut> {
        Endpoint<GiftCheckOut>.json(.post, "/v1/pos/gift-cards/check", body).with(header: workerHeader, worker)
    }
}

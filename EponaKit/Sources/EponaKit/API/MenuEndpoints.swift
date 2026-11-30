import Foundation

extension API {
    // MARK: the workers' menu (`shop/menu_router.py`): reading `shop:read`, editing
    // `shop:manage`, combination prices the owner's alone

    public static func getShopMenu() -> Endpoint<MenuOut> { .init(.get, "/v1/shop/menu") }
    public static func saveMenuLayout(_ body: MenuLayoutIn) -> Endpoint<MenuOut> { .json(.put, "/v1/shop/menu/layout", body) }
    public static func createMenuSection(_ body: MenuSectionIn) -> Endpoint<MenuSectionOut> {
        .json(.post, "/v1/shop/menu/sections", body)
    }
    public static func updateMenuSection(_ section: UUID, _ body: MenuSectionIn) -> Endpoint<MenuSectionOut> {
        .json(.put, "/v1/shop/menu/sections/\(id(section))", body)
    }
    public static func deleteMenuSection(_ section: UUID) -> Endpoint<NoContent> {
        .init(.delete, "/v1/shop/menu/sections/\(id(section))")
    }
    public static func updateMenuTile(_ product: UUID, _ body: MenuTileIn) -> Endpoint<MenuTileOut> {
        .json(.put, "/v1/shop/menu/tiles/\(id(product))", body)
    }
    public static func listShopCombos() -> Endpoint<[ComboOut]> { .init(.get, "/v1/shop/combos") }
    public static func createShopCombo(_ body: ComboIn) -> Endpoint<ComboOut> { .json(.post, "/v1/shop/combos", body) }
    public static func updateShopCombo(_ combo: UUID, _ body: ComboIn) -> Endpoint<ComboOut> {
        .json(.put, "/v1/shop/combos/\(id(combo))", body)
    }
    public static func archiveShopCombo(_ combo: UUID) -> Endpoint<NoContent> { .init(.delete, "/v1/shop/combos/\(id(combo))") }
    public static func getComboReport(start: LocalDate? = nil, end: LocalDate? = nil, branch: UUID? = nil) -> Endpoint<ComboReportOut> {
        .init(.get, "/v1/shop/combos/report",
              query: [q("start", start), q("end", end), q("branch_id", branch.map(id))].compactMap { $0 })
    }

    /// Every worker of the business (`shop:manage`), for the menu's worker preview.
    public static func listShopWorkers() -> Endpoint<[ShopWorkerOut]> { .init(.get, "/v1/shop/workers") }

    // MARK: the ordering plan (`ops_rules/router.py`, `chain:read`; moving stock `shop:manage`)

    public static func getSupplyOrderPlan(day: LocalDate? = nil) -> Endpoint<SupplyOrderPlanOut> {
        .init(.get, "/v1/ops/supply/plan", query: [q("day", day)].compactMap { $0 })
    }
    public static func transferShopStock(_ body: ShopStockTransferIn) -> Endpoint<ShopStockTransferOut> {
        .json(.post, "/v1/shop/stock/transfer", body)
    }

    // MARK: an owner's read-only preview of a worker's screens (`?preview_worker=`, `shop:manage`)

    public static func previewStation(worker: UUID) -> Endpoint<StationOut> {
        .init(.get, "/v1/station", query: [q("preview_worker", id(worker))].compactMap { $0 })
    }
    public static func previewSupplyRequests(worker: UUID) -> Endpoint<[SupplyRequestOut]> {
        .init(.get, "/v1/station/supply-requests", query: [q("preview_worker", id(worker))].compactMap { $0 })
    }
    public static func previewPerformance(worker: UUID) -> Endpoint<PerformanceOut> {
        .init(.get, "/v1/station/performance", query: [q("preview_worker", id(worker))].compactMap { $0 })
    }
    public static func previewWallet(worker: UUID, period: StallPeriod = .week) -> Endpoint<WalletOut> {
        .init(.get, "/v1/station/wallet", query: [q("preview_worker", id(worker)), q("period", period.rawValue)].compactMap { $0 })
    }

    /// The till as one worker sees it, read-only, for a manager (`shop:manage`).
    public static func previewPosCatalog(worker: UUID, branch: UUID? = nil) -> Endpoint<PosCatalogOut> {
        .init(.get, "/v1/pos/catalog",
              query: [q("preview_worker", id(worker)), q("branch_id", branch.map(id))].compactMap { $0 })
    }

    // MARK: shift handover (`stall_ops/handover_router.py`). On a shared till the switched
    // worker's token rides along like every till call.

    public static func getHandoverPrefill(branch: UUID? = nil, worker: UUID? = nil, token: String? = nil) -> Endpoint<HandoverPrefillOut> {
        Endpoint<HandoverPrefillOut>(.get, "/v1/pos/handovers/prefill",
                                     query: [q("branch_id", branch.map(id)), q("worker_id", worker.map(id))].compactMap { $0 })
            .with(header: workerHeader, token)
    }
    public static func startHandover(_ body: HandoverStartIn, token: String? = nil) -> Endpoint<HandoverOut> {
        Endpoint<HandoverOut>.json(.post, "/v1/pos/handovers", body).with(header: workerHeader, token)
    }
    public static func listPendingHandovers(branch: UUID? = nil, token: String? = nil) -> Endpoint<[HandoverOut]> {
        Endpoint<[HandoverOut]>(.get, "/v1/pos/handovers/pending", query: [q("branch_id", branch.map(id))].compactMap { $0 })
            .with(header: workerHeader, token)
    }
    public static func acceptHandover(_ handover: UUID, _ body: HandoverAcceptIn, token: String? = nil) -> Endpoint<HandoverAcceptOut> {
        Endpoint<HandoverAcceptOut>.json(.post, "/v1/pos/handovers/\(id(handover))/accept", body).with(header: workerHeader, token)
    }
    public static func cancelHandover(_ handover: UUID, _ body: HandoverCancelIn, token: String? = nil) -> Endpoint<HandoverOut> {
        Endpoint<HandoverOut>.json(.post, "/v1/pos/handovers/\(id(handover))/cancel", body).with(header: workerHeader, token)
    }

    public static func listHandovers(day: LocalDate? = nil, branch: UUID? = nil, status: String? = nil) -> Endpoint<[HandoverOut]> {
        .init(.get, "/v1/stall-ops/handovers",
              query: [q("day", day), q("branch_id", branch.map(id)), q("status", status)].compactMap { $0 })
    }
    public static func getHandoverTimeline(branch: UUID, day: LocalDate? = nil) -> Endpoint<HandoverTimelineOut> {
        .init(.get, "/v1/stall-ops/handovers/timeline", query: [q("branch_id", id(branch)), q("day", day)].compactMap { $0 })
    }
    public static func listStandHolders() -> Endpoint<[HolderOut]> { .init(.get, "/v1/stall-ops/holders") }
    public static func resolveHandover(_ handover: UUID, _ body: HandoverResolveIn) -> Endpoint<HandoverOut> {
        .json(.post, "/v1/stall-ops/handovers/\(id(handover))/resolve", body)
    }

    // MARK: decisions (`decisions/router.py`, `chain:read`)

    public static func getDecisionsSummary(month: String? = nil) -> Endpoint<DecisionSummaryOut> {
        .init(.get, "/v1/decisions/summary", query: [q("month", month)].compactMap { $0 })
    }
    public static func listDecisions(kind: DecisionKind? = nil, limit: Int? = nil) -> Endpoint<[DecisionOut]> {
        .init(.get, "/v1/decisions", query: [q("kind", kind?.rawValue), q("limit", limit)].compactMap { $0 })
    }
    /// `chain:manage`.
    public static func recomputeDecisions(month: String? = nil) -> Endpoint<DecisionSummaryOut> {
        .init(.post, "/v1/decisions/recompute", query: [q("month", month)].compactMap { $0 })
    }

    // MARK: competitions (`competitions/router.py`): `ops:read` to look, `ops:manage` to run one

    public static func listCompetitions() -> Endpoint<[CompetitionOut]> { .init(.get, "/v1/competitions") }
    public static func getCompetition(_ competition: UUID) -> Endpoint<StandingsOut> { .init(.get, "/v1/competitions/\(id(competition))") }
    public static func createCompetition(_ body: CompetitionIn) -> Endpoint<CompetitionOut> { .json(.post, "/v1/competitions", body) }
    public static func updateCompetition(_ competition: UUID, _ body: CompetitionIn) -> Endpoint<CompetitionOut> {
        .json(.put, "/v1/competitions/\(id(competition))", body)
    }
    public static func cancelCompetition(_ competition: UUID) -> Endpoint<NoContent> { .init(.delete, "/v1/competitions/\(id(competition))") }
    /// The employee's own cards (`station:self`).
    public static func listMyCompetitions() -> Endpoint<[StationCompetitionOut]> { .init(.get, "/v1/station/competitions") }
}

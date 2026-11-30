import Foundation

// Employee tools (`employee_tools/router.py`), owner insights (`owner_insights/router.py`) and
// customer reach (`reach/router.py`). The till's calls carry the PIN-switched worker as
// `x-epona-pos-worker`, like every other till call.

extension API {
    // MARK: "My goal today"

    public static func getStationGoal(branch: UUID? = nil) -> Endpoint<MyGoalOut> {
        .init(.get, "/v1/station/goal", query: [q("branch_id", branch.map(id))].compactMap { $0 })
    }
    public static func getPosGoal(branch: UUID?, worker: String?) -> Endpoint<MyGoalOut> {
        Endpoint<MyGoalOut>(.get, "/v1/pos/goal", query: [q("branch_id", branch.map(id))].compactMap { $0 })
            .with(header: workerHeader, worker)
    }

    // MARK: voice and photo sale on the till (lines for the cart only; nothing is recorded)

    public static func parseVoiceSale(_ body: VoiceSaleIn, worker: String?) -> Endpoint<VoiceSaleOut> {
        Endpoint<VoiceSaleOut>.json(.post, "/v1/pos/voice-sale", body).with(header: workerHeader, worker)
    }
    public static func identifyPhotoSale(_ body: PhotoSaleIn, worker: String?) -> Endpoint<PhotoSaleOut> {
        Endpoint<PhotoSaleOut>.json(.post, "/v1/pos/photo-sale", body).with(header: workerHeader, worker)
    }

    // MARK: cash counted from a photo (the employee's close)

    public static func countMyCash(_ body: CashCountIn) -> Endpoint<CashCountOut> {
        .json(.post, "/v1/station/cash-count", body)
    }

    // MARK: the owner's daily goals (`ops:manage`)

    public static func listDailyGoals() -> Endpoint<[DailyGoalSettingOut]> { .init(.get, "/v1/stall-ops/goals") }
    public static func setDailyGoal(_ body: DailyGoalIn) -> Endpoint<DailyGoalSettingOut> {
        .json(.put, "/v1/stall-ops/goals", body)
    }
    public static func deleteDailyGoal(_ goal: UUID) -> Endpoint<NoContent> {
        .init(.delete, "/v1/stall-ops/goals/\(id(goal))")
    }

    // MARK: owner insights

    public static func getSupplierOrder(start: LocalDate? = nil) -> Endpoint<SupplierOrderOut> {
        .init(.get, "/v1/owner-insights/supplier-order", query: [q("start", start)].compactMap { $0 })
    }
    public static func setOrderSupplier(_ body: OrderSupplierIn) -> Endpoint<OrderSupplierOut> {
        .json(.put, "/v1/owner-insights/supplier", body)
    }
    public static func getAccountantReport() -> Endpoint<AccountantOut> { .init(.get, "/v1/owner-insights/accountant") }
    public static func setAccountantEmail(_ body: AccountantIn) -> Endpoint<AccountantOut> {
        .json(.put, "/v1/owner-insights/accountant", body)
    }
    public static func sendAccountantReport() -> Endpoint<AccountantOut> { .init(.post, "/v1/owner-insights/accountant/send") }
    public static func getDayVoice(day: LocalDate? = nil) -> Endpoint<DayVoiceOut> {
        .init(.get, "/v1/owner-insights/day-voice", query: [q("day", day)].compactMap { $0 })
    }

    // MARK: customer reach

    public static func listMyPreorders() -> Endpoint<StationPreordersOut> { .init(.get, "/v1/station/preorders") }
    public static func collectMyPreorder(_ order: UUID) -> Endpoint<StationPreordersOut> {
        .init(.post, "/v1/station/preorders/\(id(order))/collect")
    }
    public static func listStandReach() -> Endpoint<StandsReachOut> { .init(.get, "/v1/reach/stands") }
    public static func makeStandLoveLink(_ branch: UUID, rotate: Bool = false) -> Endpoint<StandReachOut> {
        .json(.post, "/v1/reach/stands/\(id(branch))/love-link", LoveLinkIn(rotate: rotate))
    }
    public static func listPreorders() -> Endpoint<PreordersOut> { .init(.get, "/v1/preorders") }
    public static func createPreorder(_ body: PreorderIn) -> Endpoint<PreorderOut> { .json(.post, "/v1/preorders", body) }
    public static func getPreorder(_ campaign: UUID) -> Endpoint<PreorderOut> { .init(.get, "/v1/preorders/\(id(campaign))") }
    public static func updatePreorder(_ campaign: UUID, _ body: PreorderIn) -> Endpoint<PreorderOut> {
        .json(.put, "/v1/preorders/\(id(campaign))", body)
    }
    public static func setPreorderStatus(_ campaign: UUID, open: Bool) -> Endpoint<PreorderOut> {
        .json(.post, "/v1/preorders/\(id(campaign))/status", PreorderStatusIn(open: open))
    }
    public static func collectPreorder(_ order: UUID, branch: UUID? = nil) -> Endpoint<PreorderOut> {
        .json(.post, "/v1/preorders/orders/\(id(order))/collect", CollectIn(branchId: branch))
    }
    /// The business's products (not archived), for a pre-order's caps.
    public static func listShopProducts() -> Endpoint<[ShopProductCreatedOut]> { .init(.get, "/v1/shop/products") }
}

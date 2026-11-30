import Foundation

extension API {
    // MARK: the stand control center (`stall_ops/control_router.py`, `/v1/stall-ops`)

    /// The home: forecast, recorded, bunches left, stands, actions, suggestions, tills (`ops:read`).
    public static func getStallControl() -> Endpoint<ControlOut> { .init(.get, "/v1/stall-ops/control") }
    public static func listStallEmployees() -> Endpoint<EmployeesOut> { .init(.get, "/v1/stall-ops/employees") }
    public static func getStallEmployee(_ worker: UUID) -> Endpoint<EmployeeDetailOut> {
        .init(.get, "/v1/stall-ops/employees/\(id(worker))")
    }
    /// Products with their photo, for the day opening and "+ הוסף מלאי" grids.
    public static func listStallControlProducts() -> Endpoint<[ProductCardOut]> { .init(.get, "/v1/stall-ops/control/products") }
    /// The worker's photo: a file uploaded with purpose `worker_photo` (`ops:manage`).
    public static func setStallWorkerPhoto(_ worker: UUID, _ body: WorkerPhotoIn) -> Endpoint<WorkerPhotoOut> {
        .json(.put, "/v1/stall-ops/workers/\(id(worker))/photo", body)
    }
    /// The worker's Gmail for "Continue with Google" (`ops:manage`; 409 `google-email-taken`).
    public static func setStallWorkerGoogle(_ worker: UUID, _ body: WorkerGoogleIn) -> Endpoint<WorkerGoogleOut> {
        .json(.put, "/v1/stall-ops/workers/\(id(worker))/google", body)
    }
    /// "החלף דוכן": the stands a worker works at (`ops:manage`; 409 `worker-on-shift` while they
    /// have an open shift at a stand they'd leave; a branch manager only assigns their stands).
    public static func setStallWorkerStand(_ worker: UUID, _ body: WorkerStandIn) -> Endpoint<WorkerStandOut> {
        .json(.put, "/v1/stall-ops/workers/\(id(worker))/stand", body)
    }
    /// "תפקיד": a signed-in worker's role bundle (`staff:manage`; `manager` by the owner only;
    /// 409 `worker-no-login` before they have a sign-in, `role-self`, `staff-seats-full`).
    public static func setStallWorkerRole(_ worker: UUID, _ body: WorkerRoleIn) -> Endpoint<WorkerRoleOut> {
        .json(.put, "/v1/stall-ops/workers/\(id(worker))/role", body)
    }
    /// The day opening (`kind: issued`) or "+ הוסף מלאי" (`kind: received`), pushed to the employee.
    public static func issueStationStock(_ body: IssueIn) -> Endpoint<StationOut> {
        .json(.post, "/v1/stall-ops/stations/issue", body)
    }
    /// "תיקון כמות": how many of each product the worker really holds; the server writes the
    /// difference to the ledger with the note (`supply:manage`, idempotent by `client_uuid`; 201).
    public static func correctStationStock(_ body: StockCorrectIn) -> Endpoint<StationOut> {
        .json(.post, "/v1/stall-ops/stations/correct", body)
    }
    /// "להוריד מלאי": take a quantity of each product back from the employee, from every station
    /// of theirs today (largest holder first, capped at what is there; open or closed day;
    /// `supply:manage`, idempotent by `client_uuid`; 201).
    public static func takeBackStationStock(_ body: TakeBackIn) -> Endpoint<TakeBackOut> {
        .json(.post, "/v1/stall-ops/stations/take-back", body)
    }
    /// ניהול מלאי לדוכן: one stand's stock for a day (today by default): products, who holds
    /// what, the day's movements, transfers, open requests, suggestions (`ops:read` or
    /// `supply:manage`; 404 for a stand outside the person's scope).
    public static func getStandSupply(_ branch: UUID, day: LocalDate? = nil) -> Endpoint<StandSupplyOut> {
        .init(.get, "/v1/stall-ops/stands/\(id(branch))/supply", query: [q("day", day)].compactMap { $0 })
    }
    /// מחשבון רווח: revenue, VAT, goods, waste, workers, expenses and what stays in the pocket for
    /// a period (both days inclusive; the API defaults to the last 30 days), one stand or all,
    /// with the period's other costs in `extra` (counted, not saved). `finance:read`.
    public static func getStallProfit(start: LocalDate, end: LocalDate, branch: UUID? = nil, extra: Int = 0) -> Endpoint<ProfitOut> {
        .init(.get, "/v1/stall-ops/profit", query: [
            q("start", start), q("end", end), q("branch_id", branch), q("extra_agorot", extra),
        ].compactMap { $0 })
    }
    /// "כמה סה״כ הנחות": the period's discounts (both days inclusive, up to a year; 422
    /// `period-invalid`) by reason, employee, stand, product and day, one stand or all
    /// (`ops:read`; another stand is a 404).
    public static func getDiscountsSummary(from: LocalDate, to: LocalDate, branch: UUID? = nil) -> Endpoint<DiscountsSummaryOut> {
        .init(.get, "/v1/stall-ops/discounts/summary", query: [
            q("from", from), q("to", to), q("branch_id", branch),
        ].compactMap { $0 })
    }
    /// Products' cost per unit (nil clears it), for the profit calculator (`shop:manage`).
    public static func setProductCosts(_ body: ProductCostsIn) -> Endpoint<ProductCostsOut> {
        .json(.put, "/v1/stall-ops/profit/costs", body)
    }
    /// "מחירון" and "שכר יומי": each product's sale price and cost, the business's daily wage and
    /// each worker's own (`finance:read`; `can_set_prices` false for managers of some stands).
    public static func getProfitSetup() -> Endpoint<ProfitSetupOut> { .init(.get, "/v1/stall-ops/profit/setup") }
    /// Sale prices and costs in one save (`shop:manage`, managers of every stand; prices audited).
    public static func setPriceList(_ body: PriceListIn) -> Endpoint<ProfitSetupOut> {
        .json(.put, "/v1/stall-ops/profit/price-list", body)
    }
    /// The business's daily wage and per-worker overrides (null = the business's), `shop:manage`.
    public static func setProfitWages(_ body: WagesIn) -> Endpoint<ProfitSetupOut> {
        .json(.put, "/v1/stall-ops/profit/wages", body)
    }
    /// סגירת יום: the whole business's day (today by default), frozen once it's closed
    /// (`finance:read`, managers of every stand; 403 `branch-not-allowed` otherwise).
    public static func getDayEnd(day: LocalDate? = nil) -> Endpoint<DayEndOut> {
        .init(.get, "/v1/stall-ops/day-end", query: [q("day", day)].compactMap { $0 })
    }
    /// "סגור יום" (`ops:manage` + `finance:read`): 409 `day-end-checklist` while a checklist line
    /// is open (unless `override_reason`), 409 `day-end-warnings` without `acknowledge_warnings`.
    /// Idempotent by `client_uuid`, so a retry after a dropped connection returns the same close.
    public static func closeDayEnd(_ body: DayCloseIn) -> Endpoint<DayClosingDetailOut> {
        .json(.post, "/v1/stall-ops/day-end/close", body)
    }
    /// Closed days, newest first (reopened ones stay, marked).
    public static func listDayEndHistory(limit: Int = 90) -> Endpoint<[DayClosingOut]> {
        .init(.get, "/v1/stall-ops/day-end/history", query: [q("limit", limit)].compactMap { $0 })
    }
    /// A past day's full report as it was closed.
    public static func getDayEndClosing(_ id: UUID) -> Endpoint<DayClosingDetailOut> {
        .init(.get, "/v1/stall-ops/day-end/\(Self.id(id))")
    }
    /// Reopens a closed day (with a reason, audited).
    public static func reopenDayEnd(_ id: UUID, _ body: DayReopenIn) -> Endpoint<DayClosingOut> {
        .json(.post, "/v1/stall-ops/day-end/\(Self.id(id))/reopen", body)
    }
    public static func listStallTransfers() -> Endpoint<[StandTransferOut]> { .init(.get, "/v1/stall-ops/transfers") }
    /// "אשר העברה": pending until the receiving stand confirms (`supply:manage`, idempotent by
    /// `client_uuid`; 409 `transfer-short` when the sending stand no longer has it).
    public static func createStallTransfer(_ body: StandTransferIn) -> Endpoint<StandTransferOut> {
        .json(.post, "/v1/stall-ops/transfers", body)
    }
    /// "אשר העברה" on a bundled suggestion: one pending transfer per product, all or nothing
    /// (409 `transfer-short`); each line idempotent by its `client_uuid`.
    public static func createStallTransferBatch(_ body: StandTransferBatchIn) -> Endpoint<[StandTransferOut]> {
        .json(.post, "/v1/stall-ops/transfers/batch", body)
    }
    /// "התעלם": no suggestion for this stand and product for a while (default two hours).
    public static func ignoreStallTransfer(_ body: StandTransferIgnoreIn) -> Endpoint<NoContent> {
        .json(.post, "/v1/stall-ops/transfers/ignore", body)
    }
    public static func cancelStallTransfer(_ transfer: UUID) -> Endpoint<StandTransferOut> {
        .init(.post, "/v1/stall-ops/transfers/\(id(transfer))/cancel")
    }
    /// "אישור שהגיע": the owner or a manager confirms the stock of a pending transfer arrived,
    /// moving it like the receiving stand's employee would (`supply:manage`; 409
    /// `transfer-no-station` when nobody holds stock there today, `transfer-closed`, `transfer-short`).
    public static func completeStallTransfer(_ transfer: UUID) -> Endpoint<StandTransferOut> {
        .init(.post, "/v1/stall-ops/transfers/\(id(transfer))/complete")
    }
    /// "אשר הנחה חריגה": a manager looked at a big discount (`ops:manage`, audited).
    public static func reviewStallDiscount(_ discount: UUID) -> Endpoint<NoContent> {
        .init(.post, "/v1/stall-ops/discounts/\(id(discount))/review")
    }

    // MARK: the stand app's extras (optional fields read next to the spec models)

    /// The home with the optional fields the web may add (forecast vs the same weekday, stock value).
    public static func getStallControlLive() -> Endpoint<Extended<ControlOut, ControlExtras>> {
        .init(.get, "/v1/stall-ops/control")
    }
    public static func getStallEmployeeLive(_ worker: UUID) -> Endpoint<Extended<EmployeeDetailOut, EmployeeDetailExtras>> {
        .init(.get, "/v1/stall-ops/employees/\(id(worker))")
    }
    /// Workers with their sign-in state (`has_login`) and, when sent, a waiting invite (`shop:manage`).
    public static func listShopWorkersLive() -> Endpoint<[Extended<ShopWorkerOut, WorkerInviteExtras>]> {
        .init(.get, "/v1/shop/workers")
    }

    // MARK: new products and workers (`shop:manage`)

    public static func createShopProduct(_ body: ShopProductIn) -> Endpoint<ShopProductCreatedOut> {
        .json(.post, "/v1/shop/products", body)
    }
    /// Only the changed fields (`ShopProductPatch`; pending in openapi.json).
    public static func patchShopProduct(_ product: UUID, _ body: ShopProductPatch) -> Endpoint<ShopProductCreatedOut> {
        .json(.patch, "/v1/shop/products/\(id(product))", body)
    }
    /// 204: archived when it has history, deleted when never used; 409 `product-in-combo`.
    public static func deleteShopProduct(_ product: UUID) -> Endpoint<NoContent> {
        .init(.delete, "/v1/shop/products/\(id(product))")
    }
    /// Back from the archive (pending in openapi.json).
    public static func restoreShopProduct(_ product: UUID) -> Endpoint<ShopProductCreatedOut> {
        .init(.post, "/v1/shop/products/\(id(product))/restore")
    }
    /// "מוצרים בארכיון".
    public static func listArchivedShopProducts() -> Endpoint<[ShopProductCreatedOut]> {
        .init(.get, "/v1/shop/products", query: [URLQueryItem(name: "archived", value: "true")])
    }
    /// A new worker with their till PIN (`shop/pos_router.py::create_shop_worker`).
    public static func createShopWorker(_ body: WorkerCreateIn) -> Endpoint<ShopWorkerOut> {
        .json(.post, "/v1/shop/workers", body)
    }
    /// The employee app invite: a link (and an SMS when asked). Revoke with `DELETE`.
    public static func inviteStallWorker(_ worker: UUID, _ body: EmployeeInviteIn) -> Endpoint<EmployeeInviteOut> {
        .json(.post, "/v1/stall-ops/workers/\(id(worker))/invite", body)
    }
    public static func revokeStallWorkerInvite(_ worker: UUID) -> Endpoint<NoContent> {
        .init(.delete, "/v1/stall-ops/workers/\(id(worker))/invite")
    }

    // MARK: managing a worker (`stall_ops/worker_admin.py`, `staff:manage`)

    /// "מחיקת עובד/ת": the sign-in stops at once and the till PIN goes; archived when they have
    /// history (409 `worker-on-shift`, `worker-is-owner`, `role-self`).
    /// `closeShift` ends a shift they left open, `takeBack` returns the stock they still hold
    /// today (each offered after a 409 `worker-on-shift` / `worker-holds-stock`).
    public static func deleteStallWorker(
        _ worker: UUID, closeShift: Bool = false, takeBack: Bool = false
    ) -> Endpoint<WorkerDeleteOut> {
        var query: [URLQueryItem] = []
        if closeShift { query.append(URLQueryItem(name: "close_shift", value: "true")) }
        if takeBack { query.append(URLQueryItem(name: "take_back", value: "true")) }
        return .init(.delete, "/v1/stall-ops/workers/\(id(worker))", query: query)
    }
    /// "שחזור" from "עובדים שנמחקו" (back without a till PIN).
    public static func restoreStallWorker(_ worker: UUID) -> Endpoint<WorkerRestoreOut> {
        .init(.post, "/v1/stall-ops/workers/\(id(worker))/restore")
    }
    /// "הפיכה לבעלים" (owner only): promoted at once, or a partner link by SMS for an SMS-only
    /// employee. 403 `reverify-required` without a second factor in the last 10 minutes,
    /// 422 `owner-phone-required`.
    public static func makeStallWorkerOwner(_ worker: UUID, _ body: MakeOwnerIn) -> Endpoint<MakeOwnerOut> {
        .json(.post, "/v1/stall-ops/workers/\(id(worker))/owner", body)
    }

    // MARK: partners (`stall_ops/partners.py`, owners only, `Models/Partners.swift`)

    /// The owners and the partner invites still open.
    public static func listPartners() -> Endpoint<PartnersOut> {
        .init(.get, "/v1/stall-ops/partners")
    }
    /// "הוספת שותף/ה" (201): a link by SMS, always returned to copy or share. 403
    /// `reverify-required`, 422 `phone-invalid`, 409 `partner-already-owner`.
    public static func invitePartner(_ body: PartnerInviteIn) -> Endpoint<PartnerInviteSentOut> {
        .json(.post, "/v1/stall-ops/partners/invites", body)
    }
    /// A fresh link to the same number (the old one stops working). 403 `reverify-required`.
    public static func resendPartnerInvite(_ invite: UUID) -> Endpoint<PartnerInviteSentOut> {
        .init(.post, "/v1/stall-ops/partners/invites/\(id(invite))/resend")
    }
    /// The link stops working.
    public static func cancelPartnerInvite(_ invite: UUID) -> Endpoint<NoContent> {
        .init(.delete, "/v1/stall-ops/partners/invites/\(id(invite))")
    }
    /// Takes owner rights away (never yourself, never the last owner). 403 `reverify-required`,
    /// 409 `partner-self` / `partner-last-owner`.
    public static func removePartner(_ membership: UUID, _ body: PartnerRemoveIn) -> Endpoint<NoContent> {
        .json(.post, "/v1/stall-ops/partners/\(id(membership))/remove", body)
    }
    /// "עובדים שנמחקו": workers deleted with history.
    public static func listArchivedShopWorkers() -> Endpoint<[ShopWorkerOut]> {
        .init(.get, "/v1/shop/workers", query: [URLQueryItem(name: "archived", value: "true")])
    }

    // MARK: the team invite link (`staff:manage`, `Models/TeamInvites.swift`)

    /// The server's check of the list, row by row (nothing is created).
    public static func checkBatchInvite(_ body: BatchInviteIn) -> Endpoint<BatchCheckOut> {
        .json(.post, "/v1/stall-ops/invites/batch/check", body)
    }
    /// One link for the whole list (201), with the text to paste in the WhatsApp group.
    public static func createBatchInvite(_ body: BatchInviteIn) -> Endpoint<BatchInviteOut> {
        .json(.post, "/v1/stall-ops/invites/batch", body)
    }
    /// The business's team invites (`url` / `share_text` null: only the hash is kept).
    public static func listBatchInvites() -> Endpoint<[BatchInviteOut]> { .init(.get, "/v1/stall-ops/invites/batch") }
    /// "קישור חדש": a fresh link for the same list (the old one stops working).
    public static func renewBatchInviteLink(_ invite: UUID) -> Endpoint<BatchInviteOut> {
        .init(.post, "/v1/stall-ops/invites/batch/\(id(invite))/link")
    }
    public static func revokeBatchInvite(_ invite: UUID) -> Endpoint<NoContent> {
        .init(.delete, "/v1/stall-ops/invites/batch/\(id(invite))")
    }
    /// "ממתינים לאישור": people who asked to join through an open link (a branch manager sees
    /// their stands' only).
    public static func listJoinRequests() -> Endpoint<[JoinRequestOut]> {
        .init(.get, "/v1/stall-ops/invites/batch/requests")
    }
    /// Approves: the worker, their stands, photo and sign-in; they get an SMS to sign in.
    public static func approveJoinRequest(_ request: UUID, _ body: JoinApproveIn) -> Endpoint<JoinRequestOut> {
        .json(.post, "/v1/stall-ops/invites/batch/requests/\(id(request))/approve", body)
    }
    /// Rejects: nothing is created and the photo is deleted.
    public static func rejectJoinRequest(_ request: UUID) -> Endpoint<JoinRequestOut> {
        .init(.post, "/v1/stall-ops/invites/batch/requests/\(id(request))/reject")
    }

    // MARK: automatic stand reset (`stall_ops`, every day / week at a local hour)

    /// "איפוס שיבוץ אוטומטי" (`ops:read`).
    public static func getStandReset() -> Endpoint<StandResetOut> { .init(.get, "/v1/stall-ops/stand-reset") }
    /// Saves how often and when (`ops:manage`).
    public static func updateStandReset(_ body: StandResetIO) -> Endpoint<StandResetOut> {
        .json(.put, "/v1/stall-ops/stand-reset", body)
    }
    /// "איפוס עכשיו": clears stand employees' stands now (workers on an open shift keep theirs).
    public static func runStandReset() -> Endpoint<StandResetRunOut> {
        .init(.post, "/v1/stall-ops/stand-reset/run")
    }

    // MARK: the employee's receipt and incoming transfers (`/v1/station`)

    /// "היום קיבלת 34 זרים": what was handed out today, whether it was confirmed, transfers on
    /// their way to this stand.
    public static func getMyReceipt(branch: UUID? = nil) -> Endpoint<StationReceiptOut> {
        .init(.get, "/v1/station/receipt", query: [q("branch_id", branch.map(id))].compactMap { $0 })
    }
    public static func confirmMyReceipt(branch: UUID? = nil) -> Endpoint<StationReceiptOut> {
        .init(.post, "/v1/station/receipt/confirm", query: [q("branch_id", branch.map(id))].compactMap { $0 })
    }
    /// "הגיע – קיבלתי": only now the stock leaves the sending stand and joins mine.
    public static func acceptStandTransfer(_ transfer: UUID, branch: UUID? = nil) -> Endpoint<StationReceiptOut> {
        .init(.post, "/v1/station/transfers/\(id(transfer))/accept", query: [q("branch_id", branch.map(id))].compactMap { $0 })
    }
    /// "לא הגיע": nothing moves; the manager sees it.
    public static func declineStandTransfer(_ transfer: UUID, branch: UUID? = nil) -> Endpoint<StationReceiptOut> {
        .init(.post, "/v1/station/transfers/\(id(transfer))/decline", query: [q("branch_id", branch.map(id))].compactMap { $0 })
    }

    // MARK: stand presence (pending in openapi.json; `Models/Presence.swift`)

    /// Whether the business uses it, consent, radius and break allowance, my stand and state.
    public static func getStationPresence() -> Endpoint<StationPresenceOut> { .init(.get, "/v1/station/presence") }
    /// Grant (`granted: true`) or pause (`false`) sharing for this consent version.
    public static func setStationPresenceConsent(_ body: PresenceConsentIn) -> Endpoint<StationPresenceOut> {
        .json(.post, "/v1/station/presence/consent", body)
    }
    /// One reading (no route, no history on the phone). 409 `no-open-shift` outside a shift.
    public static func pingStationPresence(_ body: PresencePingIn) -> Endpoint<StationPresenceOut> {
        .json(.post, "/v1/station/presence", body)
    }
    /// Managers: who is at their stand today, time away, absences (`ops:read`, branch scope).
    public static func listStallPresence(day: LocalDate? = nil) -> Endpoint<[PresenceRowOut]> {
        .init(.get, "/v1/stall-ops/presence", query: [q("day", day)].compactMap { $0 })
    }
}

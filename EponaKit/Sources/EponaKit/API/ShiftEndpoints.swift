import Foundation

extension API {
    // MARK: shifts ("משמרות", `app/modules/shifts/router.py`, `Models/Shifts.swift`)

    /// The schedule from `start` to `end` (default: this Sunday–Saturday week), taken shifts
    /// waiting for approval, workers and stands (`ops:read`, my stands).
    public static func listShifts(start: LocalDate? = nil, end: LocalDate? = nil,
                                  branch: UUID? = nil) -> Endpoint<ShiftsOut> {
        .init(.get, "/v1/stall-ops/shifts", query: [
            q("start", start),
            q("end", end),
            q("branch_id", branch?.uuidString.lowercased()),
        ].compactMap { $0 })
    }
    /// A shift for a worker (they get a push to confirm) or an open shift (straight on the
    /// market). 201, idempotent by `client_uuid` (`ops:manage`).
    public static func createShift(_ body: StaffShiftIn) -> Endpoint<StaffShiftOut> {
        .json(.post, "/v1/stall-ops/shifts", body)
    }
    /// A new worker, day or time resets the confirmation and cancels a live hand-over.
    public static func updateShift(_ shift: UUID, _ body: StaffShiftIn) -> Endpoint<StaffShiftOut> {
        .json(.put, "/v1/stall-ops/shifts/\(id(shift))", body)
    }
    /// Cancelled (kept in the history, audited). 204.
    public static func cancelShift(_ shift: UUID) -> Endpoint<NoContent> {
        .init(.delete, "/v1/stall-ops/shifts/\(id(shift))")
    }
    /// Approve (the shift moves to the colleague) or decline (back on the market). Audited.
    public static func decideShiftSwap(_ swap: UUID, _ body: ShiftSwapDecideIn) -> Endpoint<ShiftSwapOut> {
        .json(.post, "/v1/stall-ops/shifts/swaps/\(id(swap))/decide", body)
    }
    /// Whether a taken shift waits for a manager (owners and whole-business managers only).
    public static func updateShiftSettings(_ body: ShiftSettingsIn) -> Endpoint<ShiftSettingsOut> {
        .json(.put, "/v1/stall-ops/shifts/settings/approval", body)
    }

    /// The employee's shifts, the market and their hand-overs (`station:self`).
    public static func listMyShifts() -> Endpoint<StationShiftsOut> { .init(.get, "/v1/station/shifts") }
    /// "אישור משמרת".
    public static func confirmMyShift(_ shift: UUID) -> Endpoint<StaffShiftOut> {
        .init(.post, "/v1/station/shifts/\(id(shift))/confirm")
    }
    /// "מסירה לשוק" (201; 409 `swap-exists`, `shift-past`).
    public static func offerMyShift(_ shift: UUID, _ body: ShiftOfferIn) -> Endpoint<ShiftSwapOut> {
        .json(.post, "/v1/station/shifts/\(id(shift))/offer", body)
    }
    /// "אני לוקח/ת" (409 `swap-taken`, `shift-overlap`).
    public static func claimShiftSwap(_ swap: UUID) -> Endpoint<ShiftSwapOut> {
        .init(.post, "/v1/station/shifts/swaps/\(id(swap))/claim")
    }
    /// Take my offer back, or let go of a shift I asked to take (409 `swap-closed`).
    public static func withdrawShiftSwap(_ swap: UUID) -> Endpoint<ShiftSwapOut> {
        .init(.post, "/v1/station/shifts/swaps/\(id(swap))/withdraw")
    }
}

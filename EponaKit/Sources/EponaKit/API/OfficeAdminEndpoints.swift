import Foundation

// The payments ledger, the stands comparison and the office team (`Models/OfficeAdmin.swift`).
extension API {
    // MARK: payments (`payments:read`; refund `payments:manage`)

    public static func listPayments(status: PaymentStatus? = nil, client: UUID? = nil, limit: Int = 200) -> Endpoint<[PaymentOut]> {
        .init(.get, "/v1/payments", query: [
            q("status", status.map(\.rawValue)),
            q("client_id", client.map(id)),
            q("limit", limit),
        ].compactMap { $0 })
    }
    public static func getRevenueSummary(start: LocalDate? = nil, end: LocalDate? = nil) -> Endpoint<RevenueSummary> {
        .init(.get, "/v1/payments/summary", query: [q("start", start), q("end", end)].compactMap { $0 })
    }
    /// Refunds a paid payment exactly once (409 when it isn't paid any more, 502 when the
    /// gateway refused; the payment then stays paid).
    public static func refundPayment(_ payment: UUID) -> Endpoint<PaymentOut> {
        .init(.post, "/v1/payments/\(id(payment))/refund")
    }

    // MARK: stands comparison (`chain:read`)

    public static func getChainComparison(start: LocalDate, end: LocalDate) -> Endpoint<ComparisonOut> {
        .init(.get, "/v1/chain/comparison", query: [q("start", start), q("end", end)].compactMap { $0 })
    }

    // MARK: office team (`staff:manage`; the sign-in code: owners)

    public static func listStaff() -> Endpoint<[StaffOut]> { .init(.get, "/v1/staff") }
    public static func listStaffInvites() -> Endpoint<[StaffInviteOut]> { .init(.get, "/v1/staff/invites") }
    public static func listRoles() -> Endpoint<[StaffRoleOut]> { .init(.get, "/v1/roles") }
    /// 403 `reverify-required` for an owner invite without a fresh second factor.
    public static func inviteStaff(_ body: StaffInviteIn) -> Endpoint<StaffInviteOut> {
        .json(.post, "/v1/staff/invites", body)
    }
    public static func revokeStaffInvite(_ invite: UUID) -> Endpoint<NoContent> {
        .init(.delete, "/v1/staff/invites/\(id(invite))")
    }
    /// Role / custom role / active-disabled. Granting or removing owner needs a fresh second
    /// factor (403 `reverify-required`); an SMS-only account can't be an owner (409).
    public static func updateStaff(_ membership: UUID, _ body: StaffUpdateIn) -> Endpoint<StaffOut> {
        .json(.patch, "/v1/staff/\(id(membership))", body)
    }
    public static func removeStaff(_ membership: UUID) -> Endpoint<NoContent> {
        .init(.delete, "/v1/staff/\(id(membership))")
    }
    /// Texts the member a sign-in code to their own verified number (owners; rate limited).
    public static func sendStaffLoginCode(_ membership: UUID) -> Endpoint<MfaSmsSentOut> {
        .init(.post, "/v1/staff/\(id(membership))/login-code")
    }
}

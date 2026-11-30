import Foundation

// Team, roles and account (WP5). Models in `Models/WP5Team.swift`.
extension API {
    // MARK: workers (`shop/pos_router.py`, `shop:manage`)

    /// Every worker with the rates the details form edits.
    public static func listShopWorkersRated() -> Endpoint<[ShopWorkerRated]> {
        .init(.get, "/v1/shop/workers")
    }

    /// "שמירה" on a worker's details: every field is replaced (409 `worker-phone-taken`;
    /// 403 `self-…` when a manager changes their own rates, stands or active flag).
    public static func updateShopWorker(_ worker: UUID, _ body: WorkerUpdateIn) -> Endpoint<ShopWorkerRated> {
        .json(.put, "/v1/shop/workers/\(id(worker))", body)
    }

    /// A new worker with their till PIN and rates (201; `existing: true` for a known phone).
    public static func createShopWorkerRated(_ body: WorkerCreateRatesIn) -> Endpoint<ShopWorkerRated> {
        .json(.post, "/v1/shop/workers", body)
    }

    /// The workers' report for the period as a file (owners only; the body is the file).
    public static func exportWorkerReport(start: LocalDate, end: LocalDate, format: String, locale: String) -> Endpoint<NoContent> {
        .init(.get, "/v1/shop/worker-report/export", query: [
            q("start", start), q("end", end), q("format", format == "xlsx" ? "xlsx" : "csv"),
            q("locale", locale == "en" ? "en" : "he"),
        ].compactMap { $0 })
    }

    // MARK: roles (`auth/router.py`, `staff:manage`)

    public static func createRole(_ body: CustomRoleIn) -> Endpoint<StaffRoleOut> {
        .json(.post, "/v1/roles", body)
    }

    public static func updateRole(_ role: UUID, _ body: CustomRoleIn) -> Endpoint<StaffRoleOut> {
        .json(.put, "/v1/roles/\(id(role))", body)
    }

    /// 204: members with it fall back to the default permissions.
    public static func deleteRole(_ role: UUID) -> Endpoint<NoContent> {
        .init(.delete, "/v1/roles/\(id(role))")
    }

    /// The stand role templates and whether each is installed as a role.
    public static func listRoleBundles() -> Endpoint<[RoleBundleOut]> {
        .init(.get, "/v1/stall-ops/roles")
    }

    /// Installs every stand role template as a role (idempotent).
    public static func installRoleBundles() -> Endpoint<[RoleBundleOut]> {
        .init(.post, "/v1/stall-ops/roles/install")
    }

    /// The stands a stand-limited office member sees.
    public static func setStaffBranches(_ membership: UUID, _ body: StaffBranchesIn) -> Endpoint<StaffOut> {
        .json(.put, "/v1/staff/\(id(membership))/branches", body)
    }

    // MARK: the account (`auth/router.py`, `auth/sms_login.py`)

    /// `/me` with the sign-in phone hint the shared `UserOut` doesn't carry.
    public static func getAccountMe() -> Endpoint<AccountMe> { .init(.get, "/v1/auth/me") }

    public static func updateProfile(_ body: ProfileUpdateIn) -> Endpoint<MeOut> {
        .json(.patch, "/v1/auth/profile", body)
    }

    /// 204; 422 when the current password is wrong.
    public static func changePassword(_ body: AccountPasswordIn) -> Endpoint<NoContent> {
        .json(.post, "/v1/auth/password", body)
    }

    /// Texts a code to the new sign-in mobile (409 `signin-phone-taken`, 429 `otp-cooldown`).
    public static func startSigninPhone(_ body: SigninPhoneStartIn) -> Endpoint<MfaSmsSentOut> {
        .json(.post, "/v1/auth/profile/phone", body)
    }

    public static func confirmSigninPhone(_ body: SigninPhoneConfirmIn) -> Endpoint<MeOut> {
        .json(.post, "/v1/auth/profile/phone/confirm", body)
    }

    public static func removeSigninPhone() -> Endpoint<MeOut> {
        .init(.delete, "/v1/auth/profile/phone")
    }

    // MARK: linking another business (`auth/router.py`)

    public static func startLinkBusiness(_ body: LoginIn) -> Endpoint<LinkBusinessStartOut> {
        .json(.post, "/v1/auth/link-business/start", body)
    }

    public static func finishLinkBusiness(_ body: LinkBusinessFinishIn) -> Endpoint<LinkBusinessFinishOut> {
        .json(.post, "/v1/auth/link-business/finish", body)
    }

    // MARK: activity apps (`activity/router.py`, `settings:manage`)

    public static func getActivitySettings() -> Endpoint<ActivitySettingsOut> {
        .init(.get, "/v1/activity/settings")
    }

    public static func updateActivitySettings(_ body: ActivitySettingsIn) -> Endpoint<ActivitySettingsOut> {
        .json(.put, "/v1/activity/settings", body)
    }
}

extension APIClient {
    /// Like `send`, but a 401 is the other account's refusal (a wrong password or code for the
    /// account being linked), not this session ending: it comes back as `.problem` and never
    /// signs the person out.
    func sendKeepingSession<R>(_ endpoint: Endpoint<R>) async throws(APIError) -> R {
        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await transport.send(request(for: endpoint))
        } catch {
            throw .network
        }
        guard (200..<300).contains(response.statusCode) else {
            let problem = (try? JSONDecoder().decode(Problem.self, from: data))
                ?? Problem(type: "about:blank", title: "HTTP \(response.statusCode)", status: response.statusCode)
            throw .problem(problem)
        }
        return try decode(R.self, data: data, status: response.statusCode)
    }
}

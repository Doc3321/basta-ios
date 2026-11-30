import Foundation

// Team, roles and account (WP5): the worker's details form (`PUT /v1/shop/workers/{id}`, the
// web's `components/shop/Workers.tsx::WorkerSheet`), custom roles (`/v1/roles*`,
// `RolesManager.tsx`), the stand role templates (`/v1/stall-ops/roles*`), an office member's
// stands (`PUT /v1/staff/{id}/branches`), the account (`AccountSettings.tsx`, `SigninPhone.tsx`),
// the activity apps settings (`/v1/activity/settings`) and linking another business
// (`LinkBusinessForm.tsx`, `/v1/auth/link-business/*`).

// MARK: the worker's details

/// Every field of a worker's details (`PUT` replaces them all): name, phone, active, the rates
/// used for estimates, and their stands. `branch_ids` is always sent (absent would clear the
/// stands); `google_email` is never sent, so the server keeps it.
/// spec: WorkerIn
public struct WorkerUpdateIn: Codable, Sendable, Hashable {
    public let active: Bool?
    public let branchIds: [UUID]?
    /// Basis points of their sales (750 = 7.5%), nil for none (estimates only, not payroll).
    public let commissionBps: Int?
    /// Agorot per hour, nil for none (estimates only, not payroll).
    public let hourlyRateAgorot: Int?
    public let name: String
    public let phone: String?

    public init(name: String, phone: String?, active: Bool, hourlyRateAgorot: Int?, commissionBps: Int?, branchIds: [UUID]) {
        self.name = name
        self.phone = phone
        self.active = active
        self.hourlyRateAgorot = hourlyRateAgorot
        self.commissionBps = commissionBps
        self.branchIds = branchIds
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case active
        case branchIds = "branch_ids"
        case commissionBps = "commission_bps"
        case hourlyRateAgorot = "hourly_rate_agorot"
        case name, phone
    }
}

/// A new worker from the details form (`POST /v1/shop/workers`): the till PIN plus the rates.
/// spec: WorkerCreateIn
public struct WorkerCreateRatesIn: Codable, Sendable, Hashable {
    public let active: Bool?
    public let branchIds: [UUID]?
    public let commissionBps: Int?
    public let hourlyRateAgorot: Int?
    public let name: String
    public let phone: String?
    public let pin: String

    public init(name: String, phone: String?, pin: String, hourlyRateAgorot: Int?, commissionBps: Int?, branchIds: [UUID]) {
        self.name = name
        self.phone = phone
        self.pin = pin
        self.active = true
        self.hourlyRateAgorot = hourlyRateAgorot
        self.commissionBps = commissionBps
        self.branchIds = branchIds
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case active
        case branchIds = "branch_ids"
        case commissionBps = "commission_bps"
        case hourlyRateAgorot = "hourly_rate_agorot"
        case name, phone, pin
    }
}

/// The `WorkerOut` fields `ShopWorkerOut` doesn't carry (read next to it with `Extended`).
public struct WorkerRatesExtras: Decodable, Sendable, Hashable {
    public let hourlyRateAgorot: Int?
    public let commissionBps: Int?
    /// The worker's stand role bundle (`stall_employee`, `shift_manager`, …), when they have one.
    public let bundle: String?

    public init(hourlyRateAgorot: Int? = nil, commissionBps: Int? = nil, bundle: String? = nil) {
        self.hourlyRateAgorot = hourlyRateAgorot
        self.commissionBps = commissionBps
        self.bundle = bundle
    }

    enum CodingKeys: String, CodingKey {
        case hourlyRateAgorot = "hourly_rate_agorot"
        case commissionBps = "commission_bps"
        case bundle
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hourlyRateAgorot = try? c.decodeIfPresent(Int.self, forKey: .hourlyRateAgorot)
        commissionBps = try? c.decodeIfPresent(Int.self, forKey: .commissionBps)
        bundle = try? c.decodeIfPresent(String.self, forKey: .bundle)
    }
}

public typealias ShopWorkerRated = Extended<ShopWorkerOut, WorkerRatesExtras>

// MARK: roles

/// A custom role: its name and permissions (`POST /v1/roles`, `PUT /v1/roles/{id}`).
/// spec: RoleIn
public struct CustomRoleIn: Codable, Sendable, Hashable {
    public let name: String
    public let permissions: [String]

    public init(name: String, permissions: [String]) {
        self.name = name
        self.permissions = permissions
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case name, permissions }
}

/// A stand role template (`GET /v1/stall-ops/roles`): installed when `role_id` is set.
/// spec: BundleOut
public struct RoleBundleOut: Codable, Sendable, Hashable, Identifiable {
    /// `stall_employee`, `shift_manager`, `branch_manager`, `finance`, `supply`, `manager`.
    public let key: String
    public let permissions: [String]
    public let roleId: UUID?

    public var id: String { key }

    public init(key: String, permissions: [String], roleId: UUID?) {
        self.key = key
        self.permissions = permissions
        self.roleId = roleId
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case key, permissions
        case roleId = "role_id"
    }
}

/// The stands a stand-limited office member sees (`PUT /v1/staff/{id}/branches`).
/// spec: StaffBranchesIn
public struct StaffBranchesIn: Codable, Sendable, Hashable {
    public let branchIds: [UUID]?

    public init(branchIds: [UUID]) { self.branchIds = branchIds }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchIds = "branch_ids"
    }
}

// MARK: the account

/// "פרופיל": the name and the language of emails and the back office (`PATCH /v1/auth/profile`).
/// spec: ProfileIn
public struct ProfileUpdateIn: Codable, Sendable, Hashable {
    /// `he` or `en`.
    public let locale: String?
    public let name: String?

    public init(name: String, locale: String) {
        self.name = name
        self.locale = locale
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case locale, name }
}

/// "החלפת סיסמה" (`POST /v1/auth/password`, 204; 422 when the current one is wrong).
/// spec: PasswordChangeIn
public struct AccountPasswordIn: Codable, Sendable, Hashable {
    public let currentPassword: String
    public let newPassword: String

    public init(currentPassword: String, newPassword: String) {
        self.currentPassword = currentPassword
        self.newPassword = newPassword
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case currentPassword = "current_password"
        case newPassword = "new_password"
    }
}

/// The sign-in mobile to verify (`POST /v1/auth/profile/phone`; 409 `signin-phone-taken`).
/// spec: SmsLoginStartIn
public struct SigninPhoneStartIn: Codable, Sendable, Hashable {
    public let phone: String

    public init(phone: String) { self.phone = phone }

    enum CodingKeys: String, CodingKey, CaseIterable { case phone }
}

/// The texted code for it (`POST /v1/auth/profile/phone/confirm`).
/// spec: SmsLoginVerifyIn
public struct SigninPhoneConfirmIn: Codable, Sendable, Hashable {
    public let code: String
    public let phone: String

    public init(phone: String, code: String) {
        self.phone = phone
        self.code = code
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case code, phone }
}

/// `UserOut.signin_phone_hint`, read next to `MeOut` (the shared model doesn't carry it).
public struct AccountMeExtras: Decodable, Sendable, Hashable {
    public let signinPhoneHint: String?

    public init(signinPhoneHint: String? = nil) { self.signinPhoneHint = signinPhoneHint }

    enum CodingKeys: String, CodingKey { case user }
    enum UserKeys: String, CodingKey { case signinPhoneHint = "signin_phone_hint" }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let user = try? c.nestedContainer(keyedBy: UserKeys.self, forKey: .user) {
            signinPhoneHint = try? user.decodeIfPresent(String.self, forKey: .signinPhoneHint)
        } else {
            signinPhoneHint = nil
        }
    }
}

public typealias AccountMe = Extended<MeOut, AccountMeExtras>

// MARK: linking another business

/// The other account's password checked (`POST /v1/auth/link-business/start` with `LoginIn`);
/// its second factor comes next. 409 `link-same-account`, `link-needs-2fa`, `link-no-business`.
/// spec: LinkBusinessStartOut
public struct LinkBusinessStartOut: Codable, Sendable, Hashable {
    /// `app` and/or `sms`.
    public let methods: [String]
    /// Where the SMS code went, when one was sent.
    public let phoneHint: String?
    public let token: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case methods
        case phoneHint = "phone_hint"
        case token
    }
}

/// spec: LinkBusinessFinishIn
public struct LinkBusinessFinishIn: Codable, Sendable, Hashable {
    public let code: String
    public let token: String

    public init(token: String, code: String) {
        self.token = token
        self.code = code
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case code, token }
}

/// The businesses that joined this account, and the account as it is now.
/// spec: LinkBusinessFinishOut
public struct LinkBusinessFinishOut: Codable, Sendable, Hashable {
    public let linked: [String]
    public let me: MeOut

    enum CodingKeys: String, CodingKey, CaseIterable { case linked, me }
}

// MARK: activity apps

/// One activity app the platform knows (Garmin, Strava, Apple Health, …).
/// spec: ProviderOut
public struct ActivityProviderOut: Codable, Sendable, Hashable, Identifiable {
    /// `available`, `demo`, `coming_soon`, `native_only`, `disabled`.
    public let availability: String
    public let connectedAt: Date?
    public let error: String?
    public let key: String
    /// `oauth` or `native`.
    public let kind: String
    public let lastSyncAt: Date?
    public let metrics: [String]
    public let name: String
    public let status: String

    public var id: String { key }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case availability
        case connectedAt = "connected_at"
        case error, key, kind
        case lastSyncAt = "last_sync_at"
        case metrics, name, status
    }
}

/// The business's activity settings: which apps clients may connect, and the default goal.
/// spec: ActivitySettingsOut
public struct ActivitySettingsOut: Codable, Sendable, Hashable {
    /// Connected clients per provider key.
    public let connected: [String: Int]
    public let defaultStepsGoal: Int
    public let disabledProviders: [String]
    public let providers: [ActivityProviderOut]

    enum CodingKeys: String, CodingKey, CaseIterable {
        case connected
        case defaultStepsGoal = "default_steps_goal"
        case disabledProviders = "disabled_providers"
        case providers
    }
}

/// spec: ActivitySettingsIn
public struct ActivitySettingsIn: Codable, Sendable, Hashable {
    public let defaultStepsGoal: Int
    public let disabledProviders: [String]?

    public init(defaultStepsGoal: Int, disabledProviders: [String]) {
        self.defaultStepsGoal = defaultStepsGoal
        self.disabledProviders = disabledProviders
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case defaultStepsGoal = "default_steps_goal"
        case disabledProviders = "disabled_providers"
    }
}

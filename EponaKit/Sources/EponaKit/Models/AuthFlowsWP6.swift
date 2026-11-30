import Foundation

// Sign-in flows beyond email + password (`app/modules/auth/router.py`, `auth/sms_login.py`,
// `stall_ops/partners.py`, `stall_ops/team_invites.py`, `stall_ops/team_join.py`): the office
// SMS-code sign-in, password reset (texted code or emailed link), email verification, and the
// invite links (office staff, stand employee, partner, team). Checked by `check-models.py`.

// MARK: office sign-in with a texted code (`POST /v1/auth/login/sms/start|verify`)

/// spec: SmsLoginStartIn
public struct SmsLoginStartIn: Codable, Sendable, Hashable {
    public let phone: String

    public init(phone: String) { self.phone = phone }

    enum CodingKeys: String, CodingKey, CaseIterable { case phone }
}

/// The same answer whether or not the number belongs to an account.
/// spec: SmsLoginStartOut
public struct SmsLoginStartOut: Codable, Sendable, Hashable {
    public let expiresIn: Int
    public let phoneHint: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case expiresIn = "expires_in"
        case phoneHint = "phone_hint"
    }
}

/// spec: SmsLoginVerifyIn
public struct SmsLoginVerifyIn: Codable, Sendable, Hashable {
    public let code: String
    public let phone: String

    public init(phone: String, code: String) {
        self.phone = phone
        self.code = code
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case code, phone }
}

// MARK: password reset (`/v1/auth/password/forgot`, `/reset`, `/reset/sms`)

/// The emailed link's token and the new password.
/// spec: PasswordResetIn
public struct PasswordResetIn: Codable, Sendable, Hashable {
    public let newPassword: String
    public let token: String

    public init(token: String, newPassword: String) {
        self.token = token
        self.newPassword = newPassword
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case newPassword = "new_password"
        case token
    }
}

/// The texted code, who asked (the same email or phone as the forgot request) and the new password.
/// spec: PasswordSmsResetIn
public struct PasswordSmsResetIn: Codable, Sendable, Hashable {
    public let code: String
    public let email: String?
    public let newPassword: String
    public let phone: String?

    public init(identity: ResetIdentity, code: String, newPassword: String) {
        self.code = code
        self.newPassword = newPassword
        switch identity {
        case .email(let value):
            email = value
            phone = nil
        case .phone(let value):
            email = nil
            phone = value
        }
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case code, email
        case newPassword = "new_password"
        case phone
    }
}

// MARK: email verification (`POST /v1/auth/email/verify`)

/// spec: EmailVerifyIn
public struct EmailVerifyIn: Codable, Sendable, Hashable {
    public let token: String

    public init(token: String) { self.token = token }

    enum CodingKeys: String, CodingKey, CaseIterable { case token }
}

// MARK: office staff invite (`/v1/invites/{token}`, `/v1/invites/accept`)

/// spec: InvitePreviewOut
public struct InvitePreviewOut: Codable, Sendable, Hashable {
    public let businessName: String
    public let email: String
    public let hasAccount: Bool
    /// `owner` or a staff role.
    public let role: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case businessName = "business_name"
        case email
        case hasAccount = "has_account"
        case role
    }
}

/// New people send a name and a new password; existing accounts confirm with their password.
/// spec: InviteAcceptIn
public struct InviteAcceptIn: Codable, Sendable, Hashable {
    public let name: String?
    public let password: String
    public let token: String

    public init(token: String, password: String, name: String?) {
        self.token = token
        self.password = password
        self.name = name
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case name, password, token }
}

// MARK: a stand employee's invite (`/v1/auth/employee-invite/{token}`)

/// spec: EmployeeInvitePreviewOut
public struct EmployeeInvitePreviewOut: Codable, Sendable, Hashable {
    public let businessName: String
    public let expiresAt: Date
    public let firstName: String
    public let logoUrl: String?
    /// E.164 (`+972541234567`).
    public let phone: String
    public let phoneHint: String
    public let primaryColor: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case businessName = "business_name"
        case expiresAt = "expires_at"
        case firstName = "first_name"
        case logoUrl = "logo_url"
        case phone
        case phoneHint = "phone_hint"
        case primaryColor = "primary_color"
    }
}

/// The station sign-in with the invite link's token (the code with the token uses the invite).
/// spec: StationAuthVerifyIn
public struct StationJoinVerifyIn: Codable, Sendable, Hashable {
    public let code: String
    public let inviteToken: String?
    public let phone: String

    public init(phone: String, code: String, inviteToken: String?) {
        self.phone = phone
        self.code = code
        self.inviteToken = inviteToken
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case code
        case inviteToken = "invite_token"
        case phone
    }
}

// MARK: a partner's invite (`/v1/auth/partner-invite/{token}[/start|/accept]`)

/// spec: PartnerInvitePreviewOut
public struct PartnerInvitePreviewOut: Codable, Sendable, Hashable {
    public let businessName: String
    public let expiresAt: Date
    /// A full account already uses this number: the code alone joins.
    public let hasAccount: Bool
    public let logoUrl: String?
    public let name: String
    public let phoneHint: String
    public let primaryColor: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case businessName = "business_name"
        case expiresAt = "expires_at"
        case hasAccount = "has_account"
        case logoUrl = "logo_url"
        case name
        case phoneHint = "phone_hint"
        case primaryColor = "primary_color"
    }
}

/// spec: PartnerCodeSentOut
public struct PartnerCodeSentOut: Codable, Sendable, Hashable {
    public let expiresIn: Int
    public let phoneHint: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case expiresIn = "expires_in"
        case phoneHint = "phone_hint"
    }
}

/// An existing account sends the code alone; a new one a name and a password too.
/// spec: PartnerAcceptIn
public struct PartnerAcceptIn: Codable, Sendable, Hashable {
    public let code: String
    public let name: String?
    public let password: String?

    public init(code: String, name: String? = nil, password: String? = nil) {
        self.code = code
        self.name = name
        self.password = password
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case code, name, password }
}

// MARK: a team link (`/v1/auth/team-invite/{token}[/start|/register]`)

/// spec: TeamInviteStandOut
public struct TeamInviteStandOut: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public let name: String

    enum CodingKeys: String, CodingKey, CaseIterable { case id, name }
}

/// spec: TeamInvitePreviewOut
public struct TeamInvitePreviewOut: Codable, Sendable, Hashable {
    public let businessName: String
    public let expiresAt: Date
    /// False once the link expired or filled up: it only signs in people already on the team.
    public let joiningOpen: Bool?
    public let logoUrl: String?
    /// `list` (the owner's list of phones) or `open` (anyone asks, a manager approves).
    public let mode: String?
    public let primaryColor: String?
    public let slotsLeft: Int
    public let stands: [TeamInviteStandOut]?

    public var isOpen: Bool { mode == "open" }
    public var acceptsNewPeople: Bool { joiningOpen ?? true }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case businessName = "business_name"
        case expiresAt = "expires_at"
        case joiningOpen = "joining_open"
        case logoUrl = "logo_url"
        case mode
        case primaryColor = "primary_color"
        case slotsLeft = "slots_left"
        case stands
    }
}

/// spec: TeamInviteStartIn
public struct TeamInviteStartIn: Codable, Sendable, Hashable {
    public let phone: String

    public init(phone: String) { self.phone = phone }

    enum CodingKeys: String, CodingKey, CaseIterable { case phone }
}

/// spec: TeamInviteStartOut
public struct TeamInviteStartOut: Codable, Sendable, Hashable {
    public let phoneHint: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case phoneHint = "phone_hint"
    }
}

/// spec: TeamJoinOut
public struct TeamJoinOut: Codable, Sendable, Hashable {
    public let businessName: String
    /// Already one of the business's employees: signed in to that account, no request.
    public let signedIn: Bool?
    /// `awaiting`, `approved` or `rejected`.
    public let status: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case businessName = "business_name"
        case signedIn = "signed_in"
        case status
    }
}

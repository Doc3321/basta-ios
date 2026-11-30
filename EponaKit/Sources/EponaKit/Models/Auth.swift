import Foundation

// Back-office auth (`app/modules/auth/router.py`). Hand-written Codable models for the
// endpoints the app uses; `scripts/check-models.py` and `SpecConformanceTests` compare every
// `/// spec:` type with `packages/api-client/openapi.json`.

/// A String-backed enum that keeps working when the API adds a value.
public protocol OpenEnum: RawRepresentable, Codable, Sendable, Hashable where RawValue == String {
    static var unknownValue: Self { get }
}

extension OpenEnum {
    public init(from decoder: any Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: raw) ?? Self.unknownValue
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(rawValue)
    }
}

public enum MfaState: String, OpenEnum {
    case setup, verify, ok
    case unknown
    public static var unknownValue: MfaState { .unknown }
}

public enum MfaMethod: String, OpenEnum {
    case app, sms
    case unknown
    public static var unknownValue: MfaMethod { .unknown }
}

/// spec: AuthOptionsOut
public struct AuthOptionsOut: Codable, Sendable, Hashable {
    public let apple: Bool
    /// Apple's web flow (the web office and the Android app). This app keeps native Apple.
    public let appleWeb: Bool
    public let google: Bool
    public let sms: Bool

    public init(apple: Bool, appleWeb: Bool = false, google: Bool, sms: Bool) {
        self.apple = apple
        self.appleWeb = appleWeb
        self.google = google
        self.sms = sms
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case apple
        case appleWeb = "apple_web"
        case google, sms
    }

    /// Tolerant: an API from before a provider existed simply omits its key, which means "off"
    /// (a strict decode would hide every button).
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        apple = try c.decodeIfPresent(Bool.self, forKey: .apple) ?? false
        appleWeb = try c.decodeIfPresent(Bool.self, forKey: .appleWeb) ?? false
        google = try c.decodeIfPresent(Bool.self, forKey: .google) ?? false
        sms = try c.decodeIfPresent(Bool.self, forKey: .sms) ?? false
    }
}

/// The one-time code from `epona-business://auth/google?code=…` and the PKCE verifier that only
/// this app instance knows (`POST /v1/auth/native/exchange`).
/// spec: NativeExchangeIn
public struct NativeExchangeIn: Codable, Sendable, Hashable {
    public let code: String
    public let codeVerifier: String

    public init(code: String, codeVerifier: String) {
        self.code = code
        self.codeVerifier = codeVerifier
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case code
        case codeVerifier = "code_verifier"
    }
}

/// Sign in with Apple: the identity token and the raw nonce whose SHA-256 the request carried
/// (`POST /v1/auth/apple`).
/// spec: AppleSignInIn
public struct AppleSignInIn: Codable, Sendable, Hashable {
    public let identityToken: String
    public let nonce: String

    public init(identityToken: String, nonce: String) {
        self.identityToken = identityToken
        self.nonce = nonce
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case identityToken = "identity_token"
        case nonce
    }
}

/// spec: LoginIn
public struct LoginIn: Codable, Sendable, Hashable {
    /// The account's email, or (accounts without one, e.g. a partner who joined by SMS)
    /// `phone`: exactly one of the two.
    public let email: String?
    public let phone: String?
    public let password: String

    public init(email: String, password: String) {
        self.email = email
        self.phone = nil
        self.password = password
    }

    public init(phone: String, password: String) {
        self.email = nil
        self.phone = phone
        self.password = password
    }

    /// What the person typed in the one "email or phone" field: no "@" and mostly digits is a
    /// phone number.
    public init(identifier: String, password: String) {
        let raw = identifier.trimmingCharacters(in: .whitespaces)
        let digits = raw.filter(\.isNumber).count
        if !raw.contains("@") && digits >= 9 {
            self.init(phone: raw, password: password)
        } else {
            self.init(email: raw, password: password)
        }
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case email, phone, password }
}

/// spec: MeOut
public struct MeOut: Codable, Sendable, Hashable {
    public let business: ActiveBusinessOut?
    public let businesses: [BusinessOut]
    public let mfa: MfaState
    public let user: UserOut

    public init(business: ActiveBusinessOut?, businesses: [BusinessOut], mfa: MfaState, user: UserOut) {
        self.business = business
        self.businesses = businesses
        self.mfa = mfa
        self.user = user
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case business, businesses, mfa, user }
}

/// spec: ActiveBusinessOut
public struct ActiveBusinessOut: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public let name: String
    public let permissions: [String]
    public let role: String
    public let slug: String

    public init(id: UUID, name: String, permissions: [String], role: String, slug: String) {
        self.id = id
        self.name = name
        self.permissions = permissions
        self.role = role
        self.slug = slug
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case id, name, permissions, role, slug }
}

/// spec: BusinessOut
public struct BusinessOut: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public let name: String
    public let role: String
    public let slug: String

    public init(id: UUID, name: String, role: String, slug: String) {
        self.id = id
        self.name = name
        self.role = role
        self.slug = slug
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case id, name, role, slug }
}

/// spec: UserOut
public struct UserOut: Codable, Sendable, Hashable, Identifiable {
    public let email: String
    public let emailVerified: Bool?
    public let hasPassword: Bool?
    public let id: UUID
    public let isPlatformAdmin: Bool
    public let locale: String
    public let mfaEnabled: Bool
    public let mfaMethods: [MfaMethod]?
    public let mfaPhoneHint: String?
    public let name: String

    public init(
        email: String, id: UUID, locale: String, mfaEnabled: Bool, name: String,
        mfaMethods: [MfaMethod]? = nil, mfaPhoneHint: String? = nil
    ) {
        self.email = email
        self.emailVerified = true
        self.hasPassword = true
        self.id = id
        self.isPlatformAdmin = false
        self.locale = locale
        self.mfaEnabled = mfaEnabled
        self.mfaMethods = mfaMethods
        self.mfaPhoneHint = mfaPhoneHint
        self.name = name
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case email
        case emailVerified = "email_verified"
        case hasPassword = "has_password"
        case id
        case isPlatformAdmin = "is_platform_admin"
        case locale
        case mfaEnabled = "mfa_enabled"
        case mfaMethods = "mfa_methods"
        case mfaPhoneHint = "mfa_phone_hint"
        case name
    }
}

/// spec: MfaVerifyIn
public struct MfaVerifyIn: Codable, Sendable, Hashable {
    public let code: String

    public init(code: String) { self.code = code }

    enum CodingKeys: String, CodingKey, CaseIterable { case code }
}

/// spec: MfaVerifyOut
public struct MfaVerifyOut: Codable, Sendable, Hashable {
    public let me: MeOut
    public let recoveryCodes: [String]?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case me
        case recoveryCodes = "recovery_codes"
    }
}

/// spec: MfaSmsSentOut
public struct MfaSmsSentOut: Codable, Sendable, Hashable {
    public let expiresIn: Int
    public let phoneHint: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case expiresIn = "expires_in"
        case phoneHint = "phone_hint"
    }
}

/// spec: MfaSetupOut
public struct MfaSetupOut: Codable, Sendable, Hashable {
    public let otpauthUri: String
    public let secret: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case otpauthUri = "otpauth_uri"
        case secret
    }
}

/// spec: MfaPhoneIn
public struct MfaPhoneIn: Codable, Sendable, Hashable {
    public let phone: String

    public init(phone: String) { self.phone = phone }

    enum CodingKeys: String, CodingKey, CaseIterable { case phone }
}

/// spec: MfaPhoneConfirmIn
public struct MfaPhoneConfirmIn: Codable, Sendable, Hashable {
    public let code: String
    public let phone: String

    public init(code: String, phone: String) {
        self.code = code
        self.phone = phone
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case code, phone }
}

/// spec: SwitchBusinessIn
public struct SwitchBusinessIn: Codable, Sendable, Hashable {
    public let slug: String

    public init(slug: String) { self.slug = slug }

    enum CodingKeys: String, CodingKey, CaseIterable { case slug }
}

/// spec: PasswordForgotIn
public struct PasswordForgotIn: Codable, Sendable, Hashable {
    public let email: String?
    public let phone: String?

    public init(email: String?, phone: String? = nil) {
        self.email = email
        self.phone = phone
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case email, phone }
}

/// spec: TenantPublic
public struct TenantPublic: Codable, Sendable, Hashable {
    public let appName: String?
    public let defaultLocale: String?
    public let hasLogo: Bool?
    public let iconsVersion: String?
    public let name: String
    public let shortName: String?
    public let slug: String
    public let theme: [String: String]?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case appName = "app_name"
        case defaultLocale = "default_locale"
        case hasLogo = "has_logo"
        case iconsVersion = "icons_version"
        case name
        case shortName = "short_name"
        case slug
        case theme
    }
}

/// spec: NativeTokenIn
public struct NativeTokenIn: Codable, Sendable, Hashable {
    public let platform: String
    /// `business_app`: this app (sent with the platform's APNs key, not a store app's).
    public let target: String?
    public let token: String

    public init(token: String) {
        self.platform = "ios"
        self.target = "business_app"
        self.token = token
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case platform, target, token }
}

/// spec: NativeTokenRemoveIn
public struct NativeTokenRemoveIn: Codable, Sendable, Hashable {
    public let token: String

    public init(token: String) { self.token = token }

    enum CodingKeys: String, CodingKey, CaseIterable { case token }
}

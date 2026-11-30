import Foundation

/// A `multipart/form-data` body with text fields and an optional file part (the open team
/// link's join request: `POST /v1/auth/team-invite/{token}/register`).
public struct MultipartForm: Sendable, Hashable {
    public let boundary: String
    public private(set) var body = Data()

    public var contentType: String { "multipart/form-data; boundary=\(boundary)" }

    public init(boundary: String = "epona-\(UUID().uuidString)") {
        self.boundary = boundary
    }

    public mutating func add(_ name: String, _ value: String) {
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".utf8))
        body.append(Data(value.utf8))
        body.append(Data("\r\n".utf8))
    }

    public mutating func add(file: Data, name: String, filename: String = "photo.jpg", mime: String = "image/jpeg") {
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"\(name)\"; filename=\"\(filename)\"\r\n".utf8))
        body.append(Data("Content-Type: \(mime)\r\n\r\n".utf8))
        body.append(file)
        body.append(Data("\r\n".utf8))
    }

    /// The closing boundary; call once, after the last part.
    public func finished() -> Data {
        var out = body
        out.append(Data("--\(boundary)--\r\n".utf8))
        return out
    }
}

extension API {
    /// Turnstile token header of the public forms (`app/core/captcha.py`). The app has no widget:
    /// it sends none, which passes while the API runs the demo verifier (no
    /// `TURNSTILE_SECRET_KEY`) and answers 403 `captcha-failed` once Turnstile is live.
    public static let captchaHeader = "x-epona-captcha"

    // MARK: office sign-in with a texted code (`auth/sms_login.py`)

    /// Captcha; the same 202 whether or not the number is on an account.
    public static func startSmsLogin(_ body: SmsLoginStartIn) -> Endpoint<SmsLoginStartOut> {
        .json(.post, "/v1/auth/login/sms/start", body)
    }
    /// Sets the session cookie; `mfa` says whether an authenticator code is still needed.
    public static func verifySmsLogin(_ body: SmsLoginVerifyIn) -> Endpoint<MeOut> {
        .json(.post, "/v1/auth/login/sms/verify", body)
    }

    // MARK: password reset (`auth/router.py`; `forgotPassword` is in Endpoints.swift)

    /// The emailed link (`/reset-password?token=…`): signs every session out.
    public static func resetPassword(_ body: PasswordResetIn) -> Endpoint<NoContent> {
        .json(.post, "/v1/auth/password/reset", body)
    }
    /// The texted code from the forgot request: signs every session out.
    public static func resetPasswordWithCode(_ body: PasswordSmsResetIn) -> Endpoint<NoContent> {
        .json(.post, "/v1/auth/password/reset/sms", body)
    }

    // MARK: email verification

    public static func confirmEmailVerification(_ body: EmailVerifyIn) -> Endpoint<NoContent> {
        .json(.post, "/v1/auth/email/verify", body)
    }
    /// A new link to the signed-in account's email.
    public static func sendEmailVerification() -> Endpoint<JSONValue> {
        .init(.post, "/v1/auth/email/verification")
    }

    // MARK: invites (tokens are checked by `AuthLink.cleanToken` before they reach a path)

    public static func previewInvite(_ token: String) -> Endpoint<InvitePreviewOut> {
        .init(.get, "/v1/invites/\(token)")
    }
    public static func acceptInvite(_ body: InviteAcceptIn) -> Endpoint<MeOut> {
        .json(.post, "/v1/invites/accept", body)
    }
    public static func previewEmployeeInvite(_ token: String) -> Endpoint<EmployeeInvitePreviewOut> {
        .init(.get, "/v1/auth/employee-invite/\(token)")
    }
    /// The station sign-in with the invite's token (uses up an employee or list invite).
    public static func verifyStationJoin(_ body: StationJoinVerifyIn) -> Endpoint<JSONValue> {
        .json(.post, "/v1/station/auth/verify", body)
    }
    public static func previewPartnerInvite(_ token: String) -> Endpoint<PartnerInvitePreviewOut> {
        .init(.get, "/v1/auth/partner-invite/\(token)")
    }
    /// Captcha; texts a code to the invited number.
    public static func startPartnerInvite(_ token: String) -> Endpoint<PartnerCodeSentOut> {
        .init(.post, "/v1/auth/partner-invite/\(token)/start")
    }
    public static func acceptPartnerInvite(_ token: String, _ body: PartnerAcceptIn) -> Endpoint<MeOut> {
        .json(.post, "/v1/auth/partner-invite/\(token)/accept", body)
    }
    public static func previewTeamInvite(_ token: String) -> Endpoint<TeamInvitePreviewOut> {
        .init(.get, "/v1/auth/team-invite/\(token)")
    }
    /// Captcha; texts the code only to a phone the link accepts (the same answer otherwise).
    public static func startTeamInvite(_ token: String, _ body: TeamInviteStartIn) -> Endpoint<TeamInviteStartOut> {
        .json(.post, "/v1/auth/team-invite/\(token)/start", body)
    }
    /// An open link's join request (multipart: phone, name, code, optional photo). Captcha.
    public static func registerTeamInvite(_ token: String, form: MultipartForm) -> Endpoint<TeamJoinOut> {
        .init(.post, "/v1/auth/team-invite/\(token)/register", body: form.finished(), contentType: form.contentType)
    }

    // MARK: branding and the business's name (`tenants/router.py`, `settings:manage`)

    public static func getBranding() -> Endpoint<BrandingOut> { .init(.get, "/v1/branding") }
    public static func updateBranding(_ body: BrandingIn) -> Endpoint<BrandingOut> { .json(.put, "/v1/branding", body) }
    public static func checkContrast(_ body: ContrastIn) -> Endpoint<ContrastReport> {
        .json(.post, "/v1/branding/contrast", body)
    }
    /// PNG, JPEG or WebP up to 5 MB, field `file`.
    public static func uploadLogo(_ image: Data, mime: String = "image/jpeg", boundary: String = "epona-\(UUID().uuidString)") -> Endpoint<BrandingOut> {
        let part = Multipart(file: image, filename: mime == "image/png" ? "logo.png" : "logo.jpg", mime: mime, boundary: boundary)
        return .init(.post, "/v1/branding/logo", body: part.body, contentType: part.contentType)
    }
    public static func deleteLogo() -> Endpoint<BrandingOut> { .init(.delete, "/v1/branding/logo") }
    /// The logo as the generated app icon (behind the session).
    public static func brandingIconPath(version: String?) -> String {
        "/v1/branding/icons/icon-192.png" + (version.map { "?v=\($0)" } ?? "")
    }
    public static func updateBusiness(_ body: BusinessSettingsIn) -> Endpoint<TenantPublic> {
        .json(.put, "/v1/business", body)
    }

    // MARK: WhatsApp (`whatsapp/router.py`)

    public static func getWhatsAppSettings() -> Endpoint<WhatsAppSettingsOut> { .init(.get, "/v1/whatsapp/settings") }
    public static func updateWhatsAppSettings(_ body: WhatsAppSettingsIn) -> Endpoint<WhatsAppSettingsOut> {
        .json(.put, "/v1/whatsapp/settings", body)
    }
    /// Owner, fresh second factor (403 `reverify-required`).
    public static func connectWhatsAppNumber(_ body: OwnNumberIn) -> Endpoint<WhatsAppSettingsOut> {
        .json(.put, "/v1/whatsapp/number", body)
    }
    /// Back to the shared number. Owner, fresh second factor.
    public static func disconnectWhatsAppNumber() -> Endpoint<WhatsAppSettingsOut> { .init(.delete, "/v1/whatsapp/number") }
    public static func listWhatsAppTemplates() -> Endpoint<[WhatsAppTemplateOut]> { .init(.get, "/v1/whatsapp/templates") }

    // MARK: the app builder (`hub/router.py`; reads for members, writes for owners)

    public static func listAppBuilderFeatures() -> Endpoint<[AppFeatureOut]> { .init(.get, "/v1/app-features") }
    public static func saveAppLayout(_ body: LayoutIn) -> Endpoint<[AppFeatureOut]> { .json(.put, "/v1/app-features", body) }
    public static func setFeatureTab(_ key: String, _ body: TabIn) -> Endpoint<AppFeatureOut> {
        .json(.put, "/v1/app-features/\(AppBuilderRules.pathSafe(key))/tab", body)
    }
    public static func listLayoutPresets() -> Endpoint<[LayoutPresetOut]> { .init(.get, "/v1/app-layout/presets") }
    public static func applyLayoutPreset(_ key: String) -> Endpoint<[AppFeatureOut]> {
        .init(.post, "/v1/app-layout/presets/\(AppBuilderRules.pathSafe(key))")
    }
}

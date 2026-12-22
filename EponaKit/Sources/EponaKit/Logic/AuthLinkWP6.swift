import Foundation

// Links from emails and texts that open the app (Associated Domains on the office host,
// `applinks:app.eponaapp.com`), and the pure rules of the sign-in, invite and presence screens.
// Mirrors the web's `office/(public)` pages, `sms-login-logic.ts`, `PasswordResetForms.tsx::toIdentity`,
// `team-logic.ts::detailsReady` and `hub/features.ts`. Unit-tested in `AuthLinkWP6Tests`.

/// A signed-out (or any) person's link into a sign-in flow.
public enum AuthLink: Hashable, Sendable, Identifiable {
    /// `/invite?token=…`: an office staff invitation (email).
    case staffInvite(token: String)
    /// `/join/employee/<token>`: a stand employee's invite.
    case employeeInvite(token: String)
    /// `/join/partner/<token>`: a partner (another owner).
    case partnerInvite(token: String)
    /// `/join/team/<token>`: a team link from the WhatsApp group.
    case teamInvite(token: String)
    /// `/reset-password?token=…`: the emailed reset link.
    case resetPassword(token: String)
    /// `/verify-email?token=…`.
    case verifyEmail(token: String)
    /// `/forgot-password`.
    case forgotPassword

    public var id: Self { self }

    /// What a universal link on the office host opens: an auth flow, an office path for the
    /// signed-in app (`DeepLink.route(forWebPath:)`), or nothing (another host, a broken link).
    public enum Target: Hashable, Sendable {
        case auth(AuthLink)
        case office(String)
        case ignore
    }

    public static func target(for url: URL, officeHost: String) -> Target {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = url.host?.lowercased(), host == officeHost.lowercased()
        else { return .ignore }
        var parts = url.pathComponents.filter { $0 != "/" }
        if parts.first == "en" || parts.first == "he" { parts.removeFirst() }
        let token = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "token" }?.value
        switch parts.first ?? "" {
        case "invite":
            return cleanToken(token, min: 20).map { Target.auth(.staffInvite(token: $0)) } ?? .ignore
        case "reset-password":
            return cleanToken(token, min: 20).map { Target.auth(.resetPassword(token: $0)) } ?? .auth(.forgotPassword)
        case "verify-email":
            return cleanToken(token, min: 20).map { Target.auth(.verifyEmail(token: $0)) } ?? .ignore
        case "forgot-password":
            return .auth(.forgotPassword)
        case "join" where parts.count == 3:
            guard let clean = cleanToken(parts[2], min: 8, max: 128) else { return .ignore }
            switch parts[1] {
            case "employee": return .auth(.employeeInvite(token: clean))
            case "partner": return .auth(.partnerInvite(token: clean))
            case "team": return .auth(.teamInvite(token: clean))
            default: return .ignore
            }
        case "login", "station-login", "mfa":
            // The app's own first screen; the web's `?next=` says where to go after it.
            return returnTarget(url, officeHost: officeHost)
        case "", "signup":
            // Sign-up stays on the web.
            return .ignore
        default:
            var path = "/" + parts.joined(separator: "/")
            if let query = url.query, !query.isEmpty { path += "?" + query }
            return .office(path)
        }
    }

    /// `?next=`: a path on this same host and nothing else (the web's `safeNext`).
    private static func returnTarget(_ url: URL, officeHost: String) -> Target {
        let next = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "next" }?.value ?? ""
        guard next.count <= 600, next.hasPrefix("/"), !next.hasPrefix("//"), !next.contains("\\"),
              let asked = URL(string: next, relativeTo: url)?.absoluteURL,
              case .office(let path) = target(for: asked, officeHost: officeHost)
        else { return .ignore }
        return .office(path)
    }

    /// A token as it may go into a path: URL-safe characters only, within the API's lengths.
    public static func cleanToken(_ raw: String?, min: Int = 1, max: Int = 200) -> String? {
        guard let raw, raw.count >= min, raw.count <= max else { return nil }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.~")
        guard raw.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        return raw
    }
}

/// Who resets a password: the account's email, or the mobile verified for sign-in codes.
public enum ResetIdentity: Hashable, Sendable {
    case email(String)
    case phone(String)

    /// The web's `toIdentity`: anything with "@" is an email.
    public init(typed raw: String) {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        self = value.contains("@") ? .email(value) : .phone(value)
    }

    public var forgotBody: PasswordForgotIn {
        switch self {
        case .email(let value): PasswordForgotIn(email: value)
        case .phone(let value): PasswordForgotIn(email: nil, phone: value)
        }
    }

    /// Enough to ask: an email with "@" and a dot after it, or nine digits.
    public var plausible: Bool {
        switch self {
        case .email(let value):
            guard let at = value.firstIndex(of: "@") else { return false }
            return value[value.index(after: at)...].contains(".") && value.count >= 5
        case .phone(let value):
            return value.filter(\.isNumber).count >= 9
        }
    }
}

/// Phone and code fields of the SMS flows.
public enum AuthInput {
    /// Digits only, at most six (a paste like "123 456").
    public static func code(_ raw: String) -> String { String(raw.filter(\.isNumber).prefix(6)) }

    /// What a phone field sends: digits and a leading "+" only.
    public static func phone(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = trimmed.filter(\.isNumber)
        return trimmed.hasPrefix("+") ? "+" + digits : digits
    }

    /// An Israeli mobile as typed: 05X + 7 digits, with or without +972 / 972 and separators.
    public static func looksLikeMobile(_ raw: String) -> Bool {
        var digits = raw.filter(\.isNumber)
        if digits.hasPrefix("00972") { digits.removeFirst(2) }
        if digits.hasPrefix("9720") { digits = "972" + digits.dropFirst(4) }
        if digits.hasPrefix("972") { digits = "0" + digits.dropFirst(3) }
        if digits.count == 9, digits.hasPrefix("5") { digits = "0" + digits }
        return digits.count == 10 && digits.hasPrefix("05")
    }

    /// E.164 → the local form people know (`+972541234567` → `0541234567`).
    public static func localPhone(_ e164: String) -> String {
        e164.hasPrefix("+972") ? "0" + e164.dropFirst(4) : e164
    }

    /// The API's minimum for new passwords.
    public static let minPassword = 10

    /// An open team link's details step (`team-logic.ts::detailsReady`).
    public static func joinDetailsReady(name: String, phone: String) -> Bool {
        collapse(name).count >= 2 && phone.filter(\.isNumber).count >= 9
    }

    /// Trimmed, inner runs of spaces collapsed.
    public static func collapse(_ raw: String) -> String {
        raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// The API answered that the Turnstile check failed: the app can't show the widget.
    public static func isCaptchaFailure(_ error: APIError?) -> Bool {
        error?.problem?.key == "captcha-failed"
    }
}

// MARK: business presence settings

/// The presence screens an office path opens (`/settings/branding`, `/settings/whatsapp`,
/// `/app-builder`).
public enum BusinessPresenceScreen: String, Hashable, Sendable, CaseIterable {
    case branding, whatsapp, appBuilder

    public static func forWebPath(_ parts: [String]) -> BusinessPresenceScreen? {
        switch parts {
        case ["settings", "branding"]: .branding
        case ["settings", "whatsapp"]: .whatsapp
        case ["app-builder"]: .appBuilder
        default: nil
        }
    }
}

/// Colours the API accepts (`^#[0-9A-Fa-f]{6}$`).
public enum BrandHex {
    /// "1e5b47", " #1E5B47 " → "#1E5B47"; nil when it isn't a colour.
    public static func normalize(_ raw: String) -> String? {
        var v = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if !v.hasPrefix("#") { v = "#" + v }
        guard v.count == 7 else { return nil }
        let hex = v.dropFirst()
        guard hex.allSatisfy({ $0.isHexDigit }) else { return nil }
        return v
    }

    /// Red, green, blue in 0…1, for a preview swatch.
    public static func components(_ hex: String) -> (Double, Double, Double)? {
        guard let v = normalize(hex), let n = UInt32(v.dropFirst(), radix: 16) else { return nil }
        let r = Double((n >> 16) & 0xFF) / 255
        let g = Double((n >> 8) & 0xFF) / 255
        let b = Double(n & 0xFF) / 255
        return (r, g, b)
    }

    /// "#RRGGBB" from 0…1 components (the colour picker's answer).
    public static func string(red: Double, green: Double, blue: Double) -> String {
        let r = Int((min(max(red, 0), 1) * 255).rounded())
        let g = Int((min(max(green, 0), 1) * 255).rounded())
        let b = Int((min(max(blue, 0), 1) * 255).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    /// Minimum ratios the editor shows next to each colour (text on primary 4.5:1, accent 3:1).
    public static let primaryMin = 4.5
    public static let accentMin = 3.0
}

/// The app builder's rules (`hub/features.ts`, `AppBuilder.tsx`).
public enum AppBuilderRules {
    public static let customPrefix = "custom:"

    /// Catalog features with a client app screen (`CLIENT_NAV`); the rest are office tools.
    public static let clientCapable: Set<String> = [
        "workouts", "nutrition", "fasting", "measurements", "transformation", "checkins", "chat",
        "community", "assistant", "booking", "appointments", "forms", "payments", "resources",
        "subscriptions", "gift_cards", "shop", "orders", "loyalty", "invoicing", "stall_location",
    ]

    public static func isCustom(_ key: String) -> Bool { key.hasPrefix(customPrefix) }

    public static func canShowInClient(_ key: String) -> Bool { isCustom(key) || clientCapable.contains(key) }

    /// A key as a path segment: feature keys are `[a-z0-9_:-]`; anything else is dropped.
    public static func pathSafe(_ key: String) -> String {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_:-")
        return String(key.unicodeScalars.filter { allowed.contains($0) })
    }

    public static func label(_ f: AppFeatureOut, english: Bool) -> String {
        if english { return f.labelEn.isEmpty ? f.labelHe : f.labelEn }
        return f.labelHe.isEmpty ? f.labelEn : f.labelHe
    }

    /// The name in the client app's tab bar: the business's tab name, else the feature's own.
    public static func tabLabel(_ f: AppFeatureOut, english: Bool) -> String {
        let chosen = english ? (f.tabLabelEn ?? f.tabLabelHe) : (f.tabLabelHe ?? f.tabLabelEn)
        if let chosen, !chosen.trimmingCharacters(in: .whitespaces).isEmpty { return chosen }
        return label(f, english: english)
    }

    /// Sorted by position (the app's order).
    public static func ordered(_ list: [AppFeatureOut]) -> [AppFeatureOut] {
        list.sorted { $0.position < $1.position }
    }

    /// What `PUT /v1/app-features` saves: every feature in the shown order.
    public static func layout(_ list: [AppFeatureOut], enabled: [String: Bool], placement: [String: FeaturePlacement]) -> LayoutIn {
        LayoutIn(items: list.map { f in
            let place = placement[f.key] ?? f.placement
            return LayoutItemIn(
                key: f.key, enabled: enabled[f.key] ?? f.enabled,
                placement: place == .unknown ? nil : place.rawValue)
        })
    }
}

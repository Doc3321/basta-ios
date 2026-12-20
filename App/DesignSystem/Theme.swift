import EponaKit
import SwiftUI
import UIKit

extension Color {
    /// A light/dark colour from 0–255 components (the generated tokens use this).
    static func dynamic(light: (Int, Int, Int), dark: (Int, Int, Int)) -> Color {
        Color(uiColor: UIColor { traits in
            let c = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(c.0) / 255, green: CGFloat(c.1) / 255, blue: CGFloat(c.2) / 255, alpha: 1)
        })
    }

    /// A light colour from components and the dark side of an existing (token) colour.
    static func dynamic(light: (Int, Int, Int), darkFrom token: Color) -> Color {
        let dark = UIColor(token).resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
        return Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? dark
                : UIColor(red: CGFloat(light.0) / 255, green: CGFloat(light.1) / 255, blue: CGFloat(light.2) / 255, alpha: 1)
        })
    }

    /// A tenant colour the API validated ("#RRGGBB" only, like `src/lib/tenant-theme.ts`).
    static func tenant(_ value: String?) -> (Int, Int, Int)? {
        guard let value, value.count == 7, value.first == "#",
              let n = Int(value.dropFirst(), radix: 16)
        else { return nil }
        return ((n >> 16) & 0xFF, (n >> 8) & 0xFF, n & 0xFF)
    }
}

/// The business's accent. Tenant tokens recolour the light theme; the dark theme keeps Epona's
/// tuned meadow so contrast holds (the web does the same in `globals.css`).
@MainActor
@Observable
final class Theme {
    private(set) var accent: Color = BrandColor.meadow
    private(set) var onAccent: Color = BrandColor.onMeadow
    private(set) var businessName = ""
    /// The business icon (an API path, loaded through the session by `RemoteImage`).
    private(set) var logoPath: String?

    func apply(_ tenant: TenantPublic?, environment: AppEnvironment) {
        businessName = tenant?.appName ?? tenant?.name ?? ""
        if let light = Color.tenant(tenant?.theme?["meadow"]) {
            accent = Color.dynamic(light: light, darkFrom: BrandColor.meadow)
            if let on = Color.tenant(tenant?.theme?["on-meadow"]) {
                onAccent = Color.dynamic(light: on, darkFrom: BrandColor.onMeadow)
            }
        } else {
            accent = BrandColor.meadow
            onAccent = BrandColor.onMeadow
        }
        if tenant?.hasLogo == true {
            logoPath = API.tenantIconPath()
        } else {
            logoPath = nil
        }
    }
}

/// Motion that respects Reduce Motion: springs become instant changes.
enum Motion {
    static func spring(_ reduce: Bool) -> Animation? {
        reduce ? nil : .spring(response: 0.38, dampingFraction: 0.82)
    }

    static func snappy(_ reduce: Bool) -> Animation? {
        reduce ? nil : .snappy(duration: 0.25)
    }
}

extension AppLocale {
    /// The app's language as SwiftUI resolves it (String Catalogs follow the system / per-app
    /// language setting; Hebrew is the development language).
    static var current: AppLocale {
        if ReviewAccount.englishForced { return .en }
        return AppLocale(identifier: Bundle.main.preferredLocalizations.first ?? "he")
    }
}

/// Formatting bound to the current locale, so views don't pass it around.
struct Fmt {
    let locale: AppLocale

    func money(_ agorot: Int, always: Bool = false) -> String {
        Money.format(agorot, locale: locale, agorotMode: always ? .always : .auto)
    }

    func compact(_ agorot: Int) -> String { Money.compact(agorot, locale: locale) }
    func signedMoney(_ agorot: Int) -> String { Money.signed(agorot, locale: locale) }
    func change(_ now: Int, vs base: Int) -> String? { NumberText.change(now, vs: base, locale: locale) }
    func number(_ v: Double) -> String { NumberText.number(v, locale: locale) }
    func clock(_ date: Date) -> String { Bidi.ltr(JerusalemTime.clock(date)) }
    func phone(_ value: String?) -> String { PhoneText.format(value) }
}

private struct FmtKey: EnvironmentKey {
    static let defaultValue = Fmt(locale: .he)
}

extension EnvironmentValues {
    var fmt: Fmt {
        get { self[FmtKey.self] }
        set { self[FmtKey.self] = newValue }
    }
}

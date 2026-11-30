import Foundation

// The business's presence settings (`app/modules/tenants/router.py`, `app/modules/whatsapp`,
// `app/modules/hub`): branding (names, colours with the API's contrast check, font, logo), the
// business name, WhatsApp (switches, own number, templates) and the app builder (features in
// order, on/off, where each shows, tab names, layout presets). Checked by `check-models.py`.

// MARK: branding (`/v1/branding`, `settings:manage`)

/// The API's readability verdict for the two colours (the authority; the screen never computes it).
/// spec: ContrastReport
public struct ContrastReport: Codable, Sendable, Hashable {
    public let accentRatio: Double
    public let accentText: String
    public let ok: Bool
    public let primaryRatio: Double
    public let primaryText: String
    public let problems: [String]

    enum CodingKeys: String, CodingKey, CaseIterable {
        case accentRatio = "accent_ratio"
        case accentText = "accent_text"
        case ok
        case primaryRatio = "primary_ratio"
        case primaryText = "primary_text"
        case problems
    }
}

/// spec: BrandingOut
public struct BrandingOut: Codable, Sendable, Hashable {
    public let accentColor: String
    public let appName: String
    public let appUrl: String
    public let assistantName: String?
    public let clientTabCount: Int?
    public let contrast: ContrastReport
    public let defaultLocale: String
    public let defaultTheme: String?
    public let displayFont: String
    public let hasLogo: Bool
    public let iconsVersion: String?
    public let primaryColor: String
    public let shortName: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case accentColor = "accent_color"
        case appName = "app_name"
        case appUrl = "app_url"
        case assistantName = "assistant_name"
        case clientTabCount = "client_tab_count"
        case contrast
        case defaultLocale = "default_locale"
        case defaultTheme = "default_theme"
        case displayFont = "display_font"
        case hasLogo = "has_logo"
        case iconsVersion = "icons_version"
        case primaryColor = "primary_color"
        case shortName = "short_name"
    }
}

/// spec: BrandingIn
public struct BrandingIn: Codable, Sendable, Hashable {
    public let accentColor: String
    public let appName: String
    public let assistantName: String?
    public let defaultLocale: String?
    public let defaultTheme: String?
    public let displayFont: String?
    public let primaryColor: String
    public let shortName: String

    public init(
        accentColor: String, appName: String, assistantName: String?, defaultLocale: String,
        defaultTheme: String, displayFont: String, primaryColor: String, shortName: String
    ) {
        self.accentColor = accentColor
        self.appName = appName
        self.assistantName = assistantName
        self.defaultLocale = defaultLocale
        self.defaultTheme = defaultTheme
        self.displayFont = displayFont
        self.primaryColor = primaryColor
        self.shortName = shortName
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case accentColor = "accent_color"
        case appName = "app_name"
        case assistantName = "assistant_name"
        case defaultLocale = "default_locale"
        case defaultTheme = "default_theme"
        case displayFont = "display_font"
        case primaryColor = "primary_color"
        case shortName = "short_name"
    }
}

/// spec: ContrastIn
public struct ContrastIn: Codable, Sendable, Hashable {
    public let accentColor: String
    public let primaryColor: String

    public init(primaryColor: String, accentColor: String) {
        self.primaryColor = primaryColor
        self.accentColor = accentColor
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case accentColor = "accent_color"
        case primaryColor = "primary_color"
    }
}

/// The business's name (`PUT /v1/business`).
/// spec: BusinessSettingsIn
public struct BusinessSettingsIn: Codable, Sendable, Hashable {
    public let name: String

    public init(name: String) { self.name = name }

    enum CodingKeys: String, CodingKey, CaseIterable { case name }
}

// MARK: WhatsApp (`/v1/whatsapp/*`, `settings:manage`; the own number is the owner's)

/// spec: WhatsAppSettingsOut
public struct WhatsAppSettingsOut: Codable, Sendable, Hashable {
    public let connectedAt: Date?
    public let displayPhone: String?
    public let enabled: Bool
    /// `live` or `demo` (no provider on this deployment: recorded, not sent).
    public let mode: String
    /// `shared` or `own`.
    public let number: String
    public let optedIn: Int
    public let optedOut: Int
    public let photoLogging: Bool
    public let quickLogging: Bool

    public var isLive: Bool { mode == "live" }
    public var ownNumber: Bool { number == "own" }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case connectedAt = "connected_at"
        case displayPhone = "display_phone"
        case enabled, mode, number
        case optedIn = "opted_in"
        case optedOut = "opted_out"
        case photoLogging = "photo_logging"
        case quickLogging = "quick_logging"
    }
}

/// spec: WhatsAppSettingsIn
public struct WhatsAppSettingsIn: Codable, Sendable, Hashable {
    public let enabled: Bool
    public let photoLogging: Bool
    public let quickLogging: Bool

    public init(enabled: Bool, photoLogging: Bool, quickLogging: Bool) {
        self.enabled = enabled
        self.photoLogging = photoLogging
        self.quickLogging = quickLogging
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case enabled
        case photoLogging = "photo_logging"
        case quickLogging = "quick_logging"
    }
}

/// The business's own WhatsApp Cloud API number (owner, fresh second factor).
/// spec: OwnNumberIn
public struct OwnNumberIn: Codable, Sendable, Hashable {
    public let accessToken: String
    public let displayPhone: String
    public let phoneNumberId: String

    public init(phoneNumberId: String, displayPhone: String, accessToken: String) {
        self.phoneNumberId = phoneNumberId
        self.displayPhone = displayPhone
        self.accessToken = accessToken
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case accessToken = "access_token"
        case displayPhone = "display_phone"
        case phoneNumberId = "phone_number_id"
    }
}

/// spec: WhatsAppTemplateOut
public struct WhatsAppTemplateOut: Codable, Sendable, Hashable, Identifiable {
    public let bodyEn: String
    public let bodyHe: String
    /// `UTILITY` or `MARKETING`.
    public let category: String
    public let key: String
    public let name: String
    public let variables: [String]
    public let variablesHe: [String]

    public var id: String { key }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case bodyEn = "body_en"
        case bodyHe = "body_he"
        case category, key, name, variables
        case variablesHe = "variables_he"
    }
}

// MARK: the app builder (`/v1/app-features`, `/v1/app-layout/presets`; writes are the owner's)

/// One feature of the business's app with everything the builder shows (`FeatureOut`; the hub
/// keeps its own three-field `FeatureOut` for gating).
/// spec: FeatureOut
public struct AppFeatureOut: Codable, Sendable, Hashable, Identifiable {
    public let descriptionEn: String?
    public let descriptionHe: String?
    public let enabled: Bool
    public let group: String
    public let icon: String
    public let key: String
    /// `builtin` or `custom`.
    public let kind: String
    public let labelEn: String
    public let labelHe: String
    public let placement: FeaturePlacement
    public let position: Int
    public let tabIcon: String?
    public let tabLabelEn: String?
    public let tabLabelHe: String?

    public var id: String { key }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case descriptionEn = "description_en"
        case descriptionHe = "description_he"
        case enabled, group, icon, key, kind
        case labelEn = "label_en"
        case labelHe = "label_he"
        case placement, position
        case tabIcon = "tab_icon"
        case tabLabelEn = "tab_label_en"
        case tabLabelHe = "tab_label_he"
    }
}

/// spec: LayoutItemIn
public struct LayoutItemIn: Codable, Sendable, Hashable {
    public let enabled: Bool
    public let key: String
    public let placement: String?

    public init(key: String, enabled: Bool, placement: String?) {
        self.key = key
        self.enabled = enabled
        self.placement = placement
    }

    enum CodingKeys: String, CodingKey, CaseIterable { case enabled, key, placement }
}

/// The whole layout in order (`PUT /v1/app-features`).
/// spec: LayoutIn
public struct LayoutIn: Codable, Sendable, Hashable {
    public let items: [LayoutItemIn]

    public init(items: [LayoutItemIn]) { self.items = items }

    enum CodingKeys: String, CodingKey, CaseIterable { case items }
}

/// A feature's name in the client app's tab bar (empty = the feature's own name).
/// spec: TabIn
public struct TabIn: Codable, Sendable, Hashable {
    public let icon: String?
    public let labelEn: String?
    public let labelHe: String?

    public init(labelHe: String?, labelEn: String?, icon: String?) {
        self.labelHe = labelHe
        self.labelEn = labelEn
        self.icon = icon
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case icon
        case labelEn = "label_en"
        case labelHe = "label_he"
    }
}

/// spec: PresetTab
public struct PresetTab: Codable, Sendable, Hashable, Identifiable {
    public let icon: String
    public let key: String
    public let labelEn: String
    public let labelHe: String

    public var id: String { key }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case icon, key
        case labelEn = "label_en"
        case labelHe = "label_he"
    }
}

/// spec: LayoutPresetOut
public struct LayoutPresetOut: Codable, Sendable, Hashable, Identifiable {
    public let active: Bool
    /// `classic`, `standard` or `shop`.
    public let key: String
    public let tabCount: Int
    public let tabs: [PresetTab]

    public var id: String { key }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case active, key
        case tabCount = "tab_count"
        case tabs
    }
}

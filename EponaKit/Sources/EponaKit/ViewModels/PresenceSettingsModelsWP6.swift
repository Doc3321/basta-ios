import Foundation
import Observation

// The business's presence settings, as the web's `BrandingEditor.tsx`, `WhatsAppSettings.tsx`,
// `AppBuilder.tsx` + `LayoutPresets.tsx` + `TabNameSheet.tsx`. Numbers and verdicts (contrast)
// come from the API only.

// MARK: branding

@MainActor
@Observable
public final class BrandingModel {
    public enum Notice: Hashable, Sendable { case saved, businessSaved, logoUploaded }

    public private(set) var branding: BrandingOut?
    public var businessName: String
    public var appName = ""
    public var shortName = ""
    public var assistantName = ""
    /// `he` or `en`.
    public var locale = "he"
    /// `system`, `light` or `dark`.
    public var theme = "system"
    /// `#RRGGBB` as typed (validated by `BrandHex`).
    public var primary = ""
    public var accent = ""
    /// `fredoka`, `assistant` or `system`.
    public var font = "fredoka"
    public private(set) var contrast: ContrastReport?
    /// The colours changed and the API's check hasn't answered yet.
    public private(set) var checking = false
    public private(set) var saving = false
    public private(set) var businessBusy = false
    public private(set) var logoBusy = false
    public var problem: APIError?
    public var logoProblem: APIError?
    public var notice: Notice?

    public static let fonts = ["fredoka", "assistant", "system"]
    public static let themes = ["system", "light", "dark"]

    private let api: APIClient
    private var savedBusinessName: String
    private var request = 0

    public init(api: APIClient, businessName: String) {
        self.api = api
        self.businessName = businessName
        self.savedBusinessName = businessName
    }

    public func load() async {
        do {
            let out = try await api.send(API.getBranding())
            fill(out)
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    private func fill(_ out: BrandingOut) {
        branding = out
        appName = out.appName
        shortName = out.shortName
        assistantName = out.assistantName ?? ""
        locale = out.defaultLocale == "en" ? "en" : "he"
        theme = Self.themes.contains(out.defaultTheme ?? "") ? (out.defaultTheme ?? "system") : "system"
        primary = out.primaryColor.uppercased()
        accent = out.accentColor.uppercased()
        font = Self.fonts.contains(out.displayFont) ? out.displayFont : "fredoka"
        contrast = out.contrast
        checking = false
    }

    public var primaryHex: String? { BrandHex.normalize(primary) }
    public var accentHex: String? { BrandHex.normalize(accent) }

    /// The colours changed: the screen waits a moment (dragging the picker) and then calls `checkContrast`.
    public func colorsChanged() {
        guard let branding else { return }
        let same = primaryHex == branding.primaryColor.uppercased() && accentHex == branding.accentColor.uppercased()
        if same, contrast == branding.contrast { checking = false; return }
        checking = primaryHex != nil && accentHex != nil
    }

    /// `POST /v1/branding/contrast` for the current colours; a late answer for older colours is dropped.
    public func checkContrast() async {
        guard let p = primaryHex, let a = accentHex else {
            checking = false
            return
        }
        request += 1
        let mine = request
        let report = try? await api.send(API.checkContrast(ContrastIn(primaryColor: p, accentColor: a)))
        guard mine == request else { return }
        checking = false
        if let report { contrast = report }
    }

    public var nameIssue: Bool { appName.trimmingCharacters(in: .whitespaces).count < 2 }
    public var shortIssue: Bool { shortName.trimmingCharacters(in: .whitespaces).isEmpty }

    /// Saving is blocked by an invalid colour, a contrast the API marked too low, or missing names.
    public var blocked: Bool {
        if primaryHex == nil || accentHex == nil || nameIssue || shortIssue { return true }
        if let contrast, !contrast.ok, !checking { return true }
        return false
    }

    public var dirty: Bool {
        guard let b = branding else { return false }
        let fields: [Bool] = [
            appName != b.appName,
            shortName != b.shortName,
            assistantName != (b.assistantName ?? ""),
            locale != (b.defaultLocale == "en" ? "en" : "he"),
            theme != (b.defaultTheme ?? "system"),
            primaryHex != b.primaryColor.uppercased(),
            accentHex != b.accentColor.uppercased(),
            font != b.displayFont,
        ]
        return fields.contains(true)
    }

    public func save() async {
        guard !blocked, !saving, let p = primaryHex, let a = accentHex else { return }
        saving = true
        problem = nil
        defer { saving = false }
        let assistant = assistantName.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = BrandingIn(
            accentColor: a, appName: appName.trimmingCharacters(in: .whitespacesAndNewlines),
            assistantName: assistant.isEmpty ? nil : assistant, defaultLocale: locale,
            defaultTheme: theme, displayFont: font, primaryColor: p,
            shortName: shortName.trimmingCharacters(in: .whitespacesAndNewlines))
        do {
            let out = try await api.send(API.updateBranding(body))
            fill(out)
            notice = .saved
        } catch {
            problem = APIError.from(error)
        }
    }

    public var businessDirty: Bool {
        let name = businessName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.count >= 2 && name != savedBusinessName
    }

    /// `PUT /v1/business`; the session's `/me` refresh shows the new name everywhere.
    public func saveBusiness() async -> Bool {
        guard businessDirty, !businessBusy else { return false }
        businessBusy = true
        problem = nil
        defer { businessBusy = false }
        let name = businessName.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            _ = try await api.send(API.updateBusiness(BusinessSettingsIn(name: name)))
            savedBusinessName = name
            businessName = name
            notice = .businessSaved
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// The logo as the API's generated icon (behind the session).
    public var logoPath: String? {
        guard let b = branding, b.hasLogo else { return nil }
        return API.brandingIconPath(version: b.iconsVersion)
    }

    /// PNG or JPEG up to 5 MB (the photo picker hands JPEG).
    public func uploadLogo(_ data: Data, mime: String = "image/jpeg") async {
        guard !logoBusy else { return }
        logoProblem = nil
        guard data.count <= 5 * 1024 * 1024 else {
            logoProblem = .problem(Problem(type: "urn:epona:problem:file-too-large", title: "", status: 413))
            return
        }
        logoBusy = true
        defer { logoBusy = false }
        do {
            branding = try await api.send(API.uploadLogo(data, mime: mime))
            notice = .logoUploaded
        } catch {
            logoProblem = APIError.from(error)
        }
    }

    public func removeLogo() async {
        guard !logoBusy else { return }
        logoBusy = true
        logoProblem = nil
        defer { logoBusy = false }
        do {
            branding = try await api.send(API.deleteLogo())
        } catch {
            logoProblem = APIError.from(error)
        }
    }
}

// MARK: WhatsApp

@MainActor
@Observable
public final class WhatsAppSettingsModel {
    public enum Field: Sendable { case enabled, photoLogging, quickLogging }

    public private(set) var settings: WhatsAppSettingsOut?
    public private(set) var templates: [WhatsAppTemplateOut] = []
    public private(set) var busy = false
    public var problem: APIError?
    /// The last switch didn't save (put back as it was).
    public var saveFailed = false
    public var numberProblem: APIError?
    /// The own-number form.
    public var phoneNumberId = ""
    public var displayPhone = ""
    public var accessToken = ""
    public let verify: ReverifyStep

    private let api: APIClient

    public init(api: APIClient, hasPassword: Bool, hasSms: Bool) {
        self.api = api
        self.verify = ReverifyStep(api: api, hasPassword: hasPassword, hasSms: hasSms)
    }

    public func load() async {
        do {
            async let s = api.send(API.getWhatsAppSettings())
            async let t = api.send(API.listWhatsAppTemplates())
            settings = try await s
            templates = (try? await t) ?? []
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    /// One switch, shown at once; put back when the API refuses.
    public func set(_ field: Field, _ value: Bool) async {
        guard let s = settings, !busy else { return }
        let body = WhatsAppSettingsIn(
            enabled: field == .enabled ? value : s.enabled,
            photoLogging: field == .photoLogging ? value : s.photoLogging,
            quickLogging: field == .quickLogging ? value : s.quickLogging)
        settings = Self.with(s, body)
        busy = true
        saveFailed = false
        defer { busy = false }
        do {
            settings = try await api.send(API.updateWhatsAppSettings(body))
        } catch {
            settings = s
            saveFailed = true
        }
    }

    private static func with(_ s: WhatsAppSettingsOut, _ b: WhatsAppSettingsIn) -> WhatsAppSettingsOut {
        WhatsAppSettingsOut(
            connectedAt: s.connectedAt, displayPhone: s.displayPhone, enabled: b.enabled, mode: s.mode,
            number: s.number, optedIn: s.optedIn, optedOut: s.optedOut, photoLogging: b.photoLogging,
            quickLogging: b.quickLogging)
    }

    /// The API's patterns: digits for the number id, `+` and 8-15 digits, a token of 20+ characters.
    public var canConnect: Bool {
        let id = phoneNumberId.trimmingCharacters(in: .whitespaces)
        let phone = displayPhone.trimmingCharacters(in: .whitespaces)
        let idOK = (6...30).contains(id.count) && id.allSatisfy(\.isNumber)
        let phoneDigits = phone.dropFirst()
        let phoneOK = phone.hasPrefix("+") && (8...15).contains(phoneDigits.count) && phoneDigits.allSatisfy(\.isNumber)
        let tokenOK = (20...1000).contains(accessToken.trimmingCharacters(in: .whitespaces).count)
        return idOK && phoneOK && tokenOK && !busy
    }

    /// Owner only; asks for a fresh second factor on 403 `reverify-required`, then sends again.
    public func connect() async -> Bool {
        guard canConnect else { return false }
        busy = true
        numberProblem = nil
        defer { busy = false }
        let body = OwnNumberIn(
            phoneNumberId: phoneNumberId.trimmingCharacters(in: .whitespaces),
            displayPhone: displayPhone.trimmingCharacters(in: .whitespaces),
            accessToken: accessToken.trimmingCharacters(in: .whitespaces))
        do {
            settings = try await api.send(API.connectWhatsAppNumber(body))
            phoneNumberId = ""
            displayPhone = ""
            accessToken = ""
            return true
        } catch {
            handle(APIError.from(error)) { [weak self] in _ = await self?.connect() }
            return false
        }
    }

    public func disconnect() async {
        guard !busy else { return }
        busy = true
        numberProblem = nil
        defer { busy = false }
        do {
            settings = try await api.send(API.disconnectWhatsAppNumber())
        } catch {
            handle(APIError.from(error)) { [weak self] in await self?.disconnect() }
        }
    }

    private func handle(_ error: APIError, retry: @escaping @MainActor () async -> Void) {
        if error.problem?.key == "reverify-required" {
            verify.ask(then: retry)
        } else {
            numberProblem = error
        }
    }
}

// MARK: the app builder

@MainActor
@Observable
public final class AppBuilderModel {
    public private(set) var features: [String: AppFeatureOut] = [:]
    /// Keys in the shown order.
    public private(set) var order: [String] = []
    public private(set) var enabled: [String: Bool] = [:]
    public private(set) var placement: [String: FeaturePlacement] = [:]
    public private(set) var presets: [LayoutPresetOut] = []
    public private(set) var loaded = false
    public private(set) var saving = false
    public private(set) var applying: String?
    public private(set) var renaming = false
    public var problem: APIError?
    public var notice: Notice?
    public let isOwner: Bool

    public enum Notice: Hashable, Sendable { case saved, presetApplied(String), tabSaved }

    private var savedKey = ""
    private let api: APIClient

    public init(api: APIClient, isOwner: Bool) {
        self.api = api
        self.isOwner = isOwner
    }

    public func load() async {
        do {
            async let f = api.send(API.listAppBuilderFeatures())
            async let p = api.send(API.listLayoutPresets())
            let list = try await f
            accept(list)
            presets = (try? await p) ?? []
            loaded = true
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    private func accept(_ list: [AppFeatureOut]) {
        let sorted = AppBuilderRules.ordered(list)
        features = Dictionary(sorted.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        order = sorted.map(\.key)
        enabled = Dictionary(sorted.map { ($0.key, $0.enabled) }, uniquingKeysWith: { a, _ in a })
        placement = Dictionary(sorted.map { ($0.key, $0.placement) }, uniquingKeysWith: { a, _ in a })
        savedKey = layoutKey
    }

    public var rows: [AppFeatureOut] { order.compactMap { features[$0] } }
    public var enabledCount: Int { order.filter { enabled[$0] ?? false }.count }

    private var layoutKey: String {
        order.map { key in "\(key)|\(enabled[key] ?? false)|\(placement[key]?.rawValue ?? "")" }.joined(separator: ",")
    }

    public var dirty: Bool { loaded && layoutKey != savedKey }

    public func setEnabled(_ key: String, _ value: Bool) {
        guard isOwner else { return }
        enabled[key] = value
    }

    public func setPlacement(_ key: String, _ value: FeaturePlacement) {
        guard isOwner else { return }
        // Office tools have no client screen: they stay in the office.
        if value != .office, !AppBuilderRules.canShowInClient(key) { return }
        placement[key] = value
    }

    public func move(from source: IndexSet, to destination: Int) {
        guard isOwner else { return }
        var next = order
        let moving = source.sorted().map { next[$0] }
        for index in source.sorted(by: >) { next.remove(at: index) }
        let before = source.filter { $0 < destination }.count
        let at = min(max(destination - before, 0), next.count)
        next.insert(contentsOf: moving, at: at)
        order = next
    }

    public func undo() {
        let list = order.compactMap { features[$0] }
        accept(list)
    }

    public func save() async {
        guard isOwner, dirty, !saving else { return }
        saving = true
        problem = nil
        defer { saving = false }
        let body = AppBuilderRules.layout(rows, enabled: enabled, placement: placement)
        do {
            let out = try await api.send(API.saveAppLayout(body))
            accept(out)
            notice = .saved
        } catch {
            problem = APIError.from(error)
        }
    }

    public func apply(preset key: String) async {
        guard isOwner, applying == nil else { return }
        applying = key
        problem = nil
        defer { applying = nil }
        do {
            let out = try await api.send(API.applyLayoutPreset(key))
            accept(out)
            presets = presets.map { p in
                LayoutPresetOut(active: p.key == key, key: p.key, tabCount: p.tabCount, tabs: p.tabs)
            }
            notice = .presetApplied(key)
        } catch {
            problem = APIError.from(error)
        }
    }

    /// The feature's name in the client app (empty = its own name); the office keeps its name.
    public func rename(_ key: String, he: String, en: String) async -> Bool {
        guard isOwner, !renaming else { return false }
        renaming = true
        problem = nil
        defer { renaming = false }
        let h = he.trimmingCharacters(in: .whitespacesAndNewlines)
        let e = en.trimmingCharacters(in: .whitespacesAndNewlines)
        let current = features[key]
        do {
            let out = try await api.send(API.setFeatureTab(key, TabIn(
                labelHe: h.isEmpty ? nil : String(h.prefix(30)),
                labelEn: e.isEmpty ? nil : String(e.prefix(30)),
                icon: current?.tabIcon)))
            features[key] = out
            notice = .tabSaved
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}

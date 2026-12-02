import Foundation

// Pure rules behind the team, roles and account screens (WP5), mirroring the web:
// `components/shop/Workers.tsx` (the details form), `lib/permissions.ts` (the role editor),
// `components/control/role-meta.ts` (stand roles), `components/office/sms-login-logic.ts`
// (the sign-in phone) and `components/activity/steps.ts::parseGoal`. Unit-tested in
// `WP5TeamTests`.

// MARK: the worker's details

public enum WorkerFormRules {
    /// The rate as typed in shekels ("45", "45.5") into agorot; empty is "none" (nil, valid).
    /// Returns `.invalid` when it isn't an amount.
    public enum Parsed: Equatable, Sendable {
        case none
        case value(Int)
        case invalid
    }

    public static func rate(_ text: String) -> Parsed {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return .none }
        guard let agorot = Money.parse(t) else { return .invalid }
        return .value(agorot)
    }

    /// The commission as typed in percent ("7.5") into basis points (750); 0–100 only.
    public static func commission(_ text: String) -> Parsed {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "%", with: "")
        if t.isEmpty { return .none }
        guard let value = Double(t), value.isFinite, value >= 0, value <= 100 else { return .invalid }
        return .value(Int((value * 100).rounded()))
    }

    /// Agorot back into the field's text ("45" / "45.5").
    public static func rateText(_ agorot: Int?) -> String {
        guard let agorot else { return "" }
        if agorot % 100 == 0 { return String(agorot / 100) }
        let whole = agorot / 100
        let cents = agorot % 100
        if cents % 10 == 0 { return "\(whole).\(cents / 10)" }
        return String(format: "%d.%02d", whole, cents)
    }

    /// Basis points back into the field's text ("7.5").
    public static func commissionText(_ bps: Int?) -> String {
        guard let bps else { return "" }
        if bps % 100 == 0 { return String(bps / 100) }
        let whole = bps / 100
        let rest = bps % 100
        if rest % 10 == 0 { return "\(whole).\(rest / 10)" }
        return String(format: "%d.%02d", whole, rest)
    }

    /// A name of 1–80 characters (the API trims it).
    public static func validName(_ name: String) -> Bool {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return !t.isEmpty && t.count <= 80
    }

    /// The PIN field: required (4–6 digits) for a new worker; on an edit empty means "unchanged".
    public static func validPin(_ pin: String, isNew: Bool) -> Bool {
        if pin.isEmpty { return !isNew }
        return PinCode.isValid(pin)
    }

    /// The export's file name, as the API names it.
    public static func exportFileName(start: LocalDate, end: LocalDate, format: String) -> String {
        "workers-\(start)-\(end).\(format)"
    }
}

// MARK: permissions and roles

/// The permission strings the API understands (`app/core/permissions.py`), in its order. The
/// API validates every write; this list only drives the role editor.
public enum PermissionCatalog {
    public static let all: [String] = [
        "clients:read", "clients:write", "clients:delete", "clients:export",
        "engine:read", "engine:write", "engine:admin",
        "nutrition:read", "nutrition:write", "workouts:read", "workouts:write",
        "measurements:read", "measurements:write", "chat:read", "chat:write",
        "community:read", "community:manage", "booking:read", "booking:write",
        "ai:use", "ai:admin", "dashboards:read", "automations:manage", "forms:manage",
        "payments:read", "payments:manage", "shop:read", "shop:manage", "pos:sell",
        "chain:read", "chain:manage", "station:self", "supply:manage",
        "finance:read", "finance:manage", "ops:read", "ops:manage",
        "imports:manage", "settings:manage", "staff:manage", "billing:manage",
        "audit:read", "api:manage",
    ]

    /// What staff without a custom role hold (the new role form starts from it, like the web).
    public static let defaultStaff: [String] = [
        "clients:read", "clients:write", "engine:read", "engine:write",
        "nutrition:read", "nutrition:write", "workouts:read", "workouts:write",
        "measurements:read", "measurements:write", "chat:read", "chat:write",
        "community:read", "community:manage", "booking:read", "booking:write",
        "ai:use", "dashboards:read", "payments:read", "shop:read", "pos:sell",
    ]

    /// The areas a stand business works with, shown first in the editor.
    public static let standAreas: [String] = [
        "pos", "station", "shop", "ops", "supply", "chain", "finance", "payments", "staff",
        "settings", "audit", "ai",
    ]

    public struct Group: Sendable, Hashable, Identifiable {
        public let area: String
        public let permissions: [String]
        public var id: String { area }
    }

    /// The permissions grouped by area in the API's order; with `standFirst` the stand areas
    /// come first (the rest keep their order after them).
    public static func groups(standFirst: Bool = false) -> [Group] {
        var order: [String] = []
        var byArea: [String: [String]] = [:]
        for perm in all {
            let area = split(perm).area
            if byArea[area] == nil { order.append(area) }
            byArea[area, default: []].append(perm)
        }
        if standFirst {
            let front = standAreas.filter { byArea[$0] != nil }
            order = front + order.filter { !front.contains($0) }
        }
        return order.map { Group(area: $0, permissions: byArea[$0] ?? []) }
    }

    /// "clients:read" → ("clients", "read").
    public static func split(_ perm: String) -> (area: String, action: String) {
        let parts = perm.split(separator: ":", maxSplits: 1).map(String.init)
        return (parts.first ?? perm, parts.count > 1 ? parts[1] : "")
    }

    /// The body's permissions: sorted, unique (like the web's `[...perms].sort()`).
    public static func normalized(_ perms: Set<String>) -> [String] { perms.sorted() }
}

public enum RoleRules {
    /// A role name of 1–60 characters.
    public static func validName(_ name: String) -> Bool {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return !t.isEmpty && t.count <= 60
    }

    /// Roles the owner made (no stand template behind them).
    public static func custom(_ roles: [StaffRoleOut]) -> [StaffRoleOut] {
        roles.filter { $0.bundle == nil }.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
    }

    /// The stand role templates already installed as roles.
    public static func installed(_ roles: [StaffRoleOut]) -> [StaffRoleOut] {
        let order = InviteBundle.allCases.map(\.rawValue)
        return roles.filter { $0.bundle != nil }.sorted {
            (order.firstIndex(of: $0.bundle ?? "") ?? 99) < (order.firstIndex(of: $1.bundle ?? "") ?? 99)
        }
    }

    /// Templates still missing (nothing to install when empty).
    public static func missingBundles(_ bundles: [RoleBundleOut]) -> [RoleBundleOut] {
        bundles.filter { $0.roleId == nil }
    }

    /// Limited to their stands (`role-meta.ts::STAND_SCOPED`).
    public static func isStandScoped(_ bundle: String?) -> Bool {
        bundle == InviteBundle.shiftManager.rawValue || bundle == InviteBundle.branchManager.rawValue
    }

    /// "באילו דוכנים" on an office member: a stand-limited role, no worker behind them (a worker's
    /// stands follow the worker), someone the viewer may change.
    public static func picksStands(_ member: StaffOut, roles: [StaffRoleOut]) -> Bool {
        guard !member.isOwner, member.workerId == nil else { return false }
        let bundle = member.bundle ?? roles.first { $0.id == member.roleId }?.bundle
        return isStandScoped(bundle)
    }

    /// The stand list's save: at least one stand, and something changed.
    public static func canSaveStands(_ picked: Set<UUID>, current: [UUID]) -> Bool {
        !picked.isEmpty && picked != Set(current)
    }
}

// MARK: the account

public enum AccountRules {
    public static let minPassword = 10

    /// Digits only, at most six: what the code field keeps from a paste like "123 456".
    public static func cleanCode(_ raw: String) -> String {
        String(NumberInput.typed(raw).filter { $0.isASCII && $0.isNumber }.prefix(6))
    }

    /// An Israeli mobile as typed: 05X + 7 digits, with or without +972 / 972 and separators.
    public static func looksLikeMobile(_ raw: String) -> Bool {
        var digits = raw.filter { $0.isASCII && $0.isNumber }
        if digits.hasPrefix("00972") { digits = String(digits.dropFirst(2)) }
        if digits.hasPrefix("9720") { digits = "972" + String(digits.dropFirst(4)) }
        if digits.hasPrefix("972") { digits = "0" + String(digits.dropFirst(3)) }
        if digits.count == 9 && digits.hasPrefix("5") { digits = "0" + digits }
        return digits.count == 10 && digits.hasPrefix("05")
    }

    /// A name of 2–120 characters (the web form's limits).
    public static func validName(_ name: String) -> Bool {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.count >= 2 && t.count <= 120
    }

    public static func validNewPassword(_ password: String) -> Bool { password.count >= minPassword }

    /// The profile language the API accepts (`he` unless it says `en`).
    public static func locale(_ raw: String?) -> String { raw == "en" ? "en" : "he" }

    /// The number the SMS second factor uses, when SMS is one of the account's methods (it
    /// already signs in by SMS code).
    public static func mfaPhoneHint(_ user: UserOut) -> String? {
        (user.mfaMethods ?? []).contains(.sms) ? user.mfaPhoneHint : nil
    }
}

// MARK: linking another business

public enum LinkBusinessRules {
    /// What the "email or phone" field is: an email when it has "@", else a phone.
    public static func login(_ identifier: String, password: String) -> LoginIn {
        let value = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.contains("@") ? LoginIn(email: value, password: password) : LoginIn(phone: value, password: password)
    }

    public static func canStart(_ identifier: String, password: String) -> Bool {
        !identifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty
    }

    /// The other account's code (4–20 characters as the API takes it).
    public static func canFinish(_ code: String) -> Bool {
        let t = code.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.count >= 4 && t.count <= 20
    }
}

// MARK: activity apps

public enum ActivityRules {
    /// The default daily steps goal as typed ("8,000"): 500–100,000, else nil.
    public static func parseGoal(_ text: String) -> Int? {
        let digits = text.filter { $0.isASCII && $0.isNumber }
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: " ", with: "")
        guard !digits.isEmpty, digits == cleaned, let n = Int(digits) else { return nil }
        return (500...100_000).contains(n) ? n : nil
    }

    /// The availability badge's tone (`ActivitySettings.tsx::availabilityTone`).
    public static func tone(_ availability: String) -> Tone {
        switch availability {
        case "available", "disabled": .success
        case "coming_soon": .neutral
        default: .info
        }
    }

    /// The providers the business turned off, in the API's order, for the body.
    public static func disabled(_ off: Set<String>, providers: [ActivityProviderOut]) -> [String] {
        providers.map(\.key).filter { off.contains($0) }
    }
}

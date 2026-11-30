import Foundation

// Pure helpers for WP4 (insights and decisions depth): the briefing settings form, the
// forecast's branches, broadcast sending times and "worth ~₪X". Rules and numbers stay the
// API's; these only shape the forms and choose what to show.

/// "HH:mm" (the API's clock strings) ↔ minutes after midnight.
public enum ClockText {
    /// "21:00" → 1260; nil for anything the API's pattern `^([01]\d|2[0-3]):[0-5]\d$` refuses.
    public static func minutes(_ text: String?) -> Int? {
        guard let text else { return nil }
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].count == 2, parts[1].count == 2,
              parts[0].allSatisfy(\.isASCII), parts[1].allSatisfy(\.isASCII),
              let h = Int(parts[0]), let m = Int(parts[1]),
              (0...23).contains(h), (0...59).contains(m)
        else { return nil }
        return h * 60 + m
    }

    /// 1260 → "21:00" (wrapped into one day).
    public static func text(_ minutes: Int) -> String {
        let m = ((minutes % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", m / 60, m % 60)
    }
}

/// The evening briefing's settings as the screen edits them (the web's `BriefingSettings`).
public struct BriefingSettingsDraft: Sendable, Hashable {
    public static let defaultTime = 21 * 60

    public var enabled: Bool
    public var minutes: Int
    public var push: Bool
    public var whatsapp: Bool
    public var phone: String
    public var aiInsight: Bool
    /// Channels the screen doesn't show (`inapp`), kept as they were.
    public var otherChannels: [String]
    public var markdownLeadMinutes: Int?
    public var markdownThresholdPct: Int?

    /// The saved settings, with the API's defaults for anything absent.
    public init(_ s: InsightsSettingsOut?) {
        let channels = s?.channels ?? ["push", "inapp"]
        enabled = s?.briefingEnabled ?? true
        minutes = ClockText.minutes(s?.briefingTime) ?? Self.defaultTime
        push = channels.contains("push")
        whatsapp = channels.contains("whatsapp")
        phone = s?.whatsappPhone ?? ""
        aiInsight = s?.aiInsight ?? false
        otherChannels = channels.filter { $0 != "push" && $0 != "whatsapp" }
        markdownLeadMinutes = s?.markdownLeadMinutes
        markdownThresholdPct = s?.markdownThresholdPct
    }

    public var trimmedPhone: String { phone.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// A WhatsApp copy needs the owner's own number (at most 20 characters, the API's limit).
    public var valid: Bool {
        guard trimmedPhone.count <= 20 else { return false }
        return !enabled || !whatsapp || trimmedPhone.filter(\.isNumber).count >= 9
    }

    /// The channels in a stable order: push, then the kept ones, then WhatsApp.
    public var channels: [String] {
        var out: [String] = []
        if push { out.append("push") }
        for c in otherChannels where !out.contains(c) { out.append(c) }
        if whatsapp { out.append("whatsapp") }
        return out
    }

    public var body: InsightsSettingsIn {
        InsightsSettingsIn(
            briefingEnabled: enabled,
            briefingTime: ClockText.text(minutes),
            channels: channels,
            whatsappPhone: trimmedPhone.isEmpty ? nil : trimmedPhone,
            aiInsight: aiInsight,
            markdownLeadMinutes: markdownLeadMinutes,
            markdownThresholdPct: markdownThresholdPct)
    }
}

/// The branches a forecast covers, in the order its rows name them (for "fill this branch").
public struct ForecastBranch: Sendable, Hashable, Identifiable {
    public let id: UUID
    public let name: String

    public init(id: UUID, name: String) {
        self.id = id
        self.name = name
    }
}

public enum ForecastApplyLogic {
    public static func branches(_ forecast: ForecastOut?) -> [ForecastBranch] {
        var seen = Set<UUID>()
        var out: [ForecastBranch] = []
        for row in forecast?.rows ?? [] where !seen.contains(row.branchId) {
            seen.insert(row.branchId)
            out.append(ForecastBranch(id: row.branchId, name: row.branch))
        }
        return out
    }

    /// Something to fill: an open day with rows.
    public static func canApply(_ forecast: ForecastOut?) -> Bool {
        guard let forecast else { return false }
        return !forecast.closed && !forecast.rows.isEmpty
    }
}

/// The broadcasts' Shabbat modes, in the web's order.
public enum ShabbatMode: String, CaseIterable, Sendable, Hashable {
    case sunset, fixed, off

    public static func from(_ raw: String?) -> ShabbatMode { ShabbatMode(rawValue: raw ?? "") ?? .sunset }
}

/// The broadcast sending rules as the screen edits them.
public struct BroadcastSettingsDraft: Sendable, Hashable {
    public var mode: ShabbatMode
    public var fridayMinutes: Int
    public var saturdayMinutes: Int
    public var holidays: Bool
    public var smsFallback: Bool

    public init(_ s: BroadcastSettingsOut?) {
        mode = ShabbatMode.from(s?.shabbatMode)
        fridayMinutes = ClockText.minutes(s?.fixedFriday) ?? 14 * 60
        saturdayMinutes = ClockText.minutes(s?.fixedSaturday) ?? 20 * 60
        holidays = s?.holidays ?? true
        smsFallback = s?.smsFallback ?? true
    }

    public var body: BroadcastSettingsIn {
        BroadcastSettingsIn(
            shabbatMode: mode.rawValue,
            fixedFriday: ClockText.text(fridayMinutes),
            fixedSaturday: ClockText.text(saturdayMinutes),
            holidays: holidays,
            smsFallback: smsFallback)
    }
}

public enum OptInLogic {
    public static let noteLimit = 200

    /// How the customer agreed, as the API stores it (trimmed, at most 200 characters).
    public static func note(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : String(t.prefix(noteLimit))
    }

    /// Opted in first, then no answer, then opted out; by name within each.
    public static func sorted(_ rows: [BroadcastOptInRow]) -> [BroadcastOptInRow] {
        func rank(_ s: BroadcastOptInStatus) -> Int {
            switch s {
            case .optedIn: 0
            case .none, .unknown: 1
            case .optedOut: 2
            }
        }
        return rows.sorted { a, b in
            let ra = rank(a.status), rb = rank(b.status)
            if ra != rb { return ra < rb }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }
}

public enum WorthLogic {
    /// The estimate worth a badge: none, or exactly zero, shows nothing (like the web).
    public static func shown(_ agorot: Int?) -> Int? {
        guard let agorot, agorot != 0 else { return nil }
        return DecisionMath.rounded(agorot) == 0 ? nil : agorot
    }

    /// The estimate request for a transfer suggestion (its first move), nil without one.
    public static func item(_ s: SuggestionOut) -> DecisionEstimateItem? {
        guard let move = s.moves.first, s.quantity > 0 else { return nil }
        return .transfer(product: s.productId, from: move.fromBranchId, to: s.toBranchId, quantity: s.quantity)
    }

    /// The estimate request for an end-of-day deal suggestion.
    public static func item(_ m: MarkdownOut) -> DecisionEstimateItem {
        .markdown(product: m.productId, priceAgorot: m.newPriceAgorot, regularAgorot: m.priceAgorot,
                  left: m.left, expectedLeft: m.expectedLeft)
    }
}

/// The device test push's outcome, worded on the screen.
public enum PushTestResult: Sendable, Hashable {
    case sent(Int)
    /// The server tried but no device took it.
    case undelivered
    /// The server knows no device for this person (404).
    case notRegistered
    case failed
}

import Foundation

// The settings screens' pure pieces (tested in `SettingsScreensTests`): quiet hours, the owner's
// update hours, stand payment settings, stand settings and categories. Every range is the API's
// own (`PrefsIO`, `ProofSettingsIn`, `OpsSettingsIO`, `ShopCategoryIn`); the server checks again.

// MARK: notification preferences

/// Quiet hours are minutes after midnight (0–1439). The screen's time pickers work on a date in
/// UTC (1 January 1970), so no time zone or daylight saving ever moves the minute.
public enum QuietHours {
    public static let defaultStart = 22 * 60
    public static let defaultEnd = 7 * 60

    public static func date(_ minute: Int) -> Date {
        Date(timeIntervalSince1970: TimeInterval(min(max(minute, 0), 1439) * 60))
    }

    public static func minute(of date: Date) -> Int {
        let c = utc.dateComponents([.hour, .minute], from: date)
        return min(max((c.hour ?? 0) * 60 + (c.minute ?? 0), 0), 1439)
    }

    /// "22:00" (no isolate: callers wrap it with `Bidi.ltr` inside Hebrew text).
    public static func label(_ minute: Int) -> String {
        let m = min(max(minute, 0), 1439)
        return String(format: "%02d:%02d", m / 60, m % 60)
    }

    public static let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
}

public enum NotificationPrefsLogic {
    /// The channels a person picks (the bell is always on).
    public static let channels = ["push", "whatsapp", "sms"]
    public static let severities = ["info", "warning", "critical"]

    /// The channel list with one switched on or off; unknown values the server sent stay.
    public static func toggled(_ channels: [String], _ channel: String, on: Bool) -> [String] {
        var out = channels.filter { $0 != channel }
        if on { out.append(channel) }
        return out
    }

    /// WhatsApp or SMS ticked without a number of one's own: they can't reach the person.
    public static func needsNumber(_ prefs: NotificationPrefsIO) -> Bool {
        let chans = Set(prefs.channels ?? [])
        let phone = (prefs.whatsappPhone ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return phone.isEmpty && (chans.contains("whatsapp") || chans.contains("sms"))
    }

    /// What `PUT /v1/ops/prefs` gets: the number trimmed (empty = none), quiet hours both set or
    /// both cleared.
    public static func prepared(_ prefs: NotificationPrefsIO) -> NotificationPrefsIO {
        var out = prefs
        let phone = (prefs.whatsappPhone ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        out.whatsappPhone = phone.isEmpty ? nil : phone
        if out.quietStart == nil || out.quietEnd == nil {
            out.quietStart = nil
            out.quietEnd = nil
        }
        return out
    }
}

/// The owner's short update: the hours offered (the web's), at most six (the server keeps 6–22).
public enum DigestHours {
    public static let offered = [9, 11, 13, 15, 17, 19, 21]
    public static let maxCount = 6

    public static func toggled(_ hours: [Int], _ hour: Int) -> [Int] {
        var set = Set(hours)
        if set.contains(hour) {
            set.remove(hour)
        } else if set.count < maxCount {
            set.insert(hour)
        }
        return set.sorted()
    }
}

// MARK: stand payment settings

/// The payment settings form, as typed. Money fields are text in shekels (empty cash = never).
public struct ProofSettingsDraft: Sendable, Hashable {
    public var photoMethods: [String]
    public var cashText: String
    public var toleranceText: String
    public var timeWindowMinutes: Int
    public var captureWindowMinutes: Int
    public var missingGraceMinutes: Int
    public var galleryAllowed: Bool
    public var gpsEnabled: Bool
    public var gpsRadiusM: Int
    public var alertPush: Bool
    public var alertPhone: String
    public var accountNamesText: String

    /// The server's defaults (nothing loaded yet).
    public init() {
        self.init(photoMethods: ["bit", "paybox"])
    }

    init(photoMethods: [String]) {
        self.photoMethods = photoMethods
        cashText = ""
        toleranceText = "0"
        timeWindowMinutes = 10
        captureWindowMinutes = 20
        missingGraceMinutes = 15
        galleryAllowed = true
        gpsEnabled = false
        gpsRadiusM = 300
        alertPush = true
        alertPhone = ""
        accountNamesText = ""
    }

    public init(_ s: ProofSettingsOut) {
        photoMethods = s.photoMethods ?? ["bit", "paybox"]
        cashText = s.cashThresholdAgorot.map(HandoverMath.cashInput) ?? ""
        toleranceText = HandoverMath.cashInput(s.amountToleranceAgorot ?? 0)
        timeWindowMinutes = s.timeWindowMinutes ?? 10
        captureWindowMinutes = s.captureWindowMinutes ?? 20
        missingGraceMinutes = s.missingGraceMinutes ?? 15
        galleryAllowed = s.galleryAllowed ?? true
        gpsEnabled = s.gpsEnabled ?? false
        gpsRadiusM = s.gpsRadiusM ?? 300
        alertPush = s.alertPush ?? true
        alertPhone = s.alertWhatsappPhone ?? ""
        accountNamesText = (s.accountNames ?? []).joined(separator: ", ")
    }
}

public enum ProofSettingsLogic {
    public static let minutesRange = 1...1440
    public static let radiusRange = 25...20_000
    public static let maxPhones = 10

    public enum Issue: Error, Sendable, Hashable { case cash, tolerance }

    /// The methods offered as switches: Bit and PayBox, card only while the till offers it or
    /// while it is still ticked from before (so it can be unticked), like the web.
    public static func offered(ticked: [String]) -> [String] {
        ["bit", "paybox", "card"].filter { $0 != "card" || PaymentFlags.cardEnabled || ticked.contains("card") }
    }

    public static func toggled(_ methods: [String], _ method: String, on: Bool) -> [String] {
        var out = methods.filter { $0 != method }
        if on { out.append(method) }
        return out
    }

    /// The receiving numbers stored, the older single `account_phone` included.
    public static func savedPhones(_ s: ProofSettingsOut) -> [String] {
        var seen = Set<String>()
        return ([s.accountPhone].compactMap { $0 } + (s.accountPhones ?? [])).filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// The names written in one field, separated by commas or lines: at least two letters, at
    /// most five names.
    public static func accountNames(_ text: String) -> [String] {
        let parts = text.split(whereSeparator: { $0 == "," || $0 == "\n" || $0 == "،" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= 2 }
            .map { String($0.prefix(80)) }
        return Array(parts.prefix(5))
    }

    /// The body for `PUT /v1/payments/proof-settings` (ranges kept to the API's), or what to fix.
    public static func body(_ d: ProofSettingsDraft) -> Result<ProofSettingsIn, Issue> {
        let cashTrimmed = d.cashText.trimmingCharacters(in: .whitespacesAndNewlines)
        var cash: Int?
        if !cashTrimmed.isEmpty {
            guard let v = Money.parse(cashTrimmed), v <= 10_000_000 else { return .failure(.cash) }
            cash = v
        }
        let tolTrimmed = d.toleranceText.trimmingCharacters(in: .whitespacesAndNewlines)
        var tolerance = 0
        if !tolTrimmed.isEmpty {
            guard let v = Money.parse(tolTrimmed), v <= 100_000 else { return .failure(.tolerance) }
            tolerance = v
        }
        let phone = d.alertPhone.trimmingCharacters(in: .whitespacesAndNewlines)
        var seen = Set<String>()
        return .success(ProofSettingsIn(
            photoMethods: d.photoMethods.filter { ["bit", "paybox", "card"].contains($0) && seen.insert($0).inserted },
            cashThresholdAgorot: cash,
            amountToleranceAgorot: tolerance,
            timeWindowMinutes: bounded(d.timeWindowMinutes, minutesRange),
            captureWindowMinutes: bounded(d.captureWindowMinutes, minutesRange),
            gpsEnabled: d.gpsEnabled,
            gpsRadiusM: bounded(d.gpsRadiusM, radiusRange),
            galleryAllowed: d.galleryAllowed,
            missingGraceMinutes: bounded(d.missingGraceMinutes, minutesRange),
            alertPush: d.alertPush,
            alertWhatsappPhone: phone.isEmpty ? nil : String(phone.prefix(30)),
            accountNames: accountNames(d.accountNamesText)))
    }

    /// The list after adding a typed number (sent as typed, the API normalizes it); nil when
    /// there is nothing to add or the list is full.
    public static func adding(_ phones: [String], _ typed: String) -> [String]? {
        let value = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, phones.count < maxPhones else { return nil }
        return phones + [value]
    }
}

// MARK: stand settings

public enum OpsSettingsLogic {
    /// The roles whose maximum discount the owner sets (the web's list; owners have no limit).
    public static let roles = ["stall_employee", "shift_manager", "branch_manager", "manager"]
    public static let bonusKinds = ["top_week", "over_target", "streak"]
    public static let presenceRadius = 50...1000
    public static let presenceGrace = 5...60

    public enum Issue: Error, Sendable, Hashable {
        /// A discount reason without a Hebrew name.
        case reasonName
        /// The red line must be below the green line.
        case thresholds
        case target
        case cashGap
    }

    /// A new reason's key (`^[a-z0-9_]{1,40}$`): "r" and the time in base 36, like the web.
    public static func newReasonKey(now: Date = Date()) -> String {
        "r" + String(Int(now.timeIntervalSince1970 * 1000), radix: 36)
    }

    public static func newBonus() -> BonusRule { BonusRule(kind: "top_week", amountAgorot: 10_000) }

    /// A bonus switched to another kind keeps its numbers and gets the new kind's defaults.
    public static func withKind(_ rule: BonusRule, _ kind: String) -> BonusRule {
        var out = rule
        out.kind = kind
        if kind == "over_target", out.pctBps == nil { out.pctBps = 500 }
        if kind != "over_target", out.amountAgorot == nil { out.amountAgorot = 10_000 }
        if kind == "streak", out.days == nil { out.days = 5 }
        return out
    }

    /// The body for `PUT /v1/stall-ops/settings` with the API's ranges kept, or what to fix.
    /// `targetText` empty = no daily target.
    public static func prepared(_ s: StallOpsSettingsIO, targetText: String, gapText: String) -> Result<StallOpsSettingsIO, Issue> {
        var out = s
        let reasons = (s.discountReasons ?? []).map { r in
            DiscountReason(key: r.key, he: String(r.he.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40)),
                           en: String((r.en ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(40)),
                           noteRequired: r.noteRequired ?? false, noLimit: r.noLimit)
        }
        if reasons.contains(where: { $0.he.isEmpty }) { return .failure(.reasonName) }
        out.discountReasons = Array(reasons.prefix(20))
        out.maxDiscountPct = (s.maxDiscountPct ?? [:]).mapValues { bounded($0, 0...100) }
        out.discountAlertCount = bounded(s.discountAlertCount ?? 6, 1...100)
        out.discountAlertPct = bounded(s.discountAlertPct ?? 30, 1...100)
        out.missingAlertUnits = bounded(s.missingAlertUnits ?? 1, 1...1000)
        let gap = gapText.trimmingCharacters(in: .whitespacesAndNewlines)
        if gap.isEmpty {
            out.cashGapAgorot = 0
        } else {
            guard let v = Money.parse(gap), v <= 10_000_000 else { return .failure(.cashGap) }
            out.cashGapAgorot = v
        }
        let target = targetText.trimmingCharacters(in: .whitespacesAndNewlines)
        if target.isEmpty {
            out.dailyTargetAgorot = nil
        } else {
            guard let v = Money.parse(target), v <= 100_000_000 else { return .failure(.target) }
            out.dailyTargetAgorot = v == 0 ? nil : v
        }
        let green = bounded(s.statusGreenPct ?? 40, 2...95)
        let red = bounded(s.statusRedPct ?? 15, 0...90)
        if red >= green { return .failure(.thresholds) }
        out.statusGreenPct = green
        out.statusRedPct = red
        out.statusRedUnits = bounded(s.statusRedUnits ?? 3, 0...1000)
        out.transferExpiryMinutes = bounded(s.transferExpiryMinutes ?? 120, 10...1440)
        let unitHe = (s.unitHe ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let unitEn = (s.unitEn ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        out.unitHe = unitHe.isEmpty ? "זרים" : String(unitHe.prefix(20))
        out.unitEn = unitEn.isEmpty ? "bunches" : String(unitEn.prefix(20))
        out.presenceRadiusM = bounded(s.presenceRadiusM ?? 150, presenceRadius)
        out.presenceGraceMin = bounded(s.presenceGraceMin ?? 15, presenceGrace)
        out.bonusRules = Array((s.bonusRules ?? []).prefix(10)).map { rule in
            var r = rule
            r.amountAgorot = rule.amountAgorot.map { bounded($0, 0...10_000_000) }
            r.pctBps = rule.pctBps.map { bounded($0, 0...10_000) }
            r.days = rule.days.map { bounded($0, 1...60) }
            return r
        }
        return .success(out)
    }

    /// The text fields' starting values (shekels; empty target = none).
    public static func targetText(_ s: StallOpsSettingsIO) -> String {
        s.dailyTargetAgorot.map(HandoverMath.cashInput) ?? ""
    }

    public static func gapText(_ s: StallOpsSettingsIO) -> String { HandoverMath.cashInput(s.cashGapAgorot ?? 0) }
}

// MARK: categories

public enum CategoryLogic {
    public static let nameLength = 1...80

    /// The API's order: position, then the Hebrew name.
    public static func sorted(_ list: [ShopCategoryOut]) -> [ShopCategoryOut] {
        list.sorted { a, b in
            let pa = a.position ?? 0, pb = b.position ?? 0
            return pa != pb ? pa < pb : a.nameHe < b.nameHe
        }
    }

    public static func validName(_ text: String) -> Bool {
        nameLength.contains(text.trimmingCharacters(in: .whitespacesAndNewlines).count)
    }

    /// After a drag from `source` to `destination` (SwiftUI's `onMove` indexes): every category
    /// whose position changes, with its new position (0, 1, 2… in the new order).
    public static func moved(_ list: [ShopCategoryOut], from source: [Int], to destination: Int) -> [(ShopCategoryOut, Int)] {
        var order = list
        let moving = source.sorted().map { order[$0] }
        for i in source.sorted(by: >) { order.remove(at: i) }
        let before = source.filter { $0 < destination }.count
        let at = min(max(destination - before, 0), order.count)
        order.insert(contentsOf: moving, at: at)
        return order.enumerated().compactMap { index, c in (c.position ?? 0) == index ? nil : (c, index) }
    }
}

@inline(__always)
private func bounded(_ v: Int, _ range: ClosedRange<Int>) -> Int { min(max(v, range.lowerBound), range.upperBound) }

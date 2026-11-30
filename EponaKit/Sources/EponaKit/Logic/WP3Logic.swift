import Foundation

// Pure helpers behind the stand sheet's hours and place, the stall's weekly editor and the
// chain alerts' settings. Mirrors the web's `chain/chain-logic.ts` (toWeek / fromWeek /
// minuteLabel / parseMinute) and `stall/logic.ts` (minutesOf / isOvernight / hasOverlap /
// validSlot). Unit-tested in `WP3Tests`.

// MARK: a stand's opening hours

/// One weekday's window (one per day, like the web's editor): closed, or from `start` to
/// `end` in minutes after midnight (`end` may be 1440 for "until midnight").
public struct StandDayHours: Sendable, Hashable {
    public var closed: Bool
    public var start: Int
    public var end: Int

    public init(closed: Bool, start: Int, end: Int) {
        self.closed = closed
        self.start = start
        self.end = end
    }

    /// Open with a window that ends after it starts.
    public var isValid: Bool { closed || (start >= 0 && end <= 1440 && start < end) }
}

public enum StandHours {
    /// The web's default for a new stand: Sunday–Thursday 08:00–20:00, Friday 07:00–15:00,
    /// Saturday closed.
    public static let defaultWeek: [StandDayHours] = [
        StandDayHours(closed: false, start: 480, end: 1200),
        StandDayHours(closed: false, start: 480, end: 1200),
        StandDayHours(closed: false, start: 480, end: 1200),
        StandDayHours(closed: false, start: 480, end: 1200),
        StandDayHours(closed: false, start: 480, end: 1200),
        StandDayHours(closed: false, start: 420, end: 900),
        StandDayHours(closed: true, start: 480, end: 1200),
    ]

    /// The API's hours JSON ({"0": [[480, 1200]], ...}, 0 = Sunday) → seven rows; a day without
    /// a window is closed. Only the first window of a day is edited (like the web).
    public static func week(from hours: [String: JSONValue]?) -> [StandDayHours] {
        (0..<7).map { day in
            guard case .array(let windows)? = hours?[String(day)],
                  case .array(let pair)? = windows.first,
                  let start = pair.first?.int,
                  let end = pair.dropFirst().first?.int
            else { return StandDayHours(closed: true, start: 480, end: 1200) }
            return StandDayHours(closed: false, start: start, end: end)
        }
    }

    /// Seven rows → the API's hours JSON; closed days and empty windows are left out.
    public static func hours(from week: [StandDayHours]) -> [String: JSONValue] {
        var out: [String: JSONValue] = [:]
        for (day, d) in week.enumerated() where !d.closed && d.start < d.end {
            out[String(day)] = .array([.array([.number(Double(d.start)), .number(Double(d.end))])])
        }
        return out
    }

    /// "Copy Sunday to the working week": Sunday's row on Monday–Thursday, Friday and
    /// Saturday unchanged (the web's `copyToWeek`).
    public static func copySunday(_ week: [StandDayHours]) -> [StandDayHours] {
        guard let sunday = week.first else { return week }
        return week.enumerated().map { day, d in day <= 4 ? sunday : d }
    }

    /// "HH:MM" for minutes after midnight (clamped to 0…1440; 1440 → "24:00").
    public static func label(_ minute: Int) -> String {
        let m = max(0, min(1440, minute))
        return String(format: "%02d:%02d", m / 60, m % 60)
    }

    /// Minutes after midnight from an hour and minute picker; a closing time of 00:00 means
    /// midnight (1440), as the web reads it.
    public static func minutes(hour: Int, minute: Int, closing: Bool) -> Int {
        let m = max(0, min(23, hour)) * 60 + max(0, min(59, minute))
        return closing && m == 0 ? 1440 : m
    }
}

// MARK: a stand's place

/// How the stand's map point is set: a built-in city's centre or a pin (coordinates).
public enum StandPlaceMode: String, Sendable, Hashable, CaseIterable {
    case city, pin
}

/// The stand sheet's place section → `BranchPlaceIn`.
public struct StandPlaceDraft: Sendable, Hashable {
    public var mode: StandPlaceMode
    public var cityKey: String
    public var lat: Double?
    public var lng: Double?
    public var code: String
    public var ownRadius: Bool
    public var radius: Int

    /// The radius range the API clamps to (`presence_logic.clamp_radius`).
    public static let radiusRange = 50...1000

    public init(_ branch: ChainBranchOut?) {
        let hasPoint = branch?.lat != nil && branch?.lng != nil
        let key = branch?.cityKey ?? ""
        mode = hasPoint && key.isEmpty ? .pin : .city
        cityKey = key
        lat = branch?.lat
        lng = branch?.lng
        code = branch?.code ?? ""
        ownRadius = branch?.presenceRadiusM != nil
        radius = min(max(branch?.presenceRadiusM ?? 150, Self.radiusRange.lowerBound), Self.radiusRange.upperBound)
    }

    /// A rough Israel box (the API checks the real outline and answers `coordinates-outside`).
    public static func inIsrael(lat: Double, lng: Double) -> Bool {
        (29.3...33.5).contains(lat) && (34.0...36.0).contains(lng)
    }

    /// The code is at most 12 characters; a pin needs both coordinates inside the box.
    public var isValid: Bool {
        guard code.trimmingCharacters(in: .whitespaces).count <= 12 else { return false }
        if mode == .pin, let lat, let lng { return Self.inIsrael(lat: lat, lng: lng) }
        return true
    }

    public var body: BranchPlaceIn {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        let radiusValue: Int? = ownRadius ? radius : nil
        switch mode {
        case .city:
            return BranchPlaceIn(cityKey: cityKey.isEmpty ? nil : cityKey, code: trimmed.isEmpty ? nil : trimmed,
                                 presenceRadiusM: radiusValue)
        case .pin:
            return BranchPlaceIn(code: trimmed.isEmpty ? nil : trimmed, lat: lat, lng: lng, presenceRadiusM: radiusValue)
        }
    }

    /// The place changed from what the stand has (nothing to send otherwise).
    public func differs(from branch: ChainBranchOut?) -> Bool {
        self != StandPlaceDraft(branch)
    }
}

// MARK: the stall's week

/// One slot being edited (places by id, times "HH:MM").
public struct StallDraftSlot: Sendable, Hashable, Identifiable {
    public let id: UUID
    public var placeId: UUID?
    public var weekday: Int
    public var start: String
    public var end: String

    public init(id: UUID = UUID(), placeId: UUID?, weekday: Int, start: String, end: String) {
        self.id = id
        self.placeId = placeId
        self.weekday = weekday
        self.start = start
        self.end = end
    }

    public init(_ slot: StallSlotOut) {
        self.init(id: slot.id, placeId: slot.placeId, weekday: slot.weekday, start: slot.start, end: slot.end)
    }
}

public enum StallWeek {
    /// The Israeli week: Sunday (0) to Saturday (6).
    public static let weekdays = Array(0...6)
    public static let maxSlots = 60

    /// "HH:MM" → minutes after midnight ("24:00" → 1440); garbage → 0.
    public static func minutes(_ hhmm: String) -> Int {
        let parts = hhmm.split(separator: ":").map { Int($0) ?? 0 }
        let h = parts.first ?? 0
        let m = parts.count > 1 ? parts[1] : 0
        return h * 60 + m
    }

    /// Minutes → "HH:MM" (00:00…23:59).
    public static func hhmm(_ minutes: Int) -> String {
        let m = ((minutes % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", m / 60, m % 60)
    }

    /// An end at or before the start runs past midnight (a night market 20:00–02:00).
    public static func isOvernight(start: String, end: String) -> Bool {
        minutes(end) <= minutes(start)
    }

    /// A place is picked, the times differ and the start is a real time of day.
    public static func isValid(_ slot: StallDraftSlot) -> Bool {
        slot.placeId != nil && slot.start != slot.end && minutes(slot.start) < 1440
    }

    /// Mirrors the API's `schedule.overlaps`: a stall is in one place at a time (Saturday
    /// night slots meet Sunday morning).
    public static func hasOverlap(_ slots: [StallDraftSlot]) -> Bool {
        var spans: [(Int, Int)] = []
        for s in slots {
            let start = s.weekday * 1440 + minutes(s.start)
            let end = s.weekday * 1440 + minutes(s.end) + (isOvernight(start: s.start, end: s.end) ? 1440 : 0)
            spans.append((start, end))
            if s.weekday == 6 { spans.append((start - 7 * 1440, end - 7 * 1440)) }
        }
        spans.sort { $0.0 < $1.0 }
        guard spans.count > 1 else { return false }
        for i in 1..<spans.count where spans[i - 1].1 > spans[i].0 { return true }
        return false
    }

    /// One weekday's slots in time order.
    public static func slots(on weekday: Int, _ slots: [StallDraftSlot]) -> [StallDraftSlot] {
        slots.filter { $0.weekday == weekday }.sorted { minutes($0.start) < minutes($1.start) }
    }

    /// What `PUT /v1/stall/schedule` sends (slots without a place are left out; the save is
    /// disabled while any is invalid anyway).
    public static func body(_ slots: [StallDraftSlot]) -> ScheduleIn {
        ScheduleIn(slots: slots.compactMap { s in
            s.placeId.map { SlotIn(placeId: $0, weekday: s.weekday, start: s.start, end: s.end) }
        })
    }

    /// Whether the week can be saved.
    public static func canSave(_ slots: [StallDraftSlot]) -> Bool {
        slots.count <= maxSlots && slots.allSatisfy(isValid) && !hasOverlap(slots)
    }
}

// MARK: chain alerts

/// The chain alert rules the settings screen lists (the web's `ChainAlerts.tsx::RULES`), in order.
public enum ChainAlertRule: String, Sendable, Hashable, CaseIterable, Identifiable {
    case noOpenShift = "no_open_shift"
    case cashDiscrepancy = "cash_discrepancy"
    case soldOutEarly = "sold_out_early"
    case salesDrop = "sales_drop"
    case highVoids = "high_voids"
    case orderLate = "order_late"

    public var id: String { rawValue }
}

public extension AlertSettingsIO {
    /// The API's defaults (the spec's), used where an answer leaves a field out.
    static let defaults = AlertSettingsIO(
        cashThresholdAgorot: 5000, disabledRules: [], openGraceMinutes: 30, orderLeadMinutes: 15,
        push: true, salesCheckMinute: 780, salesDropPct: 30, soldOutBeforeMinute: 720, voidsThreshold: 3)

    /// Every field filled (the answer's value, else the default).
    var filled: AlertSettingsIO {
        let d = Self.defaults
        return AlertSettingsIO(
            cashThresholdAgorot: cashThresholdAgorot ?? d.cashThresholdAgorot,
            disabledRules: disabledRules ?? [],
            openGraceMinutes: openGraceMinutes ?? d.openGraceMinutes,
            orderLeadMinutes: orderLeadMinutes ?? d.orderLeadMinutes,
            push: push ?? true,
            salesCheckMinute: salesCheckMinute ?? d.salesCheckMinute,
            salesDropPct: salesDropPct ?? d.salesDropPct,
            soldOutBeforeMinute: soldOutBeforeMinute ?? d.soldOutBeforeMinute,
            voidsThreshold: voidsThreshold ?? d.voidsThreshold)
    }

    func isOn(_ rule: ChainAlertRule) -> Bool { !(disabledRules ?? []).contains(rule.rawValue) }

    mutating func set(_ rule: ChainAlertRule, on: Bool) {
        var list = (disabledRules ?? []).filter { $0 != rule.rawValue }
        if !on { list.append(rule.rawValue) }
        disabledRules = list
    }

    /// Every number inside the API's limits (so a save never answers 422).
    var clamped: AlertSettingsIO {
        func clamp(_ v: Int?, _ lo: Int, _ hi: Int) -> Int? { v.map { min(max($0, lo), hi) } }
        var out = self
        out.cashThresholdAgorot = clamp(cashThresholdAgorot, 0, 1_000_000)
        out.openGraceMinutes = clamp(openGraceMinutes, 5, 180)
        out.orderLeadMinutes = clamp(orderLeadMinutes, 5, 120)
        out.salesCheckMinute = clamp(salesCheckMinute, 480, 1200)
        out.salesDropPct = clamp(salesDropPct, 5, 90)
        out.soldOutBeforeMinute = clamp(soldOutBeforeMinute, 360, 1200)
        out.voidsThreshold = clamp(voidsThreshold, 1, 50)
        return out
    }
}

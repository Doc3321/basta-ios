import Foundation

/// The active-hours form: seven rows (one per weekday), mirrored from the web's
/// `components/stall-ops/active-hours-logic.ts`.
public struct ActiveDayRow: Sendable, Hashable, Identifiable {
    public var day: Int
    public var on: Bool
    public var start: Int
    public var end: Int
    public var id: Int { day }

    public init(day: Int, on: Bool, start: Int, end: Int) {
        self.day = day
        self.on = on
        self.start = start
        self.end = end
    }
}

public enum ActiveHoursPreset: String, CaseIterable, Sendable {
    case everyDay, weekdays, fridayOnly, none
}

public enum ActiveHoursLogic {
    public static let defaultStart = 7 * 60
    public static let defaultEnd = 19 * 60

    public static func rows(_ ranges: [ActiveRange]) -> [ActiveDayRow] {
        (0...6).map { day in
            if let r = ranges.first(where: { $0.day == day }) {
                return ActiveDayRow(day: day, on: true, start: r.start, end: r.end)
            }
            return ActiveDayRow(day: day, on: false, start: defaultStart, end: defaultEnd)
        }
    }

    public static func ranges(_ rows: [ActiveDayRow]) -> [ActiveRange] {
        rows.filter { $0.on && $0.start < $0.end }
            .map { ActiveRange(day: $0.day, start: $0.start, end: $0.end) }
    }

    public static func badDays(_ rows: [ActiveDayRow]) -> [Int] {
        rows.filter { $0.on && $0.start >= $0.end }.map(\.day)
    }

    public static func apply(_ preset: ActiveHoursPreset, to rows: [ActiveDayRow]) -> [ActiveDayRow] {
        rows.map { r in
            var row = r
            switch preset {
            case .everyDay: row.on = true
            case .weekdays: row.on = r.day != 6
            case .fridayOnly:
                row.on = r.day == 5
                if r.day == 5 && !r.on {
                    row.start = 7 * 60
                    row.end = 15 * 60
                }
            case .none: row.on = false
            }
            return row
        }
    }
}

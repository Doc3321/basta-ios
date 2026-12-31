import Foundation

/// Pure helpers for the calendar; the rules (who may be booked, what is free) live in the API.
public enum AppointmentLogic {
    /// The services a person gives: those naming them, and those naming nobody.
    public static func services(_ types: [AppointmentTypeOut], for user: UUID?) -> [AppointmentTypeOut] {
        guard let user else { return types }
        return types.filter { ($0.staffIds ?? []).isEmpty || ($0.staffIds ?? []).contains(user) }
    }

    public static func blankAsNil(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? nil : t
    }

    /// Where a new booking starts: today the next quarter hour, another day 10:00.
    public static func firstTime(on day: LocalDate, now: Date = Date()) -> Date {
        guard day == JerusalemTime.day(of: now) else {
            return JerusalemTime.calendar.date(byAdding: .hour, value: 10, to: JerusalemTime.start(of: day))
                ?? JerusalemTime.start(of: day)
        }
        let quarter: TimeInterval = 15 * 60
        return Date(timeIntervalSince1970: (now.timeIntervalSince1970 / quarter).rounded(.up) * quarter)
    }

    // MARK: the day grid

    /// Minutes into the day; before it is 0, after it is midnight.
    static func minutes(_ date: Date, on day: LocalDate) -> Int {
        if date < JerusalemTime.start(of: day) { return 0 }
        guard JerusalemTime.day(of: date) == day else { return 24 * 60 }
        let c = JerusalemTime.calendar.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    /// The hours to draw: 08:00 to 21:00, wider when a booking is outside them (time off is not).
    public static func hours(_ people: [StaffCalendarOut], on day: LocalDate) -> ClosedRange<Int> {
        var first = 8, last = 21
        for item in people.flatMap(\.items) where item.kind != "time_off" && item.kind != "google" {
            first = min(first, minutes(item.startsAt, on: day) / 60)
            last = max(last, min(minutes(item.endsAt, on: day) / 60 + 1, 24))
        }
        return first...last
    }

    /// One person's day as blocks, in minutes from the first hour; those that overlap share the width.
    public static func place(_ items: [CalendarItemOut], on day: LocalDate, hours: ClosedRange<Int>) -> [PlacedItem] {
        let from = hours.lowerBound * 60, to = hours.upperBound * 60
        var timed: [(item: CalendarItemOut, start: Int, end: Int)] = []
        for item in items where item.endsAt > item.startsAt {
            let start = max(minutes(item.startsAt, on: day), from)
            let end = minutes(item.endsAt, on: day)
            if start < to, end > from { timed.append((item, start, min(max(end, start + 15), to))) }
        }
        timed.sort { a, b in a.start == b.start ? a.end > b.end : a.start < b.start }
        var out: [PlacedItem] = []
        var cluster: [PlacedItem] = []
        var ends: [Int] = []  // where each lane of the cluster is free again
        func flush() {
            out += cluster.map { PlacedItem(item: $0.item, top: $0.top, minutes: $0.minutes, lane: $0.lane, lanes: ends.count) }
            cluster = []
            ends = []
        }
        for t in timed {
            if let last = ends.max(), t.start >= last { flush() }
            let lane = ends.firstIndex { $0 <= t.start } ?? ends.count
            if lane == ends.count { ends.append(t.end) } else { ends[lane] = t.end }
            cluster.append(PlacedItem(item: t.item, top: t.start - from, minutes: t.end - t.start, lane: lane, lanes: 1))
        }
        flush()
        return out
    }

    /// What can still happen to an appointment (`scheduling/states.py`): cancelled is final.
    public static func canPay(_ item: CalendarItemOut) -> Bool {
        item.isAppointment && item.paidAgorot == nil && (item.status == .booked || item.status == .done)
    }

    public static func canMove(_ item: CalendarItemOut) -> Bool {
        item.isAppointment && item.status == .booked
    }

    /// The methods with money, in the picker's order, then anything newer than this app.
    public static func methods(_ byMethod: [String: Int]) -> [(method: AppointmentPayMethod, agorot: Int)] {
        AppointmentPayMethod.allCases.compactMap { m in
            let sum = m == .unknown
                ? byMethod.filter { AppointmentPayMethod(rawValue: $0.key) == nil }.values.reduce(0, +)
                : byMethod[m.rawValue] ?? 0
            return sum > 0 ? (m, sum) : nil
        }
    }
}

/// A block of the day grid (`AppointmentLogic.place`).
public struct PlacedItem: Sendable, Hashable, Identifiable {
    public let item: CalendarItemOut
    /// Minutes from the grid's first hour, and how long it is.
    public let top: Int
    public let minutes: Int
    /// Its place among those at the same time, and how many share the width.
    public let lane: Int
    public let lanes: Int

    public var id: String { "\(item.kind):\(item.id)" }
}

public enum RevenuePeriod: String, Sendable, Hashable, CaseIterable {
    case today, week, month

    /// Today, since Sunday, or since the 1st.
    public func start(_ today: LocalDate) -> LocalDate {
        switch self {
        case .today: today
        case .week: JerusalemTime.week(containing: today).lowerBound
        case .month: LocalDate(year: today.year, month: today.month, day: 1)
        }
    }
}

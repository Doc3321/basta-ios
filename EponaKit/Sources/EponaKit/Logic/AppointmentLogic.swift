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

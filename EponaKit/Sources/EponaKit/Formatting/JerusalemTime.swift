import Foundation

/// Business time is Asia/Jerusalem, whatever the phone's zone (an owner abroad still sees the
/// stand's day and hours). Pure functions with an explicit instant, like the API's.
public enum JerusalemTime {
    public static let zone = TimeZone(identifier: "Asia/Jerusalem")!

    public static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone
        c.firstWeekday = 1  // Sunday
        return c
    }()

    /// The business day an instant falls on.
    public static func day(of date: Date) -> LocalDate {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return LocalDate(year: c.year!, month: c.month!, day: c.day!)
    }

    public static func today(now: Date = Date()) -> LocalDate { day(of: now) }

    /// Midnight starting that business day (DST-aware).
    public static func start(of day: LocalDate) -> Date {
        calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day))!
    }

    public static func adding(days: Int, to day: LocalDate) -> LocalDate {
        let shifted = calendar.date(byAdding: .day, value: days, to: start(of: day).addingTimeInterval(12 * 3600))!
        return self.day(of: shifted)
    }

    /// 0 = Sunday … 6 = Saturday (the API's weekday numbering).
    public static func weekday(of day: LocalDate) -> Int {
        calendar.component(.weekday, from: start(of: day).addingTimeInterval(12 * 3600)) - 1
    }

    /// The hour (0–23) on the Jerusalem clock.
    public static func hour(of date: Date) -> Int {
        calendar.component(.hour, from: date)
    }

    /// "09:30" on the Jerusalem clock (24-hour, both locales).
    public static func clock(_ date: Date) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    /// Minutes after midnight (shop windows) as "09:30".
    public static func clock(minutes: Int) -> String {
        let m = ((minutes % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", m / 60, m % 60)
    }

    /// "09:30–10:15", isolated so the start stays first in RTL text.
    public static func timeRange(startMinutes: Int, endMinutes: Int) -> String {
        Bidi.ltr(clock(minutes: startMinutes) + "–" + clock(minutes: endMinutes))
    }

    /// "04/10" (day/month, as written in Israel).
    public static func shortDate(_ day: LocalDate) -> String {
        String(format: "%02d/%02d", day.day, day.month)
    }

    /// Sunday–Saturday week containing `day`.
    public static func week(containing day: LocalDate) -> ClosedRange<LocalDate> {
        let start = adding(days: -weekday(of: day), to: day)
        return start...adding(days: 6, to: start)
    }

    /// "Updated 2 min ago" granularity for the live dashboards.
    public static func minutesAgo(_ date: Date, now: Date = Date()) -> Int {
        max(0, Int(now.timeIntervalSince(date) / 60))
    }
}

/// Israeli phone numbers as written locally ("+972541234567" → "054-123-4567"), isolated. Data
/// stays E.164 (the web's `formatPhone`).
public enum PhoneText {
    public static func format(_ value: String?) -> String {
        guard let value, !value.isEmpty else { return "" }
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        let digits = trimmed.filter(\.isASCII).filter(\.isNumber)
        var local: String?
        if trimmed.hasPrefix("+") {
            if digits.hasPrefix("972") { local = "0" + digits.dropFirst(3) }
        } else if digits.hasPrefix("00972") {
            local = "0" + digits.dropFirst(5)
        } else if digits.hasPrefix("972"), digits.count >= 11 {
            local = "0" + digits.dropFirst(3)
        } else if digits.hasPrefix("0") {
            local = digits
        }
        if let l = local, l.count == 10 {
            let a = l.prefix(3), b = l.dropFirst(3).prefix(3), c = l.dropFirst(6)
            return Bidi.ltr("\(a)-\(b)-\(c)")
        }
        if let l = local, l.count == 9 {
            let a = l.prefix(2), b = l.dropFirst(2).prefix(3), c = l.dropFirst(5)
            return Bidi.ltr("\(a)-\(b)-\(c)")
        }
        return Bidi.ltr(trimmed)
    }
}

import Foundation

/// A calendar day as the API sends it ("2026-10-04", OpenAPI `format: date`). Business days are
/// Asia/Jerusalem days; this type carries no time zone on purpose.
public struct LocalDate: Codable, Sendable, Hashable, Comparable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public init?(_ text: String) {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              (1...12).contains(m), (1...31).contains(d)
        else { return nil }
        self.init(year: y, month: m, day: d)
    }

    public var description: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.singleValueContainer()
        let raw = try c.decode(String.self)
        guard let value = LocalDate(raw) else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Not a date: \(raw)")
        }
        self = value
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(description)
    }

    public static func < (a: LocalDate, b: LocalDate) -> Bool {
        (a.year, a.month, a.day) < (b.year, b.month, b.day)
    }
}

/// Parses the API's date-times. Pydantic writes "2026-10-04T09:30:00.123456Z" or with an
/// offset ("+03:00"); a value without a zone is UTC (the API stores naive UTC). Hand-written so
/// it behaves the same everywhere (any number of fractional digits, no formatter state).
public enum APIDateTime {
    public static func parse(_ text: String) -> Date? {
        let chars = Array(text.utf8)
        func num(_ from: Int, _ len: Int) -> Int? {
            guard from + len <= chars.count else { return nil }
            var v = 0
            for i in from..<(from + len) {
                let c = chars[i]
                guard c >= 48, c <= 57 else { return nil }
                v = v * 10 + Int(c - 48)
            }
            return v
        }
        guard chars.count >= 19,
              let year = num(0, 4), chars[4] == 45,
              let month = num(5, 2), chars[7] == 45,
              let day = num(8, 2), chars[10] == 84 || chars[10] == 32,
              let hour = num(11, 2), chars[13] == 58,
              let minute = num(14, 2), chars[16] == 58,
              let second = num(17, 2)
        else { return nil }
        var i = 19
        var fraction = 0.0
        if i < chars.count, chars[i] == 46 {
            i += 1
            var scale = 0.1
            let start = i
            while i < chars.count, chars[i] >= 48, chars[i] <= 57 {
                fraction += Double(chars[i] - 48) * scale
                scale /= 10
                i += 1
            }
            if i == start { return nil }
        }
        var offset = 0
        if i < chars.count {
            let c = chars[i]
            if c == 90 || c == 122 {  // Z
                i += 1
            } else if c == 43 || c == 45 {  // + / -
                guard let oh = num(i + 1, 2) else { return nil }
                var j = i + 3
                var om = 0
                if j < chars.count, chars[j] == 58 { j += 1 }
                if let m = num(j, 2) {
                    om = m
                    j += 2
                }
                offset = (oh * 3600 + om * 60) * (c == 45 ? -1 : 1)
                i = j
            } else {
                return nil
            }
        }
        guard i == chars.count else { return nil }
        guard (1...12).contains(month), (1...31).contains(day), hour < 24, minute < 60, second < 61
        else { return nil }
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = hour
        comps.minute = minute
        comps.second = second
        guard let base = utcCalendar.date(from: comps) else { return nil }
        return base.addingTimeInterval(fraction - Double(offset))
    }

    /// "2026-10-04T06:30:00.000Z": what the web POS sends for `sold_at` / `opened_at`.
    public static func format(_ date: Date) -> String {
        let comps = utcCalendar.dateComponents(
            [.year, .month, .day, .hour, .minute, .second, .nanosecond], from: date)
        let ms = (comps.nanosecond ?? 0) / 1_000_000
        return String(
            format: "%04d-%02d-%02dT%02d:%02d:%02d.%03dZ",
            comps.year ?? 0, comps.month ?? 0, comps.day ?? 0,
            comps.hour ?? 0, comps.minute ?? 0, comps.second ?? 0, ms)
    }

    static let utcCalendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
}

public enum APICoding {
    public static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let c = try decoder.singleValueContainer()
            let raw = try c.decode(String.self)
            guard let date = APIDateTime.parse(raw) else {
                throw DecodingError.dataCorruptedError(in: c, debugDescription: "Not a date-time: \(raw)")
            }
            return date
        }
        return d
    }

    public static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .custom { date, encoder in
            var c = encoder.singleValueContainer()
            try c.encode(APIDateTime.format(date))
        }
        e.outputFormatting = [.sortedKeys]
        return e
    }
}

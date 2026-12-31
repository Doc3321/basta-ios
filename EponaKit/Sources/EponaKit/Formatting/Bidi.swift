import Foundation

/// Bidi-safe numbers, the same rules as the web's `src/lib/format.ts`: signed values, ranges,
/// times and phone numbers inside Hebrew text are wrapped in a left-to-right isolate
/// (U+2066 … U+2069) so "−0.06" or "09:30–10:15" never reorder.
public enum Bidi {
    public static let lri = "\u{2066}"
    public static let rli = "\u{2067}"
    public static let pdi = "\u{2069}"
    static let marks: Set<Character> = ["\u{200E}", "\u{200F}", "\u{061C}"]
    static let isolates: Set<Character> = ["\u{2066}", "\u{2067}", "\u{2068}", "\u{2069}"]

    public static func ltr(_ text: String) -> String { lri + text + pdi }

    /// A Hebrew amount as it reads on the site: the number, then the symbol to its left. One
    /// right-to-left unit wherever it stands, also inside a left-to-right sum.
    static func hebrewAmount(_ number: String, _ symbol: String) -> String {
        rli + ltr(number) + "\u{00A0}" + symbol + pdi
    }

    /// Removes bidi marks and isolates (comparisons, plain-text exports, the share sheet).
    public static func strip(_ text: String) -> String {
        String(text.filter { !marks.contains($0) && !isolates.contains($0) })
    }
}

/// The locale the app formats for: Hebrew (default, RTL) or English, both as written in Israel.
public enum AppLocale: String, Sendable, CaseIterable, Codable {
    case he, en

    public init(identifier: String) {
        self = identifier.lowercased().hasPrefix("en") ? .en : .he
    }

    public var isRTL: Bool { self == .he }
}

/// Plain number formatting, deterministic (no ICU state): "1,234.5". Both he-IL and en-IL group
/// with "," and use "." for decimals.
public enum NumberText {
    public static let minus = "\u{2212}"

    public static func grouped(_ value: Int) -> String {
        let digits = String(value.magnitude)
        var out = ""
        for (i, ch) in digits.enumerated() {
            if i > 0, (digits.count - i) % 3 == 0 { out.append(",") }
            out.append(ch)
        }
        return out
    }

    /// `value` with up to `maxFraction` decimals (trailing zeros dropped), at least `minFraction`.
    public static func decimal(_ value: Double, minFraction: Int = 0, maxFraction: Int = 1) -> String {
        let scale = pow(10.0, Double(maxFraction))
        let rounded = (abs(value) * scale).rounded() / scale
        let whole = Int(rounded)
        var fraction = Int(((rounded - Double(whole)) * scale).rounded())
        var digits = maxFraction
        while digits > minFraction, fraction % 10 == 0, digits > 0 {
            fraction /= 10
            digits -= 1
        }
        var text = grouped(whole)
        if digits > 0 {
            let f = String(fraction)
            text += "." + String(repeating: "0", count: max(0, digits - f.count)) + f
        }
        return text
    }

    /// A localized number; a Hebrew negative is isolated so the sign stays in front.
    public static func number(_ value: Double, locale: AppLocale, maxFraction: Int = 1) -> String {
        let body = decimal(value, maxFraction: maxFraction)
        let isZero = body.allSatisfy { $0 == "0" || $0 == "." || $0 == "," }
        guard value < 0, !isZero else { return body }
        return locale == .he ? Bidi.ltr("-" + body) : "-" + body
    }

    /// Always signed: "+1.2" / "−0.4" / "0", isolated.
    public static func signed(_ value: Double, locale: AppLocale, maxFraction: Int = 1) -> String {
        let body = decimal(value, maxFraction: maxFraction)
        if body.allSatisfy({ $0 == "0" || $0 == "." }) { return body }
        return Bidi.ltr((value > 0 ? "+" : minus) + body)
    }

    /// "42%" from 0.42.
    public static func percent(_ ratio: Double, locale: AppLocale) -> String {
        let n = number(ratio * 100, locale: locale, maxFraction: 0)
        return n.hasPrefix(Bidi.lri) ? n + "%" : (locale == .he ? Bidi.ltr(n + "%") : n + "%")
    }

    /// Signed percentage change, e.g. "+12%" vs last week. nil when there's no base.
    public static func change(_ now: Int, vs base: Int, locale: AppLocale) -> String? {
        guard base > 0 else { return nil }
        let pct = (Double(now) - Double(base)) / Double(base) * 100
        let body = decimal(pct, maxFraction: 0)
        if body == "0" { return Bidi.ltr("0%") }
        return Bidi.ltr((pct > 0 ? "+" : minus) + body + "%")
    }
}

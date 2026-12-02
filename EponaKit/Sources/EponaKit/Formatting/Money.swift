import Foundation

/// Money is integer agorot (1 ₪ = 100 agorot), as the API stores it. Formatting matches the
/// web's `formatMoney`: whole shekels drop ".00" (`auto`), English puts ₪ first ("₪129.90"),
/// Hebrew after ("129.90 ₪"). Hebrew amounts are isolated LTR so a negative or a range never
/// reorders inside a Hebrew sentence.
public enum Money {
    public static let symbol = "₪"

    public enum Agorot: Sendable {
        /// Hide ".00" on whole shekels.
        case auto
        /// Always two decimals (receipts, cash counts).
        case always
    }

    public static func format(_ agorot: Int, locale: AppLocale, agorotMode: Agorot = .auto) -> String {
        let negative = agorot < 0
        let magnitude = agorot.magnitude
        let shekels = Int(magnitude / 100)
        let rest = Int(magnitude % 100)
        var amount = NumberText.grouped(shekels)
        if agorotMode == .always || rest != 0 {
            amount += "." + (rest < 10 ? "0" : "") + String(rest)
        }
        switch locale {
        case .en:
            return (negative ? "-" : "") + symbol + amount
        case .he:
            // The number keeps its sign in front; the symbol follows, inside the isolate so the
            // whole amount moves as one unit in RTL text.
            return Bidi.ltr((negative ? "-" : "") + amount + "\u{00A0}" + symbol)
        }
    }

    /// Signed difference, e.g. a cash count off by "+₪20" / "−₪35.50".
    public static func signed(_ agorot: Int, locale: AppLocale) -> String {
        if agorot == 0 { return format(0, locale: locale) }
        let body = Bidi.strip(format(abs(agorot), locale: locale))
        return Bidi.ltr((agorot > 0 ? "+" : NumberText.minus) + body)
    }

    /// Compact amounts for chart axes and tiles: "₪12.4K" / "12.4K ₪".
    public static func compact(_ agorot: Int, locale: AppLocale) -> String {
        let shekels = Double(agorot) / 100
        let (value, suffix): (Double, String) =
            abs(shekels) >= 1_000_000 ? (shekels / 1_000_000, "M")
            : abs(shekels) >= 10_000 ? (shekels / 1_000, "K")
            : (shekels, "")
        let body = NumberText.decimal(value, maxFraction: suffix.isEmpty ? 0 : 1) + suffix
        let sign = shekels < 0 ? "-" : ""
        return locale == .en ? sign + symbol + body : Bidi.ltr(sign + body + "\u{00A0}" + symbol)
    }

    /// Parses what a cashier types ("120", "120.5", "1,250.90", "₪80") into agorot. nil when it
    /// isn't an amount.
    public static func parse(_ text: String) -> Int? {
        let cleaned = Bidi.strip(NumberInput.typed(text))
            .replacingOccurrences(of: symbol, with: "")
            .replacingOccurrences(of: ",", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        let parts = cleaned.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count <= 2, let whole = Int(parts[0].isEmpty ? "0" : String(parts[0])), whole >= 0
        else { return nil }
        var cents = 0
        if parts.count == 2 {
            let f = String(parts[1])
            guard f.count <= 2, f.allSatisfy(\.isNumber), let v = Int(f.isEmpty ? "0" : f) else { return nil }
            cents = f.count == 1 ? v * 10 : v
        }
        let (total, overflow) = whole.multipliedReportingOverflow(by: 100)
        guard !overflow else { return nil }
        return total + cents
    }
}

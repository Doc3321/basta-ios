import Foundation

/// What a person types into a number, money, phone or code field, made safe to show and to parse
/// (founder report 2026-12-02: in Hebrew, digits typed into number fields did not appear; the
/// same report YallaJob had on 2026-11-16).
///
/// A phone set to Hebrew or Arabic can send text that plain ASCII checks refuse: invisible
/// direction marks (U+200E, U+200F, U+061C, U+202A-U+202E, U+2066-U+2069) that RTL keyboards,
/// paste and autofill add around digits, Arabic-Indic (U+0660-U+0669) and Persian (U+06F0-U+06F9)
/// digits, and the Arabic decimal separator U+066B. Number fields keep what was typed and the
/// parsers read it, so no input is silently thrown away.
public enum NumberInput {
    /// Direction marks and other invisible format characters that never belong in a number.
    public static func isInvisibleMark(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x200B...0x200F, 0x061C, 0x202A...0x202E, 0x2066...0x2069, 0xFEFF: return true
        default: return false
        }
    }

    /// The ASCII digit for an Arabic-Indic or Persian digit, or nil for anything else.
    public static func asciiDigit(_ scalar: Unicode.Scalar) -> Unicode.Scalar? {
        switch scalar.value {
        case 0x0660...0x0669: return Unicode.Scalar(scalar.value - 0x0660 + 0x30)
        case 0x06F0...0x06F9: return Unicode.Scalar(scalar.value - 0x06F0 + 0x30)
        default: return nil
        }
    }

    /// The text a number field shows: digits in ASCII, direction marks gone, the Arabic decimal
    /// separator as a point. Everything else the person typed (a comma, a plus, a hyphen) stays.
    public static func typed(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if isInvisibleMark(scalar) { continue }
            if let digit = asciiDigit(scalar) {
                out.append(digit)
            } else if scalar.value == 0x066B {
                out.append(".")
            } else {
                out.append(scalar)
            }
        }
        return String(out)
    }
}

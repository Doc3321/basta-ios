import EponaKit
import SwiftUI

/// Number, phone, code and other left-to-right fields on a right-to-left screen.
///
/// Founder report 2026-12-02 (the same one YallaJob had on 2026-11-16): in Hebrew, digits typed
/// into number fields did not appear. A UIKit text field told to lay out left to right
/// (`.environment(\.layoutDirection, .leftToRight)`) inside a right-to-left window was the
/// pattern on every such field. A text field never gets a layout direction other than its
/// screen's any more: it keeps the side it sat on through its text alignment, and digits and
/// Latin letters read left to right on their own.
enum FieldSide {
    /// The left edge in Hebrew and in English (phone numbers, codes, emails, English names).
    case left
    /// The right edge in Hebrew and in English (amounts at the end of a settings row).
    case right
}

private struct LTRFieldModifier: ViewModifier {
    let side: FieldSide
    @Environment(\.layoutDirection) private var direction

    func body(content: Content) -> some View {
        content.multilineTextAlignment(alignment)
    }

    private var alignment: TextAlignment {
        let rtl = direction == .rightToLeft
        switch side {
        case .left: return rtl ? .trailing : .leading
        case .right: return rtl ? .leading : .trailing
        }
    }
}

extension View {
    /// For a text field whose content reads left to right (digits, a phone number, a code, an
    /// email, an English name): pins the text to one side without changing the field's layout
    /// direction. Replaces `.environment(\.layoutDirection, .leftToRight)` on text fields.
    func ltrField(_ side: FieldSide = .left) -> some View {
        modifier(LTRFieldModifier(side: side))
    }
}

extension Binding where Value == String {
    /// For a number, phone or code field: what the field writes back is `NumberInput.typed`, so
    /// digits in any script show as ASCII and invisible direction marks never block the input.
    func numberInput() -> Binding<String> {
        Binding(
            get: { wrappedValue },
            set: { typed in
                let clean = NumberInput.typed(typed)
                if clean != wrappedValue { wrappedValue = clean }
            }
        )
    }
}

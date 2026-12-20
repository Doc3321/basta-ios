import SwiftUI

/// Digits, phones, codes, prices and emails are typed left to right even in the Hebrew app.
/// In a right-to-left field the bidi algorithm reorders what is being typed: "050-1234567"
/// shows as "1234567-050", "12.5" as ".12.5", "-5" as "5-", and the cursor jumps. The field's
/// own direction is forced to LTR while it stays aligned where the surrounding layout expects
/// it: `alignment` is meant in the outer (Hebrew or English) direction, so `.leading` sits on
/// the right in Hebrew, `.trailing` on the left, just like the field's neighbours.
private struct LTRInput: ViewModifier {
    let alignment: TextAlignment
    @Environment(\.layoutDirection) private var outer

    func body(content: Content) -> some View {
        content
            .multilineTextAlignment(resolved)
            .environment(\.layoutDirection, .leftToRight)
    }

    private var resolved: TextAlignment {
        guard outer == .rightToLeft else { return alignment }
        switch alignment {
        case .leading: return .trailing
        case .trailing: return .leading
        default: return alignment
        }
    }
}

extension View {
    /// A number, phone, code or email field: typed left to right, aligned like its neighbours.
    func ltrInput(_ alignment: TextAlignment = .leading) -> some View {
        modifier(LTRInput(alignment: alignment))
    }
}

import EponaKit
import SwiftUI

// Payment method marks (`components/payments/MethodMark.tsx` on the web): Bit and PayBox as
// their name written in their own colour (text only, never the companies' logo artwork), cash
// as a green banknote, a card neutral. Colours come from the `pay-*` tokens (gen-brand.py).

extension PayMethodKind {
    var fill: Color {
        switch self {
        case .bit: BrandColor.payBit
        case .paybox: BrandColor.payPaybox
        case .cash: BrandColor.payCash
        case .card: BrandColor.surfaceSunken
        }
    }

    var ink: Color {
        switch self {
        case .bit: BrandColor.payBitInk
        case .paybox: BrandColor.payPayboxInk
        case .cash: BrandColor.payCashInk
        case .card: BrandColor.ink
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .cash: "pay.cash"
        case .bit: "pay.bit"
        case .paybox: "pay.paybox"
        case .card: "pay.card"
        }
    }
}

/// A method's mark. `.chip` is the labelled pill (Bit/PayBox wordmark, cash/card icon + name);
/// `.icon` is the round mark beside a button's own label. Unknown methods show their name only.
struct PaymentMark: View {
    enum Style { case chip, icon }

    let method: String?
    var style: Style = .chip
    var compact = false
    /// The button beside it already says the name.
    var decorative = false

    var body: some View {
        if let kind = PayMethodKind(api: method) {
            mark(kind)
                .accessibilityHidden(decorative)
                .accessibilityLabel(Text(kind.title))
        } else if let method {
            Text(OpsCopy.method(method)).font(.caption.weight(.semibold)).foregroundStyle(BrandColor.inkMuted)
        }
    }

    @ViewBuilder private func mark(_ kind: PayMethodKind) -> some View {
        let height: CGFloat = compact ? 20 : 26
        switch style {
        case .icon:
            Image(systemName: kind.symbol)
                .font(.system(size: height * 0.5, weight: .semibold))
                .foregroundStyle(kind.ink)
                .frame(width: height, height: height)
                .background(kind.fill, in: .circle)
                .overlay { if kind == .card { Circle().stroke(BrandColor.lineStrong, lineWidth: 1) } }
        case .chip:
            HStack(spacing: 4) {
                if let word = kind.wordmark {
                    Text(verbatim: word)
                        .font(.system(size: compact ? 12 : 14, weight: .bold, design: .rounded))
                        .environment(\.layoutDirection, .leftToRight)
                } else {
                    Image(systemName: kind.symbol).font(.system(size: compact ? 11 : 13, weight: .semibold))
                    Text(kind.title).font(.system(size: compact ? 12 : 13, weight: .semibold))
                }
            }
            .lineLimit(1)
            .foregroundStyle(kind.ink)
            .padding(.horizontal, compact ? 6 : 8)
            .frame(minHeight: height)
            .background(kind.fill, in: .capsule)
            .overlay { if kind == .card { Capsule().stroke(BrandColor.lineStrong, lineWidth: 1) } }
        }
    }
}

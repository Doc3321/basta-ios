import EponaKit
import SwiftUI

// A little colour on the stand screens, with restraint: decorative accents are brand tokens only
// (meadow, info, and two even mixes of them with another token), shown as soft tints
// (`opacity(0.12)`–`0.16` backgrounds) with the full colour for icons. Green / orange / red stay
// reserved for stock status and exceptions (`StockStatus`, `Tone`); red is never decorative.
// Each token has its own dark value, so tints and icons stay readable in dark mode.

extension AccentHue {
    var color: Color {
        switch self {
        case .meadow: BrandColor.meadow
        case .sky: BrandColor.info
        case .teal: BrandColor.meadow.mix(with: BrandColor.info, by: 0.5)
        case .plum: BrandColor.info.mix(with: BrandColor.gallopInk, by: 0.4)
        }
    }

    /// The soft background of a chip or tile in this hue.
    var soft: Color { color.opacity(0.14) }
}

/// An SF Symbol in a small rounded square of its colour's tint ("icon chip").
struct AccentChip: View {
    let symbol: String
    var color: Color = BrandColor.meadow
    var size: CGFloat = 32

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.47, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.14), in: .rect(cornerRadius: size * 0.3))
            .accessibilityHidden(true)
    }
}

/// A list section header with an icon chip ("מלאי בדוכנים", "מוצרים").
struct ChipSectionHeader<Trailing: View>: View {
    let title: LocalizedStringKey
    let symbol: String
    var color: Color = BrandColor.meadow
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: Space.s2) {
            AccentChip(symbol: symbol, color: color, size: 24)
            Text(title)
            Spacer(minLength: Space.s2)
            trailing
        }
    }
}

extension ChipSectionHeader where Trailing == EmptyView {
    init(title: LocalizedStringKey, symbol: String, color: Color = BrandColor.meadow) {
        self.init(title: title, symbol: symbol, color: color) { EmptyView() }
    }
}

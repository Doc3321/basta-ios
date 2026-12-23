import EponaKit
import SwiftUI

// The stand screens' colour, the same as the web's (`.tint--<hue>` in `stand-screens.css`): five
// tints from the `tint-*` tokens, each a soft background with its own readable ink. Green / orange /
// red stay reserved for stock status and exceptions (`StockStatus`, `Tone`); red is never decorative.
// Each token has its own dark value.

extension AccentHue {
    /// Icons and text on the tint.
    var color: Color {
        switch self {
        case .meadow: BrandColor.tintMeadowInk
        case .sky: BrandColor.tintSkyInk
        case .sun: BrandColor.tintSunInk
        case .rose: BrandColor.tintRoseInk
        case .lilac: BrandColor.tintLilacInk
        }
    }

    /// The soft background of a chip or tile in this hue.
    var soft: Color {
        switch self {
        case .meadow: BrandColor.tintMeadow
        case .sky: BrandColor.tintSky
        case .sun: BrandColor.tintSun
        case .rose: BrandColor.tintRose
        case .lilac: BrandColor.tintLilac
        }
    }

    /// The background that goes with an ink: a hue's own tint, else the colour itself, thinned.
    static func background(for ink: Color) -> Color {
        allCases.first { $0.color == ink }?.soft ?? ink.opacity(0.14)
    }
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
            .background(AccentHue.background(for: color), in: .rect(cornerRadius: size * 0.3))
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

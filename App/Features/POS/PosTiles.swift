import EponaKit
import SwiftUI

// The till's tiles as the owner arranged them (`/v1/shop/menu`): sections with products and
// combinations, the owner's text and colour token on each, sold out shown but not sellable.
// Shared by the till and the menu editor's worker preview (read-only).

extension MenuColor {
    /// The brand token behind a tile colour (never a literal colour).
    var color: Color {
        switch self {
        case .meadow: BrandColor.meadow
        case .gallop: BrandColor.gallop
        case .hay: BrandColor.warning
        case .info: BrandColor.info
        case .success: BrandColor.success
        case .warning: BrandColor.warning
        case .danger: BrandColor.danger
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .meadow: "menu.color.meadow"
        case .gallop: "menu.color.gallop"
        case .hay: "menu.color.hay"
        case .info: "menu.color.info"
        case .success: "menu.color.success"
        case .warning: "menu.color.warning"
        case .danger: "menu.color.danger"
        }
    }
}

/// The section chips over the grid ("All" first).
struct TileSectionChips: View {
    @Environment(Theme.self) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let sections: [PosTileSection]
    @Binding var selected: String?

    var body: some View {
        if sections.count > 1 {
            ScrollView(.horizontal, showsIndicators: false) {
                GlassEffectContainer(spacing: Space.s2) {
                    HStack(spacing: Space.s2) {
                        chip(nil, Text("pos.all"))
                        ForEach(sections) { s in chip(s.id, TileSectionTitle(section: s).text) }
                    }
                    .padding(.vertical, Space.s1)
                }
            }
        }
    }

    private func chip(_ id: String?, _ title: Text) -> some View {
        let on = selected == id
        return Button {
            withAnimation(Motion.spring(reduceMotion)) { selected = id }
        } label: {
            title
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, Space.s4)
                .padding(.vertical, Space.s2)
        }
        .buttonStyle(.plain)
        .glassEffect(on ? .regular.tint(theme.accent.opacity(0.4)).interactive() : .regular.interactive(), in: .capsule)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A group's heading: the owner's section name, "Combos" for unplaced combinations, the
/// category, or "Other".
struct TileSectionTitle: View {
    let section: PosTileSection

    var text: Text {
        switch section.kind {
        case .combos: Text("menu.combos")
        case .loose: Text("menu.other")
        case .section, .category: Text(verbatim: section.name)
        }
    }

    var body: some View { text }
}

/// Every group with its tiles. `tap` nil: read-only (the worker preview).
struct PosTileGrid: View {
    let sections: [PosTileSection]
    var inCart: (PosTile) -> Int = { _ in 0 }
    var tap: ((PosTile) -> Void)?

    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: Space.s3)]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            ForEach(sections) { section in
                VStack(alignment: .leading, spacing: Space.s2) {
                    if sections.count > 1 {
                        HStack(spacing: Space.s2) {
                            if let color = MenuColor(token: section.color) {
                                Circle().fill(color.color).frame(width: 10, height: 10).accessibilityHidden(true)
                            }
                            TileSectionTitle(section: section)
                                .font(.headline)
                                .foregroundStyle(BrandColor.ink)
                        }
                    }
                    GlassEffectContainer(spacing: Space.s3) {
                        LazyVGrid(columns: columns, spacing: Space.s3) {
                            ForEach(section.tiles) { tile in
                                switch tile {
                                case .product(let item):
                                    ProductTile(item: item, inCart: inCart(tile), readOnly: tap == nil) { tap?(tile) }
                                case .combo(let combo):
                                    ComboTile(combo: combo, inCart: inCart(tile), readOnly: tap == nil) { tap?(tile) }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

/// A combination's button: name, the owner's price against the products separately, what's
/// inside, how many the stock still makes.
struct ComboTile: View {
    @Environment(\.fmt) private var fmt
    let combo: PosCatalogCombo
    let inCart: Int
    var readOnly = false
    let action: () -> Void

    var body: some View {
        let soldOut = (combo.remaining ?? 1) <= 0
        Button(action: action) {
            VStack(alignment: .leading, spacing: Space.s2) {
                HStack(alignment: .top) {
                    Label {
                        Text(combo.name(locale: AppLocale.current.rawValue))
                            .font(.title3.weight(.semibold))
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                    } icon: {
                        Image(systemName: "square.stack.3d.up.fill").font(.caption)
                    }
                    .foregroundStyle(BrandColor.ink)
                    Spacer(minLength: 0)
                    if inCart > 0 { CartBadge(count: inCart) }
                }
                if let label = combo.tileLabel(locale: AppLocale.current.rawValue) {
                    Text(label).font(.caption).foregroundStyle(BrandColor.inkMuted).lineLimit(2)
                }
                Spacer(minLength: 0)
                HStack(alignment: .firstTextBaseline) {
                    Text(fmt.money(combo.priceAgorot)).font(.headline).monospacedDigit().foregroundStyle(BrandColor.ink)
                    if combo.listTotalAgorot > combo.priceAgorot {
                        Text(fmt.money(combo.listTotalAgorot)).font(.caption).strikethrough().foregroundStyle(BrandColor.inkMuted)
                    }
                    Spacer()
                    if soldOut {
                        Text("menu.soldOut").font(.caption.weight(.bold)).foregroundStyle(BrandColor.danger)
                    } else if let left = combo.remaining {
                        Text("pos.left \(left)").font(.caption.weight(.semibold)).foregroundStyle(BrandColor.inkMuted)
                    }
                }
            }
            .padding(Space.s4)
            .frame(minHeight: 112)
            .overlay(alignment: .leading) { TileColorBar(token: combo.color) }
            .contentShape(.rect(cornerRadius: 24))
        }
        // A content tile on a solid surface (glass stays on the till's bars and payment buttons).
        .buttonStyle(TileButtonStyle(cornerRadius: 24, tint: BrandColor.gallop.opacity(0.08)))
        .disabled(readOnly || soldOut)
        .opacity(soldOut ? 0.55 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("menu.comboTile \(combo.name(locale: AppLocale.current.rawValue))"))
    }
}

/// The owner's colour token as a slim bar on the tile's leading edge (RTL-aware).
struct TileColorBar: View {
    let token: String?

    var body: some View {
        if let color = MenuColor(token: token) {
            Capsule().fill(color.color).frame(width: 5).padding(.vertical, Space.s3).padding(.leading, 6).accessibilityHidden(true)
        }
    }
}

struct CartBadge: View {
    let count: Int

    var body: some View {
        Text(String(count))
            .font(.caption.weight(.bold))
            .monospacedDigit()
            .foregroundStyle(BrandColor.onMeadow)
            .frame(minWidth: 24, minHeight: 24)
            .background(BrandColor.meadow, in: .circle)
            .transition(.scale.combined(with: .opacity))
    }
}

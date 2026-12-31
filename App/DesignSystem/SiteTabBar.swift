import SwiftUI
import UIKit

/// The website's bottom bar (`StandTabBar.tsx`, `.sn-bar`): equal columns on a white bar with a
/// line above, the current tab in a soft green block, the sale raised in the middle. It stands
/// under the system `TabView` (whose own bar is hidden), so every tab keeps its state.
struct SiteTabBar<Tab: Hashable>: View {
    struct Item: Identifiable {
        let tab: Tab
        let key: String
        let title: LocalizedStringKey
        let symbol: String
        var raised = false
        var badge = 0
        var id: Tab { tab }
    }

    let items: [Item]
    @Binding var selection: Tab
    /// The current tab tapped again: back to its first screen.
    var again: (Tab) -> Void = { _ in }

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(items) { item in
                Button {
                    if selection == item.tab { again(item.tab) } else { selection = item.tab }
                } label: { cell(item) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("tab.\(item.key)")
                    .accessibilityLabel(Text(item.title))
                    .accessibilityValue(item.badge > 0 ? Text(verbatim: String(item.badge)) : Text(verbatim: ""))
                    .accessibilityAddTraits(selection == item.tab ? [.isSelected] : [])
            }
        }
        .padding(.horizontal, Space.s2)
        .frame(minHeight: 64)
        .background(alignment: .top) {
            BrandColor.surfaceRaised
                .shadow(color: BrandColor.ink.opacity(0.06), radius: 9, y: -6)
                .overlay(alignment: .top) { BrandColor.line.frame(height: 1) }
                .ignoresSafeArea(edges: .bottom)
        }
        // Five names in a row: they grow a little with the text size, never into each other.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tabs")
    }

    @ViewBuilder private func cell(_ item: Item) -> some View {
        let on = selection == item.tab
        VStack(spacing: 2) {
            if item.raised {
                BrandIcon(item.symbol)
                    .font(.sansBold(24))
                    .foregroundStyle(BrandColor.onMeadow)
                    .frame(width: 56, height: 56)
                    .background(on ? BrandColor.meadowStrong : BrandColor.meadow, in: .circle)
                    .background(Circle().fill(BrandColor.surfaceRaised).padding(-4))
                    .shadow(color: BrandColor.meadow.opacity(0.35), radius: 7, y: 6)
                    .padding(.top, -22)
            } else {
                BrandIcon(item.symbol)
                    .font(.sans(21))
                    .frame(width: 56, height: 32)
                    .overlay(alignment: .topTrailing) {
                        if item.badge > 0 { CountBadge(count: item.badge).offset(x: -4, y: -4) }
                    }
            }
            Text(item.title)
                .font(on ? .sansBold(13, relativeTo: .caption) : .sansSemibold(13, relativeTo: .caption))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(on ? BrandColor.tintMeadowInk : item.raised ? BrandColor.ink : BrandColor.inkMuted)
        .padding(.vertical, item.raised ? 6 : 2)
        .frame(maxWidth: .infinity, minHeight: 56)
        .background {
            if on, !item.raised { RoundedRectangle(cornerRadius: Radius.lg).fill(BrandColor.tintMeadow) }
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 4)
        .contentShape(.rect)
    }
}

/// The site's orange count (bell, requests).
struct CountBadge: View {
    let count: Int

    var body: some View {
        Text(verbatim: count > 99 ? "99+" : String(count))
            .font(.custom("Assistant-Bold", fixedSize: 12))
            .monospacedDigit()
            .foregroundStyle(BrandColor.onGallop)
            .padding(.horizontal, 5)
            .frame(minWidth: 20, minHeight: 20)
            .background(BrandColor.gallop, in: .capsule)
            .overlay(Capsule().strokeBorder(BrandColor.surfaceRaised, lineWidth: 2).padding(-2))
            .fixedSize()
            .accessibilityHidden(true)
    }
}

extension View {
    /// The site's bar under the tabs. It steps aside while the keyboard is up.
    func siteTabBar<Tab: Hashable>(_ bar: SiteTabBar<Tab>) -> some View { modifier(SiteTabBarHost(bar: bar)) }
}

private struct SiteTabBarHost<Tab: Hashable>: ViewModifier {
    let bar: SiteTabBar<Tab>
    @State private var typing = false

    func body(content: Content) -> some View {
        VStack(spacing: 0) {
            content
            if !typing { bar.zIndex(1) }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in typing = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in typing = false }
    }
}

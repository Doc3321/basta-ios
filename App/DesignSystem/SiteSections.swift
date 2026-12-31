import SwiftUI

extension ContainerValues {
    /// A row that stands on the page itself, outside a card (a notice, a button row).
    @Entry var sitePlain = false
    /// A row that is its own sunken box (`.pf-product`): no line between it and the next.
    @Entry var siteBox = false
}

extension View {
    func sitePlain() -> some View { containerValue(\.sitePlain, true) }

    /// `.pf-product`: a sunken box inside a card.
    func siteBox() -> some View {
        padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(BrandColor.surfaceSunken, in: .rect(cornerRadius: Radius.md))
            .containerValue(\.siteBox, true)
    }
}

/// Ordinary `Section`s laid out as the website's cards: the header is the card's title, rows are
/// parted by hairlines, the footer is its muted line. Goes inside a `SitePage`, where a `List`
/// would draw iOS's own groups. Everything is built at once: for short screens, not long lists.
struct SiteSections<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        Group(sections: content) { sections in
            ForEach(sections) { section in
                let plain = section.content.filter(\.containerValues.sitePlain)
                let rows = section.content.filter { !$0.containerValues.sitePlain }
                ForEach(plain) { $0.frame(maxWidth: .infinity, alignment: .leading) }
                if !rows.isEmpty || !section.header.isEmpty {
                    VStack(alignment: .leading, spacing: Space.s3) {
                        ForEach(section.header) { header in
                            header.font(.display(18, relativeTo: .headline)).foregroundStyle(BrandColor.ink)
                                .textCase(nil)
                                .accessibilityAddTraits(.isHeader)
                        }
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                            if index > 0, !row.containerValues.siteBox {
                                BrandColor.line.frame(height: 1)
                            }
                            row.frame(maxWidth: .infinity, alignment: .leading)
                        }
                        ForEach(section.footer) { footer in
                            footer.font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
                        }
                    }
                    .brandSection()
                } else {
                    ForEach(section.footer) { footer in
                        footer.font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
                    }
                }
            }
        }
        .labeledContentStyle(SiteLine())
        .font(.sans(16))
    }
}

/// The rows of a list with no small limit (a month of shifts), as one row of a card: only those on
/// screen are laid out. `SiteSections` alone builds every row at once, and hundreds of them freeze
/// the screen.
struct SiteLazyRows<Item: Identifiable, Row: View>: View {
    let items: [Item]
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        LazyVStack(alignment: .leading, spacing: Space.s3) {
            ForEach(items) { item in
                VStack(alignment: .leading, spacing: Space.s3) {
                    if item.id != items.first?.id { BrandColor.line.frame(height: 1) }
                    row(item).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

/// A row that opens something: its words in ink, a chevron at the end, the whole line a target.
struct SiteRowStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Space.s3) {
            configuration.label.foregroundStyle(configuration.role == .destructive ? BrandColor.danger : BrandColor.ink)
            Spacer(minLength: 0)
            Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(BrandColor.inkMuted)
        }
        .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
        .multilineTextAlignment(.leading)
        .contentShape(.rect)
        .opacity(!enabled ? 0.5 : configuration.isPressed ? 0.6 : 1)
    }
}

/// `.pf-step`: a label and its value at the two ends of the line.
/// Switches and steppers are drawn with it too, and have no baseline: centred.
struct SiteLine: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Space.s3) {
            configuration.label.foregroundStyle(BrandColor.ink)
            Spacer(minLength: 0)
            configuration.content.multilineTextAlignment(.trailing)
        }
    }
}

/// The site's text field: its label over the box.
struct SiteField: View {
    let label: LocalizedStringKey
    @Binding var text: String
    var prompt: Text? = nil
    var decimal = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            Text(label).font(.sansSemibold(14, relativeTo: .footnote)).foregroundStyle(BrandColor.ink)
                .accessibilityHidden(true)
            if decimal {
                TextField(text: $text, prompt: prompt) { Text(label) }
                    .keyboardType(.decimalPad).ltrInput(.leading).monospacedDigit().fieldStyle()
            } else {
                TextField(text: $text, prompt: prompt) { Text(label) }.fieldStyle()
            }
        }
    }
}

/// `.ep-chip`: filter pills that wrap, the chosen one ticked and tinted, with its count.
struct SiteChips<Value: Hashable>: View {
    let label: LocalizedStringKey
    @Binding var value: Value
    let options: [(value: Value, title: Text, count: Int?)]

    var body: some View {
        WrapRow(spacing: Space.s2) {
            ForEach(options, id: \.value) { option in
                let on = option.value == value
                Button { value = option.value } label: {
                    HStack(spacing: Space.s1) {
                        if on { BrandIcon("checkmark").font(.sans(14, relativeTo: .footnote)) }
                        option.title.lineLimit(1)
                        if let n = option.count {
                            Text(verbatim: String(n)).font(.sansSemibold(12, relativeTo: .caption)).monospacedDigit()
                                .foregroundStyle(on ? BrandColor.onMeadow : BrandColor.inkMuted)
                                .padding(.horizontal, 5)
                                .frame(minWidth: 22, minHeight: 22)
                                .background(on ? BrandColor.meadow : BrandColor.surfaceSunken, in: .capsule)
                        }
                    }
                    .font(.sansSemibold(14, relativeTo: .footnote))
                    .foregroundStyle(on ? BrandColor.meadowStrong : BrandColor.ink)
                    .padding(.horizontal, Space.s3)
                    .frame(minHeight: 44)
                    .background(on ? BrandColor.meadowSoft : BrandColor.surfaceRaised, in: .capsule)
                    .overlay(Capsule().strokeBorder(on ? BrandColor.meadow : BrandColor.lineStrong, lineWidth: 1))
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(label))
    }
}

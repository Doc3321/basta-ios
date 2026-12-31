import EponaKit
import SwiftUI

/// A pushed screen as the website's page: the title in the page (Fredoka), its one line under it,
/// then cards on the warm ground. The bar keeps only the way back and the screen's buttons.
struct SitePage<Content: View>: View {
    let title: Text
    var subtitle: LocalizedStringKey? = nil
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s4) {
                VStack(alignment: .leading, spacing: Space.s1) {
                    title.font(.display(28, relativeTo: .title)).foregroundStyle(BrandColor.ink)
                        .accessibilityAddTraits(.isHeader)
                    if let subtitle {
                        Text(subtitle).font(.sans(15, relativeTo: .subheadline)).foregroundStyle(BrandColor.inkMuted)
                    }
                }
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Space.s4)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Backdrop())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(removing: .title)
    }
}

extension View {
    /// The site's cream ground under a `List` or `Form`, in place of iOS's grey one.
    func siteGround() -> some View { scrollContentBackground(.hidden).background(Backdrop()) }

    /// `.de-warn`: a line washed in its tone.
    func toneWash(_ tone: Tone) -> some View {
        padding(.horizontal, Space.s3)
            .padding(.vertical, Space.s2)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .background(tone.color.opacity(0.1), in: .rect(cornerRadius: Radius.md))
    }

    /// `.de-emp`: a box with its tone along the leading edge.
    func toneEdge(_ tone: Tone, ground: Color = BrandColor.surface) -> some View {
        padding(Space.s3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ground)
            .overlay(alignment: .leading) { tone.color.frame(width: 4) }
            .clipShape(.rect(cornerRadius: Radius.md))
            .overlay(RoundedRectangle(cornerRadius: Radius.md).strokeBorder(BrandColor.line, lineWidth: 1))
    }
}

/// The site's select: its label, then the choice in a field that opens the list.
struct SiteSelect: View {
    let label: LocalizedStringKey
    let placeholder: LocalizedStringKey
    @Binding var value: UUID?
    let options: [(id: UUID, name: String)]
    /// "כל הדוכנים": the choice of nothing, when that is a choice.
    var none: LocalizedStringKey? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            Text(label).font(.sansSemibold(14, relativeTo: .footnote)).foregroundStyle(BrandColor.ink)
                .accessibilityHidden(true)
            Menu {
                Picker(selection: $value) {
                    if let none { Text(none).tag(UUID?.none) }
                    ForEach(options, id: \.id) { Text(verbatim: $0.name).tag(UUID?.some($0.id)) }
                } label: { Text(label) }
            } label: {
                HStack(spacing: Space.s2) {
                    if let name = options.first(where: { $0.id == value })?.name {
                        Text(verbatim: name).foregroundStyle(BrandColor.ink)
                    } else {
                        Text(placeholder).foregroundStyle(none == nil ? BrandColor.inkMuted : BrandColor.ink)
                    }
                    Spacer(minLength: 0)
                    BrandIcon("chevron.down").foregroundStyle(BrandColor.inkMuted)
                }
                .font(.sans(16))
                .multilineTextAlignment(.leading)
                .fieldStyle()
                .contentShape(.rect)
            }
            .accessibilityLabel(Text(label))
            .accessibilityValue(options.first { $0.id == value }.map { Text(verbatim: $0.name) } ?? Text(placeholder))
        }
    }
}

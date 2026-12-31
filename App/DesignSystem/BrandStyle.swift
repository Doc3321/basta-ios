import SwiftUI
import UIKit

// The website's look (`packages/ui`, docs/BRAND_GUIDE.md) for the app: its two typefaces, its
// buttons, its icons and its floating surfaces. The app must look like the site on a phone, so
// sizes and weights here are the site's own numbers.

// MARK: type

/// Fredoka for titles and the big numbers, Assistant for everything else (OFL, bundled). These
/// members have the names of the system's text styles on purpose: `.font(.headline)` anywhere in
/// the app is the brand's. All of them follow Dynamic Type.
extension Font {
    static func sans(_ size: CGFloat, relativeTo style: TextStyle = .body) -> Font {
        .custom("Assistant-Regular", size: size, relativeTo: style)
    }

    static func sansBold(_ size: CGFloat, relativeTo style: TextStyle = .body) -> Font {
        .custom("Assistant-Bold", size: size, relativeTo: style)
    }

    static func sansSemibold(_ size: CGFloat, relativeTo style: TextStyle = .body) -> Font {
        .custom("Assistant-SemiBold", size: size, relativeTo: style)
    }

    static func display(_ size: CGFloat, relativeTo style: TextStyle = .title) -> Font {
        .custom("Fredoka-SemiBold", size: size, relativeTo: style)
    }

    static var largeTitle: Font { display(28, relativeTo: .largeTitle) }
    static var title: Font { display(26, relativeTo: .title) }
    static var title2: Font { display(22, relativeTo: .title2) }
    static var title3: Font { display(18, relativeTo: .title3) }
    static var headline: Font { sansBold(16, relativeTo: .headline) }
    static var body: Font { sans(16, relativeTo: .body) }
    static var callout: Font { sans(16, relativeTo: .callout) }
    static var subheadline: Font { sans(15, relativeTo: .subheadline) }
    static var footnote: Font { sans(14, relativeTo: .footnote) }
    static var caption: Font { sans(13, relativeTo: .caption) }
    static var caption2: Font { sans(12, relativeTo: .caption2) }
}

enum BrandType {
    /// Navigation bar titles are UIKit's: give them the brand's typeface once, at launch.
    @MainActor
    static func install() {
        let ink = UIColor(BrandColor.ink)
        func font(_ name: String, _ size: CGFloat, _ style: UIFont.TextStyle) -> UIFont {
            let base = UIFont(name: name, size: size) ?? .systemFont(ofSize: size, weight: .semibold)
            return UIFontMetrics(forTextStyle: style).scaledFont(for: base, maximumPointSize: size * 1.6)
        }
        let bar = UINavigationBar.appearance()
        bar.largeTitleTextAttributes = [.font: font("Fredoka-SemiBold", 28, .largeTitle), .foregroundColor: ink]
        bar.titleTextAttributes = [.font: font("Fredoka-SemiBold", 18, .headline), .foregroundColor: ink]
    }
}

// MARK: icons

/// An icon by its SF Symbol name, drawn as the website's (Lucide) when there is one. It takes
/// the size of the text around it, like a symbol.
struct BrandIcon: View {
    let symbol: String

    init(_ symbol: String) { self.symbol = symbol }

    var body: some View {
        // The site draws lines only: a filled symbol is its outline.
        if let name = BrandIconMap.lucide[symbol]
            ?? (symbol.hasSuffix(".fill") ? BrandIconMap.lucide[String(symbol.dropLast(5))] : nil) {
            Image(systemName: "square")
                .hidden()
                .overlay {
                    Image("Lucide/\(name)")
                        .resizable()
                        .renderingMode(.template)
                        .scaledToFit()
                        .scaleEffect(1.12)
                }
        } else {
            Image(systemName: symbol)
        }
    }
}

extension Label where Title == Text, Icon == BrandIcon {
    init(_ key: LocalizedStringKey, icon: String) {
        self.init { Text(key) } icon: { BrandIcon(icon) }
    }

    init(resource: LocalizedStringResource, icon: String) {
        self.init { Text(resource) } icon: { BrandIcon(icon) }
    }

    init(verbatim: String, icon: String) {
        self.init { Text(verbatim: verbatim) } icon: { BrandIcon(icon) }
    }
}

// MARK: buttons

/// The site's `.ep-btn`: 12-point corners, 44 points high, semibold 15. `primary` is the brand
/// green (or the view's tint), `secondary` white with a line, `ghost` the green text alone.
struct BrandButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, ghost, energy }
    var kind: Kind

    func makeBody(configuration: Configuration) -> some View {
        BrandButtonBody(configuration: configuration, kind: kind)
    }

    private struct BrandButtonBody: View {
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.controlSize) private var controlSize
        @Environment(Theme.self) private var theme: Theme?
        let configuration: ButtonStyleConfiguration
        let kind: Kind

        private var small: Bool { controlSize == .small || controlSize == .mini }
        private var destructive: Bool { configuration.role == .destructive }

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: small ? Radius.sm : Radius.md)
            configuration.label
                .font(small ? .sansSemibold(13, relativeTo: .footnote) : .sansSemibold(15, relativeTo: .subheadline))
                .padding(.horizontal, small ? Space.s3 : Space.s4)
                .padding(.vertical, 2)
                .frame(minHeight: small ? 36 : 44)
                .foregroundStyle(ink)
                .background { ground(shape) }
                .overlay {
                    if kind == .secondary { shape.strokeBorder(destructive ? BrandColor.danger.opacity(0.6) : BrandColor.lineStrong, lineWidth: 1) }
                }
                .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
                // A small button still answers a full-size finger.
                .contentShape(.interaction, small ? Rectangle().inset(by: -4) : Rectangle().inset(by: 0))
        }

        private var ink: AnyShapeStyle {
            switch kind {
            case .primary: AnyShapeStyle(theme?.onAccent ?? BrandColor.onMeadow)
            case .energy: AnyShapeStyle(BrandColor.onGallop)
            case .secondary: AnyShapeStyle(destructive ? BrandColor.danger : BrandColor.ink)
            case .ghost: destructive ? AnyShapeStyle(BrandColor.danger) : AnyShapeStyle(.tint)
            }
        }

        @ViewBuilder private func ground(_ shape: RoundedRectangle) -> some View {
            switch kind {
            case .primary:
                if destructive { shape.fill(BrandColor.danger) } else { shape.fill(.tint) }
            case .energy: shape.fill(BrandColor.gallop)
            case .secondary: shape.fill(BrandColor.surfaceRaised)
            case .ghost: shape.fill(configuration.isPressed ? BrandColor.meadowSoft : .clear)
            }
        }
    }
}

extension ButtonStyle where Self == BrandButtonStyle {
    static var brandPrimary: BrandButtonStyle { BrandButtonStyle(kind: .primary) }
    static var brandSecondary: BrandButtonStyle { BrandButtonStyle(kind: .secondary) }
    static var brandGhost: BrandButtonStyle { BrandButtonStyle(kind: .ghost) }
}

/// The site's round icon button (sort, search, the bell on the home): 48 points, white, a line.
struct BrandRoundButtonStyle: ButtonStyle {
    var size: CGFloat = 48
    /// Pressed in (a sort or a search that is on).
    var on = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(on ? BrandColor.meadowStrong : BrandColor.ink)
            .frame(minWidth: size, minHeight: size)
            .background(on ? BrandColor.meadowSoft : BrandColor.surfaceRaised, in: .circle)
            .overlay(Circle().strokeBorder(on ? BrandColor.meadow : BrandColor.line, lineWidth: 1))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(.circle)
    }
}

extension ButtonStyle where Self == BrandRoundButtonStyle {
    static var brandRound: BrandRoundButtonStyle { BrandRoundButtonStyle() }
}

// MARK: chips and floating surfaces

/// What a chip or a floating panel is made of: the site's raised surface with a line, washed with
/// a colour when it is on.
struct BrandFill {
    var tint: Color?
    static let regular = BrandFill()
    func tint(_ color: Color?) -> BrandFill { BrandFill(tint: color) }
    func interactive(_ on: Bool = true) -> BrandFill { self }
}

extension View {
    func brandSurface<S: InsettableShape>(_ fill: BrandFill, in shape: S) -> some View {
        background {
            shape.fill(BrandColor.surfaceRaised)
            if let tint = fill.tint { shape.fill(tint) }
            shape.strokeBorder(BrandColor.line, lineWidth: 1)
        }
        .contentShape(shape)
    }
}

// MARK: a word of explanation

/// The site's (i): what a number counts, in a small bubble.
struct InfoTip: View {
    let text: LocalizedStringResource
    @State private var open = false

    init(_ text: LocalizedStringResource) { self.text = text }

    var body: some View {
        Button { open = true } label: {
            BrandIcon("info.circle")
                .font(.sans(14))
                .foregroundStyle(BrandColor.inkMuted)
                .frame(width: 24, height: 24)
                .contentShape(Rectangle().inset(by: -10))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("info.what"))
        .popover(isPresented: $open) {
            Text(text)
                .font(.subheadline)
                .foregroundStyle(BrandColor.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(Space.s4)
                .frame(width: 280, alignment: .leading)
                .presentationCompactAdaptation(.popover)
        }
    }
}

// MARK: sections

extension View {
    /// The site's `.cc-sec`: a white card with a line round a section and its title.
    func brandSection() -> some View {
        padding(Space.s4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
            .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
    }
}

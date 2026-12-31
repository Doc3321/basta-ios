import EponaKit
import SwiftUI

// The pieces of the stand control center, each the twin of a class on the website's home
// (`apps/web/src/app/stand-screens.css`): same sizes, tints, order of the lines and words.

extension Fmt {
    /// A whole number with its separators ("1,079").
    func count(_ n: Int) -> String { number(Double(n)) }
    /// Money on the home is in whole shekels.
    func whole(_ agorot: Int) -> String { money(ControlMoney.whole(agorot)) }
    /// "+12" / "−3".
    func signedCount(_ n: Int) -> String { Bidi.ltr(NumberText.signed(Double(n), locale: locale, maxFraction: 0)) }

    /// "יום חמישי, 31 בדצמבר" / "Thursday, December 31" (the site's `weekday` date).
    func weekdayDate(_ day: LocalDate) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: locale == .en ? "en_US" : "he_IL")
        f.timeZone = JerusalemTime.zone
        f.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        return f.string(from: JerusalemTime.start(of: day).addingTimeInterval(12 * 3600))
    }
}

/// `.cc-sec`: a white card with its title, an optional (i) and something at the far end.
struct HomeSection<Trailing: View, Content: View>: View {
    let title: LocalizedStringKey
    var info: LocalizedStringResource?
    var live = false
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            HStack(spacing: Space.s1) {
                if live {
                    Circle().fill(BrandColor.success)
                        .frame(width: 8, height: 8)
                        .background(Circle().fill(BrandColor.success.opacity(0.2)).padding(-3))
                        .padding(.horizontal, 3)
                        .padding(.trailing, Space.s1)
                        .accessibilityHidden(true)
                }
                Text(title).sectionTitle().accessibilityAddTraits(.isHeader)
                if let info { InfoTip(info) }
                Spacer(minLength: Space.s2)
                trailing
            }
            content
        }
        .brandSection()
    }
}

extension HomeSection where Trailing == EmptyView {
    init(title: LocalizedStringKey, info: LocalizedStringResource? = nil, live: Bool = false,
         @ViewBuilder content: () -> Content) {
        self.init(title: title, info: info, live: live, trailing: { EmptyView() }, content: content)
    }
}

/// `.cc-tile2--tinted`: the icon chip with the label beside it, the number, a muted line.
struct HomeTile: View {
    let hue: AccentHue
    let symbol: String
    let label: Text
    var info: LocalizedStringResource?
    let value: String
    var sub: Text?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            HStack(alignment: .top, spacing: Space.s2) {
                AccentChip(symbol: symbol, color: hue.color, size: 32)
                label
                    .font(.sansSemibold(14, relativeTo: .footnote))
                    .foregroundStyle(BrandColor.inkMuted)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
                if let info { InfoTip(info).padding(.top, 3) }
                Spacer(minLength: 0)
            }
            Spacer(minLength: 0)
            Text(verbatim: value)
                .font(.sansBold(26, relativeTo: .title2))
                .monospacedDigit()
                .foregroundStyle(BrandColor.ink)
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.55)
            if let sub {
                sub
                    .font(.sans(13, relativeTo: .caption))
                    .foregroundStyle(BrandColor.inkMuted)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Space.s3)
        .frame(maxWidth: .infinity, minHeight: 112, maxHeight: .infinity, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: Radius.lg).fill(BrandColor.surfaceRaised)
            RoundedRectangle(cornerRadius: Radius.lg).fill(hue.soft.opacity(0.45))
        }
        .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(hue.color.opacity(0.16), lineWidth: 1))
        .contentShape(.rect(cornerRadius: Radius.lg))
        .accessibilityElement(children: info == nil ? .combine : .contain)
    }
}

/// Two tiles side by side, the same height; one under the other at the accessibility text sizes.
struct HomePair<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ViewBuilder var content: Content

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Space.s3)) : AnyLayout(HStackLayout(spacing: Space.s3))
        layout { content }.fixedSize(horizontal: false, vertical: true)
    }
}

/// `.cc-method`: the method's badge (with its name for Bit and PayBox), the confirmed money, and
/// what still waits for its photo to be checked.
struct HomeMethodCard: View {
    @Environment(\.fmt) private var fmt
    let method: String
    let amount: Int
    let held: Int

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.s1) { badge }
                VStack(alignment: .leading, spacing: 2) { badge }
            }
            Spacer(minLength: 0)
            Text(verbatim: fmt.whole(amount))
                .font(.sansBold(20, relativeTo: .title3))
                .monospacedDigit()
                .foregroundStyle(BrandColor.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if held > 0 {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    BrandIcon("clock").font(.sans(11)).foregroundStyle(BrandColor.warning)
                    Text("home.methodHeld \(fmt.whole(held))")
                        .foregroundStyle(BrandColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.sansSemibold(12, relativeTo: .caption2))
            }
        }
        .padding(Space.s3)
        .frame(maxWidth: .infinity, minHeight: 84, maxHeight: .infinity, alignment: .topLeading)
        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var badge: some View {
        PaymentMark(method: method, compact: true)
        if let kind = PayMethodKind(api: method), kind.wordmark != nil {
            Text(kind.title)
                .font(.sansSemibold(13, relativeTo: .caption))
                .foregroundStyle(BrandColor.ink)
                .lineLimit(1)
                .accessibilityHidden(true)
        }
    }
}

/// `.cc-lead`: the leading stand on the sun tint, or "עוד אין מכירות".
struct HomeLeadCard: View {
    @Environment(\.fmt) private var fmt
    let top: TopStandOut?
    let unit: String

    var body: some View {
        HStack(spacing: Space.s3) {
            BrandIcon("trophy")
                .font(.sans(20))
                .foregroundStyle(BrandColor.tintSunInk)
                .frame(width: 48, height: 48)
                .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
                .shadow(color: .black.opacity(0.06), radius: 3, y: 1)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text("home.leading")
                    .font(.sansSemibold(13, relativeTo: .caption)).foregroundStyle(BrandColor.inkMuted)
                if let top {
                    Text(verbatim: top.name)
                        .font(.sansBold(20, relativeTo: .title3)).foregroundStyle(BrandColor.ink).lineLimit(1)
                    Text("home.leadingSub \(fmt.count(top.unitsSold ?? 0)) \(unit) \(fmt.whole(top.salesAgorot))")
                        .font(.sans(14, relativeTo: .footnote)).monospacedDigit().foregroundStyle(BrandColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("home.topNone").font(.sans(14, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Space.s4)
        .padding(.vertical, Space.s3)
        .frame(maxWidth: .infinity, minHeight: 88, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: Radius.lg).fill(BrandColor.surfaceRaised)
            RoundedRectangle(cornerRadius: Radius.lg).fill(LinearGradient(
                colors: [BrandColor.tintSun.opacity(0.7), BrandColor.tintSun.opacity(0)],
                startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.tintSunInk.opacity(0.18), lineWidth: 1))
        .contentShape(.rect(cornerRadius: Radius.lg))
        .accessibilityElement(children: .combine)
    }
}

/// `.cc-lstand`: one stand in "מצב הדוכנים בלייב". The edge in the stock colour, an urgent stand
/// washed red, who works there, the day's four figures and what runs out first.
struct LiveStandCard: View {
    @Environment(\.fmt) private var fmt
    @Environment(\.dynamicTypeSize) private var typeSize
    let stand: ControlStandOut

    private var edge: Color {
        switch stand.status {
        case .good: BrandColor.success
        case .low: BrandColor.warning
        case .urgent: BrandColor.danger
        case .notHanded, .unknown: BrandColor.lineStrong
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.md)
        VStack(alignment: .leading, spacing: Space.s1) {
            HStack(spacing: Space.s2) {
                Text(verbatim: stand.name)
                    .font(.sansBold(16)).foregroundStyle(BrandColor.ink).lineLimit(1)
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Circle().fill(stand.status.color).frame(width: 10, height: 10)
                    Text(stand.status.label)
                }
                .font(.sansSemibold(13, relativeTo: .caption))
                .foregroundStyle(BrandColor.ink)
                .fixedSize()
            }
            Group {
                if stand.workers.isEmpty { Text("control.nobody") } else { Text(verbatim: stand.workers.joined(separator: ", ")) }
            }
            .font(.sans(13, relativeTo: .caption)).foregroundStyle(BrandColor.inkMuted).lineLimit(1)
            figures.padding(.top, Space.s1)
            if let soon = stand.soonest {
                HStack(spacing: Space.s1) {
                    Text(verbatim: soon.name(locale: AppLocale.current.rawValue))
                        .foregroundStyle(BrandColor.ink).lineLimit(1)
                    EtaLabel(minutes: soon.etaMin, at: soon.etaAt, confidence: soon.confidence)
                        .layoutPriority(1)
                }
                .font(.sans(13, relativeTo: .caption))
            }
        }
        .padding(Space.s3)
        .padding(.leading, 3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            shape.fill(BrandColor.surfaceRaised)
            if stand.status == .urgent { shape.fill(BrandColor.danger.opacity(0.05)) }
        }
        .overlay(alignment: .leading) { edge.frame(width: 4) }
        .clipShape(shape)
        .overlay(shape.strokeBorder(BrandColor.line, lineWidth: 1))
        .contentShape(shape)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var figures: some View {
        if typeSize.isAccessibilitySize {
            Grid(alignment: .leading, horizontalSpacing: Space.s4, verticalSpacing: Space.s2) {
                GridRow { opening; sold }
                GridRow { left; revenue }
            }
        } else {
            HStack(alignment: .top, spacing: Space.s2) { opening; sold; left; revenue }
        }
    }

    private var opening: some View {
        figure("home.colOpening", fmt.count(stand.opening ?? 0),
               extra: (stand.added ?? 0) != 0 ? fmt.signedCount(stand.added ?? 0) : nil)
    }

    private var sold: some View { figure("home.colSold", fmt.count(stand.sold ?? 0)) }
    private var left: some View { figure("home.colLeft", fmt.count(stand.left)) }
    private var revenue: some View { figure("home.colRevenue", fmt.whole(stand.actualAgorot ?? 0)) }

    private func figure(_ label: LocalizedStringKey, _ value: String, extra: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).font(.sans(12, relativeTo: .caption2)).foregroundStyle(BrandColor.inkMuted).lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(verbatim: value).font(.sansBold(16)).foregroundStyle(BrandColor.ink)
                if let extra {
                    Text(verbatim: extra)
                        .font(.sansSemibold(12, relativeTo: .caption2)).foregroundStyle(BrandColor.meadowStrong)
                }
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.65)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// "רענון": the site's pill (`.so-sync`) that fetches every number again.
struct RefreshPill: View {
    let action: @MainActor () async -> Void
    @State private var busy = false

    var body: some View {
        Button {
            guard !busy else { return }
            busy = true
            Task {
                await action()
                busy = false
            }
        } label: {
            HStack(spacing: 6) {
                if busy { ProgressView().controlSize(.small) } else { BrandIcon("arrow.clockwise") }
                Text("home.refresh")
            }
            .font(.sansSemibold(14, relativeTo: .footnote))
            .foregroundStyle(BrandColor.meadowStrong)
            .padding(.horizontal, Space.s3)
            .frame(minHeight: 44)
            .background(BrandColor.surface, in: .capsule)
            .overlay(Capsule().strokeBorder(BrandColor.line, lineWidth: 1))
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .disabled(busy)
        .accessibilityLabel(Text("home.refreshLabel"))
    }
}

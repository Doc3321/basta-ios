import EponaKit
import SwiftUI

/// "עוד" in the stand layout, group by group as on the website (`stand-nav.ts::standMoreGroups`):
/// the business, the working day, money, the team, customers, settings, help, the rest folded
/// away, the display and the account.
struct StandMoreList: View {
    @Environment(AppModel.self) private var app
    let scope: BusinessScope
    let signOut: () -> Void
    @State private var switching = false
    @State private var rest = false
    @State private var reports: StockReportsModel?

    var body: some View {
        let caps = app.session.capabilities
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s6) {
                Text("tab.more").font(.display(28, relativeTo: .title)).foregroundStyle(BrandColor.ink)
                    .accessibilityAddTraits(.isHeader)
                business
                day(caps)
                money(caps)
                team(caps)
                customers(caps)
                settings(caps)
                group("nav.group.help") {
                    NavigationLink { LearnCenterScreen() } label: { MoreRow(title: "nav.learn", icon: "graduationcap") }
                }
                others(caps)
                display
                account
            }
            .buttonStyle(.plain)
            .padding(Space.s4)
        }
        .accessibilityIdentifier("more.list")
        .background(Backdrop())
        .sheet(isPresented: $switching) { PortfolioSheet() }
        .task {
            guard caps.supply else { return }
            if reports == nil { reports = StockReportsModel(api: app.api) }
            while !Task.isCancelled {
                await reports?.loadPendingCount()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    // MARK: groups

    private var business: some View {
        Button { switching = true } label: {
            VStack(alignment: .leading, spacing: Space.s2) {
                Text("settings.business").font(.sans(14, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
                HStack(spacing: Space.s3) {
                    Text(verbatim: String((app.session.business?.name ?? "").prefix(2)))
                        .font(.sansBold(14, relativeTo: .footnote)).foregroundStyle(BrandColor.meadowStrong)
                        .frame(width: 36, height: 36).background(BrandColor.meadowSoft, in: .circle)
                        .accessibilityHidden(true)
                    Text(verbatim: app.session.business?.name ?? "")
                        .font(.sansSemibold(16)).foregroundStyle(BrandColor.ink)
                    Spacer(minLength: 0)
                    BrandIcon("chevron.up.chevron.down").font(.sans(18)).foregroundStyle(BrandColor.inkMuted)
                }
            }
            .brandSection()
            .contentShape(.rect)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private func day(_ caps: Capabilities) -> some View {
        let answers = caps.isOwner || caps.manageOps || caps.manageStaff
        if caps.supply || caps.profit || caps.ops || answers {
            group("nav.group.day") {
                if caps.supply {
                    NavigationLink(value: ControlRoute.openDay(worker: nil, branch: nil)) { MoreRow(title: "nav.openDay", icon: "shippingbox") }
                }
                if caps.profit {
                    NavigationLink(value: ControlRoute.dayEnd) { MoreRow(title: "nav.dayEnd", icon: "checkmark.seal") }
                }
                if caps.ops {
                    NavigationLink(value: ControlRoute.transfers) { MoreRow(title: "nav.transfers", icon: "repeat") }
                    NavigationLink(value: ControlRoute.transferHistory) {
                        MoreRow(title: "nav.transferHistory", icon: "clock.arrow.circlepath")
                    }
                }
                if caps.supply {
                    NavigationLink(value: ControlRoute.stockReports) {
                        MoreRow(title: "nav.stockReports", icon: "list.bullet.clipboard", badge: reports?.pendingCount ?? 0)
                    }
                }
                if answers {
                    NavigationLink(value: MoreView.Route.requests) {
                        MoreRow(title: "nav.requests", icon: "text.bubble", badge: scope.officeTickets.unread)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func money(_ caps: Capabilities) -> some View {
        let entries = open(caps)
        let proofs = caps.manageShop
        let insights = caps.standOverflow.contains(.insights)
        if proofs || insights || !entries.isDisjoint(with: [.profit, .discounts, .supplierOrder, .accountant, .proofSettings, .exports]) {
            group("nav.group.money") {
                hub(.profit, "nav.profit", "chart.line.uptrend.xyaxis", entries)
                hub(.discounts, "nav.discounts", "percent", entries)
                hub(.supplierOrder, "nav.supplierOrder", "truck.box", entries)
                hub(.accountant, "nav.accountant", "tablecells", entries)
                if proofs {
                    NavigationLink { ProofsLinkView(model: scope.ops, openID: nil) } label: {
                        MoreRow(title: "nav.proofPhotos", icon: "receipt")
                    }
                }
                hub(.proofSettings, "nav.proofNumbers", "receipt", entries)
                if insights {
                    NavigationLink(value: MoreView.Route.insights) { MoreRow(title: "nav.insights", icon: "sparkles") }
                }
                hub(.exports, "nav.exports", "square.and.arrow.down.on.square", entries)
            }
        }
    }

    private func team(_ caps: Capabilities) -> some View {
        group("nav.group.team") {
            if caps.ops {
                Button { app.open(webPath: "/ops/employees") } label: { MoreRow(title: "nav.employees", icon: "person.2") }
            }
            NavigationLink(value: MoreView.Route.team) { MoreRow(title: "nav.team", icon: "person.3") }
            if caps.ops {
                NavigationLink(value: MoreView.Route.shifts) { MoreRow(title: "nav.shifts", icon: "calendar.badge.clock") }
                NavigationLink { CompetitionsView(model: scope.competitions) } label: {
                    MoreRow(title: "nav.competitions", icon: "trophy")
                }
                NavigationLink { RankingsView(model: scope.ops) } label: { MoreRow(title: "nav.rankings", icon: "star") }
            }
            if caps.isOwner {
                NavigationLink(value: MoreView.Route.partners) { MoreRow(title: "nav.partners", icon: "person.2.badge.key") }
            }
        }
    }

    @ViewBuilder
    private func customers(_ caps: Capabilities) -> some View {
        let entries = open(caps)
        if !entries.isDisjoint(with: [.reach, .preorders, .broadcasts]) {
            group("nav.group.customers") {
                hub(.reach, "nav.reach", "heart", entries)
                hub(.preorders, "nav.preorders", "calendar.badge.heart", entries)
                hub(.broadcasts, "nav.broadcasts", "megaphone", entries)
            }
        }
    }

    private func settings(_ caps: Capabilities) -> some View {
        group("nav.group.settings") {
            hub(.stands, "nav.stands", "storefront", open(caps))
            NavigationLink(value: MoreView.Route.settings) { MoreRow(title: "nav.settings", icon: "gearshape") }
                .accessibilityIdentifier("more.settings")
            if caps.isOwner {
                NavigationLink { AppBuilderScreen() } label: { MoreRow(title: "nav.appBuilder", icon: "square.grid.2x2") }
            }
        }
    }

    /// "כלים נוספים": what is left, closed until it is tapped.
    @ViewBuilder
    private func others(_ caps: Capabilities) -> some View {
        let shown: Set<HubEntry> = [.profit, .discounts, .supplierOrder, .accountant, .proofSettings, .exports,
                                    .reach, .preorders, .broadcasts, .stands, .transfers]
        let left = scope.hub.sections(caps).flatMap(\.entries).filter { !shown.contains($0) }
        let count = left.count + (caps.chain ? 2 : 0) + (caps.manageOps ? 1 : 0) + (caps.standOverflow.contains(.ops) ? 1 : 0)
        if count > 0 {
            VStack(alignment: .leading, spacing: Space.s1) {
                Button { rest.toggle() } label: {
                    HStack {
                        Text("nav.group.rest \(String(count))").font(.sansSemibold(16)).foregroundStyle(BrandColor.inkMuted)
                        Spacer(minLength: 0)
                        BrandIcon(rest ? "chevron.up" : "chevron.down").foregroundStyle(BrandColor.inkMuted)
                    }
                    .padding(.horizontal, Space.s3)
                    .frame(minHeight: 48)
                    .contentShape(.rect)
                }
                if rest {
                    if caps.chain {
                        NavigationLink(value: MoreView.Route.stands) { MoreRow(title: "more.stands", icon: "map") }
                        NavigationLink(value: MoreView.Route.alerts) { MoreRow(title: "chain.alerts", icon: "exclamationmark.bubble") }
                    }
                    if caps.manageOps {
                        NavigationLink(value: ControlRoute.saleCorrections) { SaleCorrectionsMoreLabel().modifier(MoreRowShape()) }
                    }
                    if caps.standOverflow.contains(.ops) {
                        NavigationLink(value: MoreView.Route.ops) { MoreRow(title: "tab.ops", icon: "person.2.badge.gearshape") }
                    }
                    ForEach(left) { entry in
                        NavigationLink(value: entry) { MoreRow(name: HubCopy.title(entry), icon: HubCopy.symbol(entry)) }
                    }
                }
            }
            .modifier(MoreCard())
        }
    }

    private var display: some View {
        HStack(spacing: Space.s2) {
            Text("nav.display").font(.sans(14, relativeTo: .footnote)).foregroundStyle(BrandColor.ink)
            Spacer(minLength: Space.s2)
            // The app's language is the phone's per-app setting.
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            } label: {
                Text(verbatim: AppLocale.current.rawValue == "en" ? "עברית" : "English")
            }
            .buttonStyle(.brandGhost).controlSize(.small)
            .accessibilityHint(Text("settings.language"))
            ThemeButton()
        }
        .padding(.horizontal, Space.s2)
        .modifier(MoreCard())
    }

    private var account: some View {
        VStack(spacing: Space.s1) {
            NavigationLink { AccountSettingsScreen() } label: { MoreRow(title: "nav.account", icon: "person") }
            Button(action: signOut) { MoreRow(title: "nav.signOut", icon: "rectangle.portrait.and.arrow.right") }
        }
        .modifier(MoreCard())
    }

    // MARK: pieces

    private func open(_ caps: Capabilities) -> Set<HubEntry> {
        Set(scope.hub.sections(caps).flatMap(\.entries))
    }

    @ViewBuilder
    private func hub(_ entry: HubEntry, _ title: LocalizedStringKey, _ icon: String, _ open: Set<HubEntry>) -> some View {
        if open.contains(entry) {
            NavigationLink(value: entry) { MoreRow(title: title, icon: icon) }
        }
    }

    private func group<Rows: View>(_ title: LocalizedStringKey, @ViewBuilder rows: () -> Rows) -> some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            Text(title).font(.sans(14, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
                .padding(.horizontal, Space.s2)
                .padding(.top, Space.s1)
                .accessibilityAddTraits(.isHeader)
            rows()
        }
        .modifier(MoreCard())
    }
}

/// `.ep-card--tight`.
private struct MoreCard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(Space.s2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
            .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
    }
}

private struct MoreRowShape: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.sansSemibold(16))
            .foregroundStyle(BrandColor.ink)
            .padding(.horizontal, Space.s3)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .contentShape(.rect)
    }
}

/// `.of-navlink`: the icon, the words, and a count when something waits.
struct MoreRow: View {
    let title: Text
    let icon: String
    var badge = 0

    init(title: LocalizedStringKey, icon: String, badge: Int = 0) {
        self.title = Text(title)
        self.icon = icon
        self.badge = badge
    }

    init(name: LocalizedStringResource, icon: String) {
        title = Text(name)
        self.icon = icon
    }

    var body: some View {
        HStack(spacing: Space.s3) {
            BrandIcon(icon).font(.sans(20)).foregroundStyle(BrandColor.inkMuted).frame(width: 24)
            title.multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if badge > 0 { CountBadge(count: badge) }
        }
        .modifier(MoreRowShape())
    }
}

/// The site's theme switch: the system's, light, dark, one tap each.
enum Appearance: String {
    case system, light, dark
    static let key = "appearance"

    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    var next: Appearance {
        switch self {
        case .system: .light
        case .light: .dark
        case .dark: .system
        }
    }
}

struct ThemeButton: View {
    @AppStorage(Appearance.key) private var appearance = Appearance.system

    var body: some View {
        Button { appearance = appearance.next } label: {
            switch appearance {
            case .system: Label("nav.themeSystem", icon: "circle.lefthalf.filled")
            case .light: Label("nav.themeLight", icon: "sun.max")
            case .dark: Label("nav.themeDark", icon: "moon.stars")
            }
        }
        .buttonStyle(.brandGhost).controlSize(.small)
    }
}

/// Applies the chosen theme to the whole app.
struct AppearanceModifier: ViewModifier {
    @AppStorage(Appearance.key) private var appearance = Appearance.system
    func body(content: Content) -> some View { content.preferredColorScheme(appearance.scheme) }
}

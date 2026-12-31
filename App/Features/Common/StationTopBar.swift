import EponaKit
import SwiftUI

/// A titled card, as the website's `Card title subtitle`.
struct SiteCard<Content: View>: View {
    let title: LocalizedStringKey
    var subtitle: LocalizedStringKey? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            VStack(alignment: .leading, spacing: Space.s1) {
                Text(title).font(.display(18, relativeTo: .headline)).foregroundStyle(BrandColor.ink)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle).font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
                }
            }
            content
        }
        .brandSection()
    }
}

/// The site's segmented choice: a sunken track, the chosen part raised.
struct SiteSegments<Value: Hashable>: View {
    let label: LocalizedStringKey
    @Binding var value: Value
    let options: [(Value, LocalizedStringKey)]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { option, title in
                let on = option == value
                Button { value = option } label: {
                    Text(title)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .padding(.horizontal, Space.s2)
                        .font(on ? .sansSemibold(14, relativeTo: .footnote) : .sans(14, relativeTo: .footnote))
                        .foregroundStyle(on ? BrandColor.ink : BrandColor.inkMuted)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background {
                            if on {
                                RoundedRectangle(cornerRadius: Radius.sm).fill(BrandColor.surfaceRaised)
                                    .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
                            }
                        }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? [.isSelected] : [])
            }
        }
        .padding(2)
        .background(BrandColor.surfaceSunken, in: .rect(cornerRadius: Radius.md))
        .overlay(RoundedRectangle(cornerRadius: Radius.md).strokeBorder(BrandColor.line, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(label))
    }
}

/// A stand employee's top bar (the site's `StationShell`, `.so-top`): the business and my name;
/// "משמרות", "בקשות" and "הצוות"; settings, "רענון" and "יציאה". Under it, what still waits to be
/// sent.
private struct StationTopBar: View {
    @Environment(AppModel.self) private var app
    let scope: BusinessScope
    let refresh: @MainActor () async -> Void
    @State private var switching = false
    @State private var more = false
    /// Leaving: how many sales, reports or photos would be lost (0 = none).
    @State private var leaving: Int?

    private var waiting: Int { scope.pos.pending + scope.proofs.pending + scope.station.queuedWrites }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.s3) {
                    names
                    Spacer(minLength: Space.s2)
                    links.fixedSize()
                }
                VStack(alignment: .leading, spacing: Space.s2) {
                    names
                    links
                }
            }
            HStack(spacing: Space.s2) {
                Button { more = true } label: {
                    BrandIcon("gearshape").font(.sans(18)).foregroundStyle(BrandColor.meadowStrong)
                        .frame(width: 44, height: 44)
                        .background(BrandColor.meadowSoft, in: .circle)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("more.settings"))
                .accessibilityIdentifier("station.settings")
                RefreshPill(action: refresh)
                Button { leave() } label: {
                    HStack(spacing: 6) {
                        BrandIcon("rectangle.portrait.and.arrow.right")
                        Text("ws.out")
                    }
                    .font(.sansSemibold(14, relativeTo: .footnote))
                    .foregroundStyle(BrandColor.ink)
                    .padding(.horizontal, Space.s3)
                    .frame(minHeight: 44)
                    .background(BrandColor.surface, in: .capsule)
                    .overlay(Capsule().strokeBorder(BrandColor.line, lineWidth: 1))
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
            }
            if app.session.offline || waiting > 0 {
                HStack(spacing: Space.s2) {
                    BrandIcon("icloud.and.arrow.up")
                    if !app.session.offline { Text("ws.waiting \(waiting)") }
                    else if waiting > 0 { Text("ws.offlineWaiting \(waiting)") }
                    else { Text("ws.offline") }
                }
                .font(.sansSemibold(13, relativeTo: .footnote))
                .foregroundStyle(BrandColor.warning)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, Space.s4)
        .padding(.vertical, Space.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BrandColor.surfaceRaised.ignoresSafeArea(edges: .top))
        .overlay(alignment: .bottom) { BrandColor.line.frame(height: 1) }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .task(id: scope.pos.pending) { if scope.pos.pending > 0 { await scope.pos.flush() } }
        .sheet(isPresented: $switching) { PortfolioSheet() }
        .sheet(isPresented: $more) { MoreView(scope: scope, closes: true) }
        .confirmationDialog(Text("ws.out.title"), isPresented: Binding(get: { leaving != nil }, set: { if !$0 { leaving = nil } }),
                            titleVisibility: .visible, presenting: leaving) { lost in
            Button(lost > 0 ? LocalizedStringKey("ws.out.anyway") : LocalizedStringKey("ws.out"), role: .destructive) {
                Task { await app.signOut() }
            }
            Button("ws.out.stay", role: .cancel) {}
        } message: { lost in
            if lost > 0 { Text("ws.outWaiting \(lost)") } else { Text("ws.out.body") }
        }
    }

    @ViewBuilder private var names: some View {
        let block = VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.s1) {
                Text(verbatim: app.session.business?.name ?? "").font(.display(17, relativeTo: .headline))
                    .foregroundStyle(BrandColor.ink)
                if app.session.businesses.count > 1 {
                    BrandIcon("chevron.down").font(.sans(13)).foregroundStyle(BrandColor.inkMuted)
                }
            }
            Text(verbatim: app.session.me?.user.name ?? "").font(.sans(13, relativeTo: .footnote))
                .foregroundStyle(BrandColor.inkMuted)
        }
        .lineLimit(1)
        if app.session.businesses.count > 1 {
            Button { switching = true } label: { block.frame(minHeight: 44).contentShape(.rect) }.buttonStyle(.plain)
        } else {
            block
        }
    }

    private var links: some View {
        HStack(spacing: Space.s2) {
            NavigationLink { MyShiftsView() } label: { pill("ws.top.shifts", "calendar.badge.clock") }
            NavigationLink { TicketListView(area: .station) } label: {
                pill("ws.top.requests", "text.bubble", news: scope.stationTickets.unread > 0)
            }
            .accessibilityValue(scope.stationTickets.unread > 0 ? Text("tickets.unreadCount \(scope.stationTickets.unread)") : Text(verbatim: ""))
            NavigationLink { TeamFeedView() } label: { pill("ws.top.team", "person.3") }
        }
        .buttonStyle(.plain)
    }

    private func pill(_ title: LocalizedStringKey, _ icon: String, news: Bool = false) -> some View {
        HStack(spacing: 6) {
            BrandIcon(icon).font(.sans(18))
                .overlay(alignment: .topTrailing) {
                    if news {
                        Circle().fill(BrandColor.gallop).frame(width: 10, height: 10)
                            .overlay(Circle().strokeBorder(BrandColor.meadowSoft, lineWidth: 2).padding(-2))
                            .offset(x: 4, y: -3)
                    }
                }
            Text(title).lineLimit(1)
        }
        .font(.sansSemibold(13, relativeTo: .footnote))
        .foregroundStyle(BrandColor.meadowStrong)
        .padding(.horizontal, Space.s3)
        .frame(minHeight: 44)
        .background(BrandColor.meadowSoft, in: .capsule)
        .contentShape(.capsule)
    }

    /// Sends what waits first; then asks, saying what would be lost.
    private func leave() {
        Task {
            if scope.pos.pending > 0 { await scope.pos.flush() }
            if scope.proofs.pending > 0 { await scope.proofs.flush() }
            if scope.station.queuedWrites > 0 { await scope.station.refreshStation() }
            leaving = waiting
        }
    }
}

extension View {
    /// The employee's top bar over a tab's first screen.
    func stationTopBar(_ scope: BusinessScope, refresh: @escaping @MainActor () async -> Void) -> some View {
        safeAreaInset(edge: .top, spacing: 0) { StationTopBar(scope: scope, refresh: refresh) }
            .toolbarVisibility(.hidden, for: .navigationBar)
    }

    /// `siteTopBar` for the owner's tab, `stationTopBar` when a stand employee opened it.
    @ViewBuilder
    func topBar(station: BusinessScope?, refresh: @escaping @MainActor () async -> Void) -> some View {
        if let station { stationTopBar(station, refresh: refresh) } else { siteTopBar(refresh: refresh) }
    }
}

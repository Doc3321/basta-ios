import Charts
import EponaKit
import MapKit
import SwiftUI

/// The chain's control center: today across the stands vs the same weekday last week, live every
/// 30 seconds (`GET /v1/chain/today`), the map, open alerts, sales by hour and every stand.
struct ChainTodayView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Bindable var model: ChainTodayModel

    var body: some View {
        NavigationStack {
            ZStack {
                Backdrop()
                ScrollView {
                    if controlMode, let scope = app.scope {
                        // Stand-only business, viewer with ops:read: the stand control center.
                        // The stand tab bar has Employees and Stock; without it, the two links.
                        ControlCenterContent(model: scope.control, scope: scope,
                                             quickLinks: !app.session.capabilities.standLayoutEligible)
                            .padding(.horizontal, Space.s4)
                            .padding(.bottom, Space.s8)
                    } else {
                        LazyVStack(alignment: .leading, spacing: Space.s6) {
                            if let problem = model.problem {
                                ProblemBanner(error: problem) { Task { await model.load() } }
                            }
                            if let today = model.today {
                                if app.session.capabilities.isOwner, today.demoLoaded == true {
                                    DemoChip { await model.load() }
                                }
                                header(today)
                                if !model.mapped.isEmpty {
                                    NavigationLink(value: Route.map) {
                                        StandsMapPreview(branches: model.mapped)
                                    }
                                    .buttonStyle(.plain)
                                }
                                if !model.openAlerts.isEmpty {
                                    alertsSection
                                }
                                HourlyChart(points: today.hourly)
                                standsSection
                                if let scope = app.scope { DecisionsStrip(model: scope.decisions) }
                            } else if model.loading {
                                ProgressView().frame(maxWidth: .infinity, minHeight: 240)
                            }
                        }
                        .padding(.horizontal, Space.s4)
                        .padding(.bottom, Space.s8)
                    }
                }
                .scrollEdgeEffectStyle(.soft, for: .top)
                .refreshable {
                    await model.load()
                    if controlMode { await app.scope?.control.load() }
                }
            }
            .navigationTitle(controlMode ? Text("control.title") : Text("chain.title"))
            .toolbar { toolbar }
            // The stand home carries its own header (title, day, refresh, bell), like the site's.
            .toolbarVisibility(controlMode ? .hidden : .automatic, for: .navigationBar)
            // Without a bar, what scrolls up would show through the clock and the battery.
            .safeAreaInset(edge: .top, spacing: 0) {
                if controlMode {
                    BrandColor.surface.frame(height: 1).background(BrandColor.surface.ignoresSafeArea(edges: .top))
                }
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .map: StandsMapView(model: model)
                case .stand(let id): StandDetailView(model: StandDetailModel(api: app.api, branchID: id))
                case .alerts: AlertsView(model: app.scope?.alerts ?? AlertsModel(api: app.api))
                }
            }
            .navigationDestination(for: HubEntry.self) { entry in
                if let scope = app.scope { HubDestination(entry: entry, scope: scope) }
            }
            .navigationDestination(for: ControlRoute.self) { route in
                if let scope = app.scope { ControlDestination(route: route, scope: scope) }
            }
            .task { await model.live() }
            .task(id: controlMode) {
                // The control center polls every 20 s while it is the home.
                if controlMode { await app.scope?.control.live() }
            }
            .task { await app.scope?.decisions.loadSummary() }
        }
    }

    /// The business sells at its stands only (`channels.online` false) and the viewer holds
    /// `ops:read`: Today is the stand control center (the web's `ChainDashboard` does the same).
    private var controlMode: Bool {
        guard let today = model.today else { return false }
        return !today.showsOnline && app.session.capabilities.ops
    }

    enum Route: Hashable {
        case map, alerts
        case stand(UUID)
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            BusinessSwitcherButton()
        }
        ToolbarItem(placement: .topBarTrailing) {
            // The notification centre (staff bell + the chain's open alerts + pushes).
            BellButton()
        }
        if !controlMode {
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("chain.sort", selection: $model.sort) {
                        Text("chain.sort.sales").tag(ChainTodayModel.Sort.sales)
                        Text("chain.sort.change").tag(ChainTodayModel.Sort.change)
                        Text("chain.sort.alerts").tag(ChainTodayModel.Sort.alerts)
                        Text("chain.sort.name").tag(ChainTodayModel.Sort.name)
                    }
                } label: {
                    BrandIcon("arrow.up.arrow.down")
                }
                .accessibilityLabel(Text("chain.sort"))
            }
        }
    }

    // MARK: header

    private func header(_ today: TodayOut) -> some View {
        let t = today.totals
        let change = fmt.change(t.salesAgorot, vs: t.lastWeekAgorot)
        return VStack(alignment: .leading, spacing: Space.s4) {
            HStack(spacing: Space.s2) {
                LiveDot()
                Text("chain.updated \(fmt.clock(today.asOf))")
                    .font(.footnote)
                    .foregroundStyle(BrandColor.inkMuted)
                if today.scoped {
                    Text("chain.scoped")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, Space.s2)
                        .padding(.vertical, 2)
                        .background(BrandColor.meadowSoft, in: .capsule)
                }
            }
            VStack(alignment: .leading, spacing: Space.s1) {
                Text("chain.salesToday").font(.subheadline.weight(.semibold)).foregroundStyle(BrandColor.inkMuted)
                Text(fmt.money(t.salesAgorot))
                    .font(.display(44, relativeTo: .largeTitle))
                    .monospacedDigit()
                    .foregroundStyle(BrandColor.ink)
                    .contentTransition(.numericText())
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                if let change {
                    Text("chain.vsLastWeek \(change)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(t.salesAgorot >= t.lastWeekAgorot ? BrandColor.success : BrandColor.danger)
                }
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: Space.s3), GridItem(.flexible())], spacing: Space.s3) {
                MetricTile(title: "chain.transactions", value: String(t.transactions), symbol: "creditcard")
                if today.showsOnline {
                    MetricTile(title: "chain.online", value: fmt.money(t.onlineAgorot), symbol: "globe")
                }
                MetricTile(title: "chain.standsOpen", value: "\(Bidi.ltr("\(t.branchesOpen)/\(t.branchesTotal)"))", symbol: "storefront")
                MetricTile(title: "chain.ordersWaiting", value: String(t.ordersWaiting), symbol: "shippingbox")
            }
            if t.soldOut + t.lowStock + t.cashIssues > 0 {
                HStack(spacing: Space.s2) {
                    if t.soldOut > 0 { IssueChip(text: Text("chain.soldOut \(t.soldOut)"), symbol: "xmark.bin") }
                    if t.lowStock > 0 { IssueChip(text: Text("chain.lowStock \(t.lowStock)"), symbol: "chart.bar.xaxis") }
                    if t.cashIssues > 0 { IssueChip(text: Text("chain.cashIssues \(t.cashIssues)"), symbol: "banknote") }
                }
            }
        }
    }

    private var alertsSection: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            HStack {
                Text("chain.openAlerts").sectionTitle()
                Spacer()
                NavigationLink(value: Route.alerts) { Text("action.seeAll") }
                    .font(.subheadline.weight(.medium))
            }
            ForEach(model.openAlerts.prefix(3)) { alert in
                AlertRow(alert: alert)
                    .contextMenu {
                        Button("alert.markRead", systemImage: "envelope.open") { Task { await model.markRead(alert) } }
                        Button("alert.resolve", systemImage: "checkmark.circle") { Task { await model.resolve(alert) } }
                    }
            }
        }
    }

    private var standsSection: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            Text("chain.stands").sectionTitle()
            VStack(spacing: 0) {
                ForEach(model.branches) { branch in
                    NavigationLink(value: Route.stand(branch.id)) {
                        StandRow(branch: branch)
                    }
                    .buttonStyle(.plain)
                    if branch.id != model.branches.last?.id {
                        Divider().padding(.leading, Space.s4)
                    }
                }
            }
            .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
            .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
        }
    }
}

struct IssueChip: View {
    let text: Text
    let symbol: String

    var body: some View {
        HStack(spacing: Space.s1) {
            Image(systemName: symbol)
            text
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(BrandColor.gallopInk)
        .padding(.horizontal, Space.s3)
        .padding(.vertical, Space.s2)
        .background(BrandColor.gallopSoft, in: .capsule)
    }
}

/// One stand in the list: name, city, who's on shift, sales vs last week.
struct StandRow: View {
    @Environment(\.fmt) private var fmt
    let branch: BranchTodayOut

    var body: some View {
        HStack(spacing: Space.s3) {
            Circle()
                .fill(branch.openNow ? BrandColor.success : BrandColor.lineStrong)
                .frame(width: 10, height: 10)
                .accessibilityLabel(branch.openNow ? Text("stand.open") : Text("stand.closed"))
            VStack(alignment: .leading, spacing: 2) {
                Text(branch.name).font(.body.weight(.semibold)).foregroundStyle(BrandColor.ink)
                HStack(spacing: Space.s1) {
                    if let city = branch.city { Text(city) }
                    if !branch.onShift.isEmpty {
                        Text(verbatim: "·")
                        Text(branch.onShift.joined(separator: ", ")).lineLimit(1)
                    } else if branch.openNow {
                        Text(verbatim: "·")
                        Text("stand.nobodyOnShift").foregroundStyle(BrandColor.warning)
                    }
                }
                .font(.footnote)
                .foregroundStyle(BrandColor.inkMuted)
            }
            Spacer(minLength: Space.s2)
            VStack(alignment: .trailing, spacing: 2) {
                Text(fmt.money(branch.salesAgorot))
                    .font(.body.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(BrandColor.ink)
                if let change = fmt.change(branch.salesAgorot, vs: branch.lastWeekAgorot) {
                    Text(change)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(branch.salesAgorot >= branch.lastWeekAgorot ? BrandColor.success : BrandColor.danger)
                }
            }
            if branch.alerts > 0 {
                BrandIcon("exclamationmark.circle.fill")
                    .foregroundStyle(BrandColor.danger)
                    .accessibilityLabel(Text("stand.alerts \(branch.alerts)"))
            }
            Image(systemName: "chevron.forward")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(BrandColor.lineStrong)
        }
        .padding(.horizontal, Space.s4)
        .padding(.vertical, Space.s3)
        .contentShape(.rect)
    }
}

/// Sales by hour today vs the same weekday last week (Swift Charts).
struct HourlyChart: View {
    @Environment(\.fmt) private var fmt
    @Environment(Theme.self) private var theme
    let points: [HourPointOut]

    var body: some View {
        Card {
            Text("chain.byHour").sectionTitle()
            Chart {
                ForEach(points, id: \.hour) { p in
                    BarMark(x: .value("hour", p.hour), y: .value("today", Double(p.todayAgorot) / 100))
                        .foregroundStyle(theme.accent)
                        .cornerRadius(4)
                    LineMark(x: .value("hour", p.hour), y: .value("lastWeek", Double(p.lastWeekAgorot) / 100))
                        .foregroundStyle(BrandColor.gallop)
                        .interpolationMethod(.catmullRom)
                        .lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 3]))
                }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: 3)) { value in
                    AxisGridLine()
                    AxisValueLabel { if let h = value.as(Int.self) { Text(JerusalemTime.clock(minutes: h * 60)) } }
                }
            }
            .chartYAxis {
                AxisMarks { value in
                    AxisGridLine()
                    AxisValueLabel { if let v = value.as(Double.self) { Text(fmt.compact(Int(v * 100))) } }
                }
            }
            .frame(height: 200)
            .environment(\.layoutDirection, .leftToRight)
            HStack(spacing: Space.s4) {
                Label { Text("chain.today") } icon: { Circle().fill(theme.accent).frame(width: 8) }
                Label { Text("chain.lastWeek") } icon: { Circle().fill(BrandColor.gallop).frame(width: 8) }
            }
            .font(.caption)
            .foregroundStyle(BrandColor.inkMuted)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("chain.byHour"))
    }
}

/// An alert as a row: what happened, where, when.
struct AlertRow: View {
    @Environment(\.fmt) private var fmt
    let alert: AlertOut

    var body: some View {
        HStack(alignment: .top, spacing: Space.s3) {
            Image(systemName: AlertCopy.symbol(alert.rule))
                .font(.title3)
                .foregroundStyle(alert.severity == "critical" ? BrandColor.danger : BrandColor.warning)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(AlertCopy.title(alert.rule))
                    .font(.body.weight(alert.read ? .regular : .semibold))
                    .foregroundStyle(BrandColor.ink)
                HStack(spacing: Space.s1) {
                    if let name = alert.branchName { Text(name) }
                    Text(verbatim: "·")
                    Text(fmt.clock(alert.createdAt))
                }
                .font(.footnote)
                .foregroundStyle(BrandColor.inkMuted)
            }
            Spacer()
            if alert.resolved {
                BrandIcon("checkmark.circle.fill").foregroundStyle(BrandColor.success)
            } else if !alert.read {
                Circle().fill(BrandColor.info).frame(width: 8, height: 8)
                    .accessibilityLabel(Text("alert.unread"))
            }
        }
        .padding(Space.s3)
        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.md))
        .overlay(RoundedRectangle(cornerRadius: Radius.md).strokeBorder(BrandColor.line, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

enum AlertCopy {
    static func symbol(_ rule: String) -> String {
        switch rule {
        case "no_open_shift": "person.crop.circle.badge.exclamationmark"
        case "cash_discrepancy": "banknote"
        case "sold_out_early": "xmark.bin"
        case "sales_drop": "chart.line.downtrend.xyaxis"
        case "high_voids": "arrow.uturn.backward.circle"
        case "order_late": "clock.badge.exclamationmark"
        default: "exclamationmark.triangle"
        }
    }

    static func title(_ rule: String) -> LocalizedStringResource {
        switch rule {
        case "no_open_shift": "alert.rule.no_open_shift"
        case "cash_discrepancy": "alert.rule.cash_discrepancy"
        case "sold_out_early": "alert.rule.sold_out_early"
        case "sales_drop": "alert.rule.sales_drop"
        case "high_voids": "alert.rule.high_voids"
        case "order_late": "alert.rule.order_late"
        default: "alert.rule.other"
        }
    }
}

import Charts
import EponaKit
import MapKit
import SwiftUI

/// A small, non-interactive map of the stands for the dashboard card.
struct StandsMapPreview: View {
    let branches: [BranchTodayOut]

    var body: some View {
        Map(initialPosition: .automatic, interactionModes: []) {
            ForEach(branches) { b in
                if let lat = b.lat, let lng = b.lng {
                    Marker(b.name, systemImage: "storefront", coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng))
                        .tint(b.openNow ? BrandColor.success : BrandColor.lineStrong)
                }
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .frame(height: 180)
        .clipShape(.rect(cornerRadius: Radius.lg))
        .overlay(alignment: .bottomLeading) {
            GlassChip(text: Text("map.openFull"), symbol: "map")
                .padding(Space.s3)
        }
        .accessibilityElement()
        .accessibilityLabel(Text("map.openFull"))
        .accessibilityAddTraits(.isButton)
    }
}

/// Every stand on the map (MapKit with the stands' own coordinates; no location of the person
/// is used). A glass card for the selected stand floats over the map.
struct StandsMapView: View {
    @Environment(\.fmt) private var fmt
    let model: ChainTodayModel
    @State private var selected: UUID?
    @State private var position: MapCameraPosition = .automatic

    var body: some View {
        Map(position: $position, selection: $selected) {
            ForEach(model.mapped) { b in
                if let lat = b.lat, let lng = b.lng {
                    Annotation(b.name, coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng)) {
                        StandPin(branch: b, selected: selected == b.id)
                    }
                    .tag(b.id)
                }
            }
        }
        .mapStyle(.standard(elevation: .realistic, pointsOfInterest: .excludingAll))
        .mapControls {
            MapCompass()
            MapScaleView()
        }
        .safeAreaInset(edge: .bottom) {
            if let id = selected, let b = model.mapped.first(where: { $0.id == id }) {
                NavigationLink(value: ChainTodayView.Route.stand(b.id)) {
                    SelectedStandCard(branch: b)
                }
                .buttonStyle(.plain)
                .padding(Space.s4)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: selected)
        .navigationTitle(Text("map.title"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                GlassChip(text: Text("map.openCount \(model.mapped.filter(\.openNow).count)"), symbol: "storefront")
            }
            .sharedBackgroundVisibility(.hidden)
        }
    }
}

struct StandPin: View {
    let branch: BranchTodayOut
    let selected: Bool

    var body: some View {
        Image(systemName: "storefront.fill")
            .font(.system(size: selected ? 18 : 14, weight: .semibold))
            .foregroundStyle(.white)
            .padding(selected ? 10 : 8)
            .background(branch.openNow ? BrandColor.meadow : BrandColor.lineStrong, in: .circle)
            .overlay(alignment: .topTrailing) {
                if branch.alerts > 0 {
                    Circle().fill(BrandColor.danger).frame(width: 10, height: 10)
                }
            }
            .shadow(radius: 3, y: 1)
    }
}

/// The floating stand card over the map: Liquid Glass, so the map shows through.
struct SelectedStandCard: View {
    @Environment(\.fmt) private var fmt
    let branch: BranchTodayOut

    var body: some View {
        HStack(spacing: Space.s4) {
            VStack(alignment: .leading, spacing: Space.s1) {
                Text(branch.name).font(.headline)
                (branch.onShift.isEmpty ? Text("stand.nobodyOnShift") : Text(verbatim: branch.onShift.joined(separator: ", ")))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: Space.s1) {
                Text(fmt.money(branch.salesAgorot)).font(.title3.weight(.semibold)).monospacedDigit()
                if let change = fmt.change(branch.salesAgorot, vs: branch.lastWeekAgorot) {
                    Text(change).font(.caption.weight(.semibold))
                        .foregroundStyle(branch.salesAgorot >= branch.lastWeekAgorot ? BrandColor.success : BrandColor.danger)
                }
            }
            Image(systemName: "chevron.forward").foregroundStyle(.secondary)
        }
        .padding(Space.s4)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 28))
    }
}

/// One stand: live today, rank in the chain, hourly averages, the trend, workers, last week's
/// shifts with cash differences, and its alerts. The map header extends under the navigation bar
/// (`backgroundExtensionEffect`).
struct StandDetailView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Environment(Theme.self) private var theme
    @State var model: StandDetailModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s6) {
                if let d = model.detail {
                    hero(d)
                    VStack(alignment: .leading, spacing: Space.s6) {
                        metrics(d)
                        trend(d)
                        workers(d)
                        shifts(d)
                        if !d.alerts.isEmpty {
                            VStack(alignment: .leading, spacing: Space.s3) {
                                Text("chain.openAlerts").sectionTitle()
                                ForEach(d.alerts) { AlertRow(alert: $0) }
                            }
                        }
                    }
                    .padding(.horizontal, Space.s4)
                } else if let problem = model.problem {
                    ProblemBanner(error: problem) { Task { await model.load() } }.padding(Space.s4)
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 300)
                }
            }
            .padding(.bottom, Space.s8)
        }
        .background(BrandColor.surface)
        .ignoresSafeArea(edges: .top)
        .navigationTitle(model.detail?.branch.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if app.session.capabilities.ops || app.session.capabilities.supply {
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink {
                        StandSupplyScreen(branchID: model.branchID)
                    } label: {
                        Label("control.standSupply.manage", systemImage: "shippingbox")
                    }
                }
            }
        }
        .refreshable { await model.load() }
        .task { await model.load() }
    }

    @ViewBuilder
    private func hero(_ d: BranchDetailOut) -> some View {
        ZStack(alignment: .bottomLeading) {
            if let lat = d.branch.lat, let lng = d.branch.lng {
                let center = CLLocationCoordinate2D(latitude: lat, longitude: lng)
                Map(initialPosition: .region(MKCoordinateRegion(center: center, latitudinalMeters: 900, longitudinalMeters: 900)), interactionModes: []) {
                    Marker(d.branch.name, systemImage: "storefront", coordinate: center).tint(theme.accent)
                }
                .mapStyle(.standard(pointsOfInterest: .excludingAll))
                .frame(height: 260)
                .backgroundExtensionEffect()
            } else {
                LinearGradient(colors: [theme.accent.opacity(0.35), BrandColor.surface], startPoint: .top, endPoint: .bottom)
                    .frame(height: 200)
            }
            VStack(alignment: .leading, spacing: Space.s1) {
                Text(d.branch.name).font(.title.weight(.bold))
                HStack(spacing: Space.s2) {
                    Text("stand.rank \(d.rank) \(d.of)")
                    if let city = d.branch.city { Text(verbatim: "· " + city) }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            .padding(Space.s4)
            .glassEffect(.regular, in: .rect(cornerRadius: 24))
            .padding(Space.s4)
        }
    }

    private func metrics(_ d: BranchDetailOut) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: Space.s3), GridItem(.flexible())], spacing: Space.s3) {
            MetricTile(
                title: "chain.salesToday", value: fmt.money(d.today.salesAgorot),
                change: fmt.change(d.today.salesAgorot, vs: d.today.lastWeekAgorot),
                positive: d.today.salesAgorot >= d.today.lastWeekAgorot)
            MetricTile(title: "stand.avgBasket", value: fmt.money(d.stats.avgBasketAgorot))
            MetricTile(title: "stand.perHour", value: d.stats.perOpenHourAgorot.map { fmt.money($0) } ?? "—")
            MetricTile(
                title: "stand.cashDiff",
                value: d.today.cashDifferenceAgorot.map { fmt.signedMoney($0) } ?? "—",
                positive: (d.today.cashDifferenceAgorot ?? 0) >= 0)
        }
    }

    private func trend(_ d: BranchDetailOut) -> some View {
        Card {
            Text("stand.trend").sectionTitle()
            Chart(d.daily, id: \.day) { p in
                BarMark(x: .value("day", JerusalemTime.shortDate(p.day)), y: .value("stall", Double(p.stallAgorot) / 100))
                    .foregroundStyle(by: .value("channel", String(localized: "stand.channel.stall")))
                // Online selling off: the stall series alone (`channels.online`).
                if d.showsOnline {
                    BarMark(x: .value("day", JerusalemTime.shortDate(p.day)), y: .value("online", Double(p.onlineAgorot) / 100))
                        .foregroundStyle(by: .value("channel", String(localized: "stand.channel.online")))
                }
            }
            .chartLegend(d.showsOnline ? .automatic : .hidden)
            .chartForegroundStyleScale([
                String(localized: "stand.channel.stall"): theme.accent,
                String(localized: "stand.channel.online"): BrandColor.gallop,
            ])
            .chartYAxis {
                AxisMarks { v in
                    AxisGridLine()
                    AxisValueLabel { if let x = v.as(Double.self) { Text(fmt.compact(Int(x * 100))) } }
                }
            }
            .frame(height: 180)
            .environment(\.layoutDirection, .leftToRight)
        }
    }

    private func workers(_ d: BranchDetailOut) -> some View {
        Card {
            Text("stand.workers").sectionTitle()
            ForEach(d.workers, id: \.name) { w in
                HStack {
                    Text(w.name).foregroundStyle(BrandColor.ink)
                    Spacer()
                    if w.voids > 0 {
                        Label(String(w.voids), systemImage: "arrow.uturn.backward")
                            .font(.caption)
                            .foregroundStyle(BrandColor.warning)
                            .accessibilityLabel(Text("stand.voids \(w.voids)"))
                    }
                    Text(fmt.money(w.revenueAgorot)).monospacedDigit().foregroundStyle(BrandColor.ink)
                }
                .font(.subheadline)
            }
        }
    }

    private func shifts(_ d: BranchDetailOut) -> some View {
        Card {
            Text("stand.shifts").sectionTitle()
            ForEach(d.shifts) { s in
                HStack {
                    VStack(alignment: .leading) {
                        Text(s.person).foregroundStyle(BrandColor.ink)
                        Text(JerusalemTime.shortDate(JerusalemTime.day(of: s.openedAt)) + " " + fmt.clock(s.openedAt))
                            .font(.caption)
                            .foregroundStyle(BrandColor.inkMuted)
                    }
                    Spacer()
                    if let diff = s.differenceAgorot, diff != 0 {
                        Text(fmt.signedMoney(diff))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(diff < 0 ? BrandColor.danger : BrandColor.warning)
                    } else if s.closedAt == nil {
                        Text("stand.shiftOpen").font(.caption.weight(.semibold)).foregroundStyle(BrandColor.success)
                    }
                }
                .font(.subheadline)
            }
        }
    }
}

/// Every alert: unread first, swipe to mark read or handled, mark all.
struct AlertsView: View {
    @Environment(AppModel.self) private var app
    @Bindable var model: AlertsModel
    /// The rules' switches and thresholds (WP3), as a sheet.
    @State private var settingsOpen = false

    /// `chain:manage` edits the settings and runs the rules now (owners hold every permission).
    private var canManage: Bool {
        let caps = app.session.capabilities
        return caps.isOwner || caps.permissions.contains("chain:manage")
    }

    var body: some View {
        List {
            if let problem = model.problem {
                ProblemBanner(error: problem).listRowSeparator(.hidden)
            }
            ForEach(model.alerts) { alert in
                AlertRow(alert: alert)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        if !alert.resolved {
                            Button("alert.resolve", systemImage: "checkmark") { Task { await model.resolve(alert) } }
                                .tint(BrandColor.success)
                        }
                    }
                    .swipeActions(edge: .leading) {
                        if !alert.read {
                            Button("alert.markRead", systemImage: "envelope.open") { Task { await model.markRead(alert) } }
                                .tint(BrandColor.info)
                        }
                    }
            }
            if model.alerts.isEmpty && model.problem == nil {
                EmptyState(title: "alerts.emptyTitle", message: "alerts.emptyBody", symbol: "checkmark.seal")
                    .listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(BrandColor.surface)
        .navigationTitle(Text("chain.alerts"))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Toggle("alerts.openOnly", isOn: $model.openOnly)
                    Button("alerts.readAll", systemImage: "envelope.open") { Task { await model.readAll() } }
                    Divider()
                    if canManage { ChainAlertsRunButton(alerts: model) }
                    Button("alerts.settings.title", systemImage: "slider.horizontal.3") { settingsOpen = true }
                } label: {
                    Image(systemName: "line.3.horizontal.decrease")
                }
                .accessibilityLabel(Text("alerts.filter"))
            }
        }
        .onChange(of: model.openOnly) { Task { await model.load() } }
        .refreshable { await model.load() }
        .task { await model.load() }
        .sheet(isPresented: $settingsOpen) {
            NavigationStack {
                ChainAlertSettingsScreen(canManage: canManage)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("action.close", systemImage: "xmark") { settingsOpen = false }
                        }
                    }
            }
        }
    }
}

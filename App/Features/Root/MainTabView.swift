import EponaKit
import SwiftUI

/// The tabs this person's role opens, on the system Liquid Glass tab bar (every tab with its
/// label). Owners and managers of a business that sells at its stands only (`channels.online`
/// false on `/v1/chain/today`) get the stand layout: בית · עובדים · רישום מכירה · מלאי · עוד
/// (`Capabilities.standTabs`); everyone else the role's tabs (`Capabilities.tabs`); stand
/// employees keep their station tabs. The bar minimizes on scroll; its bottom accessory carries
/// the live status (offline queue, open shift).
struct MainTabView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    let scope: BusinessScope
    @State private var tab: AppTab = .more
    /// The stand layout, remembered per business so the right bar shows at launch.
    @State private var standMode: Bool
    /// A barbershop's layout, remembered the same way.
    @State private var salonMode: Bool
    /// A push's screen that isn't a tab, shown over the tabs with its own navigation.
    @State private var routeSheet: DeepLink?
    @State private var followed = false
    /// How often each tab was tapped again: a new number opens the tab at its first screen.
    @State private var resets: [AppTab: Int] = [:]

    init(scope: BusinessScope) {
        self.scope = scope
        _standMode = State(initialValue: StandLayoutMemory.get(scope.businessID))
        _salonMode = State(initialValue: StandLayoutMemory.salon(scope.businessID))
    }

    var body: some View {
        let caps = app.session.capabilities
        let salon = salonMode && caps.calendars
        let stand = !salon && standMode && caps.standLayoutEligible
        Group {
            if caps.calendarOnly || salon {
                calendarTabs
                    .tabBarMinimizeBehavior(.onScrollDown)
            } else if stand {
                // No bottom accessory here: the stand layout's own sale tab shows the shift, and a
                // floating pill over the control center hid the alerts under it.
                standTabs(caps)
            } else if caps.employee {
                employeeTabs(caps)
            } else {
                roleTabs(caps)
                    .tabBarMinimizeBehavior(.onScrollDown)
                    .tabViewBottomAccessory {
                        StatusAccessory(pos: scope.pos, sells: caps.sell)
                    }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            // The big red alert (unread critical alerts, and the bell's transfer suggestions as
            // the smart transfer card), above the content of every tab.
            if !StoreShots.active, !caps.calendarOnly {
                UrgentAlertsBanner(model: scope.urgent, inbox: scope.inbox)
            }
        }
        .onAppear {
            let tabs = salon ? [.calendar, .more] : stand ? caps.standTabs : caps.tabs
            // A link that waited for the sign-in already chose the tab.
            if !followed { tab = tabs.first ?? .more }
            // App Store screenshots (`scripts/app-store-screenshots.sh`): `-EponaTab sale` opens
            // that tab at launch when this person has it.
            if let raw = UserDefaults.standard.string(forKey: "EponaTab"),
               let pick = AppTab(rawValue: raw), tabs.contains(pick) {
                tab = pick
            }
        }
        .onChange(of: app.pendingRoute, initial: true) { _, route in
            guard let route else { return }
            app.pendingRoute = nil
            followed = true
            follow(route, tabs: salon ? [.calendar, .more] : stand ? caps.standTabs : caps.tabs)
        }
        .sheet(item: $routeSheet) { route in
            NavigationStack {
                DeepLinkDestination(route: route, scope: scope)
                    // Links inside an opened screen (סגירת יום → history → a close).
                    .navigationDestination(for: ControlRoute.self) { next in
                        ControlDestination(route: next, scope: scope)
                    }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("action.close", systemImage: "xmark") { routeSheet = nil }
                        }
                    }
            }
        }
        .onChange(of: scope.chain.today?.showsOnline) { _, online in
            guard let online else { return }
            let next = !online && caps.standLayoutEligible
            guard next != standMode else { return }
            standMode = next
            StandLayoutMemory.set(next, for: scope.businessID)
            tab = (next ? caps.standTabs : caps.tabs).first ?? .more
        }
        .task {
            // Which layout: the chain's channels (stand-only businesses get the stand bar).
            if !salonMode, caps.standLayoutEligible, scope.chain.today == nil { await scope.chain.load() }
        }
        .task {
            // Which Business entries the business switched on (More), once per business.
            await scope.hub.load()
        }
        .task {
            // A barbershop gets its calendar layout, every other type the stands' (by its type).
            guard caps.calendars, !caps.employee, await scope.hub.loadType() else { return }
            let next = caps.salonLayout(type: scope.hub.type)
            guard next != salonMode else { return }
            salonMode = next
            StandLayoutMemory.setSalon(next, for: scope.businessID)
            tab = next ? .calendar : (standMode && caps.standLayoutEligible ? caps.standTabs : caps.tabs).first ?? .more
            if !next, caps.standLayoutEligible, scope.chain.today == nil { await scope.chain.load() }
        }
        .task(id: app.session.offline) {
            // Started without a network: the offline look goes by itself when it's back.
            await app.session.watchOffline()
        }
        .task {
            // The bell's unread count, every minute while the app is open.
            if !caps.calendarOnly { await scope.inbox.watchUnread() }
        }
        .task(id: scenePhase == .active) {
            // The big red alert, every 30 s while the app is in front.
            if scenePhase == .active, !caps.calendarOnly { await scope.urgent.watch() }
        }
        .task {
            // Badges for managers: pending supply requests and photos to review.
            if caps.stallManager, !salonMode {
                if caps.reviewProofs { await scope.ops.loadProofs() }
                if caps.ops { await scope.ops.loadBoard() }
            }
        }
    }


    // MARK: push taps

    /// A tab when the route is one (the control center is the home tab), else the screen over
    /// the tabs; without that tab (another role) the notification centre.
    private func follow(_ route: DeepLink, tabs: [AppTab]) {
        // A link followed from an opened screen: that screen leaves, else it covers the tab.
        routeSheet = nil
        switch route {
        case .controlCenter:
            if tabs.contains(.today) { tab = .today } else { routeSheet = .notifications }
        case .station:
            if tabs.contains(.station) { tab = .station } else { routeSheet = .notifications }
        case .stationClose:
            if tabs.contains(.closeDay) { tab = .closeDay } else { routeSheet = .notifications }
        case .performance where tabs.contains(.me): tab = .me
        case .mySales where tabs.contains(.wallet): tab = .wallet
        case .calendar:
            if tabs.contains(.calendar) { tab = .calendar } else { routeSheet = .notifications }
        case .opsHub:
            if tabs.contains(.ops) { tab = .ops } else { routeSheet = .notifications }
        case .sell:
            if tabs.contains(.sale) { tab = .sale } else if tabs.contains(.pos) { tab = .pos } else { routeSheet = route }
        case .orders:
            if tabs.contains(.orders) { tab = .orders } else { routeSheet = route }
        case .stockHub:
            if tabs.contains(.stock) { tab = .stock } else { routeSheet = route }
        case .transferAlert(let from, let to):
            // The suggestion's card on the urgent alert above the current tab.
            Task { await scope.urgent.focus(from: from, to: to) }
        default:
            routeSheet = route
        }
    }

    // MARK: a barbershop, and a barber

    private var calendarTabs: some View {
        TabView(selection: $tab) {
            Tab(value: AppTab.calendar) { AppointmentsView().siteTab(tab: .calendar, resets) }
            Tab(value: AppTab.more) { MoreView(scope: scope, salon: true).siteTab(tab: .more, resets) }
        }
        .siteTabBar(SiteTabBar(items: [
            .init(tab: .calendar, key: "calendar", title: "tab.calendar", symbol: "calendar"),
            .init(tab: .more, key: "more", title: "tab.more", symbol: "ellipsis", badge: scope.inbox.unread),
        ], selection: $tab) { again in resets[again, default: 0] += 1 })
    }

    // MARK: the stand layout

    private func standTabs(_ caps: Capabilities) -> some View {
        let tabs = caps.standTabs
        return TabView(selection: $tab) {
            Tab(value: AppTab.today) {
                ChainTodayView(model: scope.chain).siteTab(tab: .today, resets)
            }
            if tabs.contains(.employees) {
                Tab(value: AppTab.employees) { EmployeesTab(scope: scope).siteTab(tab: .employees, resets) }
            }
            if tabs.contains(.sale) {
                Tab(value: AppTab.sale) { SaleEntryView(model: scope.pos, proofs: scope.proofs).siteTab(tab: .sale, resets) }
            }
            if tabs.contains(.stock) {
                Tab(value: AppTab.stock) { StockHubView(scope: scope).siteTab(tab: .stock, resets) }
            }
            Tab(value: AppTab.more) { MoreView(scope: scope, standMode: true).siteTab(tab: .more, resets) }
        }
        .siteTabBar(SiteTabBar(items: standItems(tabs), selection: $tab) { again in
            // A sale half filled in stays; the other tabs go back to their first screen.
            if again != .sale { resets[again, default: 0] += 1 }
        })
        // The requests' badge on עוד (managers who answer them), every minute.
        .task {
            guard caps.isOwner || caps.manageOps || caps.manageStaff else { return }
            while !Task.isCancelled {
                await scope.officeTickets.load()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    private func standItems(_ tabs: [AppTab]) -> [SiteTabBar<AppTab>.Item] {
        let all: [SiteTabBar<AppTab>.Item] = [
            .init(tab: .today, key: "today", title: "stand.tab.home", symbol: "house"),
            .init(tab: .employees, key: "employees", title: "stand.tab.employees", symbol: "person.2"),
            .init(tab: .sale, key: "sale", title: "stand.tab.sell", symbol: "plus.circle", raised: true),
            .init(tab: .stock, key: "stock", title: "stand.tab.stock", symbol: "shippingbox"),
            // The site's one count: requests nobody answered yet.
            .init(tab: .more, key: "more", title: "stand.tab.more", symbol: "ellipsis", badge: scope.officeTickets.unread),
        ]
        return all.filter { tabs.contains($0.tab) || $0.tab == .more }
    }

    // MARK: a stand employee

    /// The site's bar on `/station`: הדוכן שלי · ביצועים · מכירה · ארנק · סגירת קופה.
    private func employeeTabs(_ caps: Capabilities) -> some View {
        TabView(selection: $tab) {
            Tab(value: AppTab.station) {
                StationHomeView(model: scope.station, scope: scope).siteTab(tab: .station, resets)
            }
            Tab(value: AppTab.me) { MeView(model: scope.station, scope: scope).siteTab(tab: .me, resets) }
            if caps.sell {
                Tab(value: AppTab.pos) {
                    SaleEntryView(model: scope.pos, proofs: scope.proofs, station: scope).siteTab(tab: .pos, resets)
                }
            }
            Tab(value: AppTab.wallet) { WalletView(model: scope.station, scope: scope).siteTab(tab: .wallet, resets) }
            Tab(value: AppTab.closeDay) { StationCloseTab(station: scope.station, scope: scope).siteTab(tab: .closeDay, resets) }
        }
        .siteTabBar(SiteTabBar(items: employeeItems(caps), selection: $tab) { again in
            // A sale or a close half filled in stays; the other tabs go back to their first screen.
            if again != .pos, again != .closeDay { resets[again, default: 0] += 1 }
        })
    }

    private func employeeItems(_ caps: Capabilities) -> [SiteTabBar<AppTab>.Item] {
        let all: [SiteTabBar<AppTab>.Item] = [
            .init(tab: .station, key: "station", title: "ws.tab.station", symbol: "house", badge: stationBadge),
            .init(tab: .me, key: "me", title: "ws.tab.performance", symbol: "trophy"),
            .init(tab: .pos, key: "pos", title: "ws.tab.sell", symbol: "plus.circle", raised: true),
            .init(tab: .wallet, key: "wallet", title: "ws.tab.wallet", symbol: "banknote"),
            .init(tab: .closeDay, key: "close", title: "ws.tab.close", symbol: "lock"),
        ]
        return all.filter { $0.tab != .pos || caps.sell }
    }

    // MARK: the role's tabs

    /// The station tab's badge, summed in steps (one long expression is too slow for the type checker).
    private var stationBadge: Int {
        let awaiting: Int = scope.station.requests.filter(\.awaitingReceipt).count
        let tickets: Int = scope.stationTickets.unread
        let confirm: Int = scope.receipt.receipt?.awaitingConfirmation == true ? 1 : 0
        let incoming: Int = scope.receipt.receipt?.incoming.count ?? 0
        return awaiting + tickets + confirm + incoming
    }

    private func roleTabs(_ caps: Capabilities) -> some View {
        let tabs = caps.tabs
        return TabView(selection: $tab) {
            if tabs.contains(.today) {
                Tab("tab.today", systemImage: "square.grid.2x2", value: AppTab.today) {
                    ChainTodayView(model: scope.chain)
                }
                .badge(scope.chain.openAlerts.count)
            }
            if tabs.contains(.ops) {
                Tab("tab.ops", systemImage: "person.2.badge.gearshape", value: AppTab.ops) {
                    OpsHubView(model: scope.ops, handovers: scope.handovers, competitions: scope.competitions)
                }
                .badge((scope.ops.board?.header.pendingRequests ?? 0) + (scope.ops.proofSummary?.toReview ?? 0))
            }
            if tabs.contains(.orders) {
                Tab("tab.orders", systemImage: "shippingbox", value: AppTab.orders) {
                    OrdersBoardView(model: scope.orders)
                }
                .badge(scope.orders.openCount)
            }
            if tabs.contains(.pos) {
                Tab("tab.pos", systemImage: "cart", value: AppTab.pos) {
                    PosView(model: scope.pos, proofs: scope.proofs)
                }
            }
            if tabs.contains(.insights) {
                Tab("tab.insights", systemImage: "sparkles", value: AppTab.insights) {
                    InsightsHubView(scope: scope)
                }
            }
            Tab("tab.more", systemImage: "ellipsis.circle", value: AppTab.more) {
                MoreView(scope: scope)
            }
        }
    }
}

private extension View {
    /// A tab of the site's bar: the system's own bar hidden, back at the start when tapped again.
    func siteTab(tab: AppTab, _ resets: [AppTab: Int]) -> some View {
        id(resets[tab, default: 0]).toolbarVisibility(.hidden, for: .tabBar)
    }
}

/// Which tab bar a business got last time (not sensitive: a layout choice), so the stand bar
/// shows at launch without waiting for `/v1/chain/today`.
enum StandLayoutMemory {
    private static func key(_ business: UUID) -> String { "layout.stand.\(business.uuidString)" }

    static func get(_ business: UUID) -> Bool {
        UserDefaults.standard.bool(forKey: key(business))
    }

    static func salon(_ business: UUID) -> Bool {
        UserDefaults.standard.bool(forKey: "layout.hair.\(business.uuidString)")
    }

    static func setSalon(_ on: Bool, for business: UUID) {
        UserDefaults.standard.set(on, forKey: "layout.hair.\(business.uuidString)")
    }

    static func set(_ on: Bool, for business: UUID) {
        UserDefaults.standard.set(on, forKey: key(business))
    }
}

/// The tab bar's accessory: what's waiting to sync and the shift, at a glance. Inline when the
/// bar is minimized.
struct StatusAccessory: View {
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    @Environment(AppModel.self) private var app
    let pos: PosModel
    let sells: Bool

    var body: some View {
        HStack(spacing: Space.s2) {
            if app.session.offline || pos.pending > 0 {
                BrandIcon("icloud.and.arrow.up")
                    .foregroundStyle(BrandColor.warning)
                Text("status.pending \(pos.pending)")
                    .lineLimit(1)
            } else {
                LiveDot()
                Text(app.session.business?.name ?? "")
                    .lineLimit(1)
            }
            if placement != .inline, sells {
                Spacer()
                if pos.shiftOpen {
                    Label("status.onShift", systemImage: "clock.badge.checkmark")
                        .labelStyle(.titleAndIcon)
                        .foregroundStyle(BrandColor.success)
                } else {
                    Label("status.offShift", icon: "clock")
                        .foregroundStyle(BrandColor.inkMuted)
                }
            }
        }
        .font(.footnote.weight(.semibold))
        .padding(.horizontal, Space.s4)
        .task(id: pos.pending) {
            if pos.pending > 0 { await pos.flush() }
        }
    }
}

import EponaKit
import SwiftUI
import UserNotifications

/// More: the notification centre, stands and alerts, the Business sections (Sales, Operations,
/// Marketing, Finance: only what the role opens and the business switched on), screens that
/// didn't fit the tab bar (the till for owners and managers), the seller's extras, the business
/// switcher and settings.
struct MoreView: View {
    @Environment(AppModel.self) private var app
    let scope: BusinessScope
    /// The stand layout: the managers' stall screens and insights live here (not in the bar).
    var standMode = false
    /// A barbershop (or a barber): the barbers and revenue, none of the stands' screens.
    var salon = false
    @State private var till = false
    @State private var bell = false
    /// Sales or receipt photos still waiting to sync: signing out would delete them.
    @State private var unsent = 0

    var body: some View {
        let caps = app.session.capabilities
        NavigationStack {
            List {
                if !caps.calendarOnly { Section {
                    Button {
                        bell = true
                    } label: {
                        HStack {
                            Label("more.notifications", systemImage: "bell.badge")
                            Spacer()
                            if scope.inbox.unread > 0 {
                                Text(String(scope.inbox.unread))
                                    .font(.caption.weight(.bold))
                                    .monospacedDigit()
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(BrandColor.danger, in: .capsule)
                                    .foregroundStyle(.white)
                            }
                        }
                    }
                    if caps.chain, !salon {
                        NavigationLink(value: Route.stands) { Label("more.stands", systemImage: "map") }
                        NavigationLink(value: Route.alerts) { Label("chain.alerts", systemImage: "exclamationmark.bubble") }
                    }
                } }
                if salon, caps.manageStaff || caps.payments {
                    Section("barbers.section") {
                        if caps.manageStaff {
                            NavigationLink { BarbersView() } label: { Label("barbers.title", systemImage: "person.2") }
                        }
                        if caps.calendars, caps.payments {
                            NavigationLink { StaffRevenueView() } label: { Label("revenue.title", systemImage: "banknote") }
                        }
                    }
                }
                // "יום עבודה": the day's operations where an owner looks for them, like the web's
                // "עוד" (open the day, close the day, transfers between stands).
                if standMode, !caps.employee, caps.supply || caps.profit || caps.ops {
                    Section("more.day") {
                        if caps.supply {
                            NavigationLink(value: ControlRoute.openDay(worker: nil, branch: nil)) {
                                Label("control.openDay", systemImage: "shippingbox.and.arrow.backward")
                            }
                        }
                        if caps.profit {
                            NavigationLink(value: ControlRoute.dayEnd) {
                                Label("control.dayEnd", systemImage: "checkmark.seal")
                            }
                        }
                        if caps.ops {
                            NavigationLink(value: ControlRoute.transfers) {
                                Label("more.transfers", systemImage: "arrow.left.arrow.right")
                            }
                        }
                        // "דיווחי מלאי" (waste / returns / short deliveries to approve) and the
                        // employees' sale-correction requests, each with the number waiting.
                        if caps.supply {
                            NavigationLink(value: ControlRoute.stockReports) { StockReportsMoreLabel() }
                        }
                        if caps.manageOps {
                            NavigationLink(value: ControlRoute.saleCorrections) { SaleCorrectionsMoreLabel() }
                        }
                        // "בקשות": the employees' requests, for whoever answers them.
                        if caps.isOwner || caps.manageOps || caps.manageStaff {
                            NavigationLink(value: Route.requests) {
                                HStack {
                                    Label("tickets.inboxTitle", systemImage: "text.bubble")
                                    Spacer()
                                    if scope.officeTickets.unread > 0 {
                                        Text(String(scope.officeTickets.unread))
                                            .font(.caption.weight(.bold))
                                            .monospacedDigit()
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1)
                                            .background(BrandColor.gallop, in: .capsule)
                                            .foregroundStyle(BrandColor.onGallop)
                                    }
                                }
                            }
                        }
                    }
                }
                if standMode, !caps.standOverflow.isEmpty {
                    Section {
                        if caps.standOverflow.contains(.ops) {
                            NavigationLink(value: Route.ops) { Label("tab.ops", systemImage: "person.2.badge.gearshape") }
                        }
                        if caps.standOverflow.contains(.insights) {
                            NavigationLink(value: Route.insights) { Label("tab.insights", systemImage: "sparkles") }
                        }
                    }
                }
                // The team: "קהילת הצוות" (everyone's feed), "משמרות" (the stands' week of shifts:
                // `ops:read` to look, `ops:manage` to plan) and "שותפים" (the business's owners and
                // partner invites, owners only).
                if !caps.employee, !caps.calendarOnly {
                    Section("more.team") {
                        NavigationLink(value: Route.team) {
                            Label("team.title", systemImage: "person.3")
                        }
                        if caps.ops, !salon {
                            NavigationLink(value: Route.shifts) {
                                Label("shifts.title", systemImage: "calendar.badge.clock")
                            }
                        }
                        if caps.isOwner {
                            NavigationLink(value: Route.partners) {
                                Label("partners.title", systemImage: "person.2.badge.key")
                            }
                        }
                    }
                }
                if !caps.calendarOnly { HubSections(scope: scope) }
                if !standMode, !salon, caps.overflow.contains(.pos) {
                    Section {
                        Button { till = true } label: { Label("more.till", systemImage: "cart") }
                    }
                }
                // Branch totals (`/v1/pos/summary`) are for managers; employees have their own tab.
                if caps.sell && !caps.employee && !salon {
                    Section("more.stand") {
                        NavigationLink(value: Route.sales) { Label("pos.mySales", systemImage: "list.bullet.rectangle") }
                    }
                }
                // "עזרה": the learning center (the web's /learn), for everyone but stand employees.
                if !caps.employee, !salon {
                    Section("more.help") {
                        NavigationLink {
                            LearnCenterScreen()
                        } label: {
                            Label("more.learn.title", systemImage: "graduationcap")
                        }
                    }
                }
                Section {
                    NavigationLink(value: Route.settings) { Label("more.settings", systemImage: "gearshape") }
                        .accessibilityIdentifier("more.settings")
                }
                Section {
                    Button("more.signOut", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                        Task {
                            // Send what's waiting first; sign out only when nothing would be lost,
                            // or after the person confirms losing it.
                            if scope.pos.pending > 0 { await scope.pos.flush() }
                            if scope.proofs.pending > 0 { await scope.proofs.flush() }
                            let left = scope.pos.pending + scope.proofs.pending
                            if left > 0 { unsent = left } else { await app.signOut() }
                        }
                    }
                    .confirmationDialog(
                        Text("more.signOutUnsent.title"),
                        isPresented: Binding(get: { unsent > 0 }, set: { if !$0 { unsent = 0 } }),
                        titleVisibility: .visible
                    ) {
                        Button("more.signOutUnsent.confirm", role: .destructive) {
                            unsent = 0
                            Task { await app.signOut() }
                        }
                        Button("action.cancel", role: .cancel) { unsent = 0 }
                    } message: {
                        Text("more.signOutUnsent.body \(unsent)")
                    }
                }
            }
            .navigationTitle(Text("tab.more"))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { BusinessSwitcherButton() }
                if !caps.calendarOnly { ToolbarItem(placement: .topBarTrailing) { BellButton() } }
            }
            .navigationDestination(for: ControlRoute.self) { route in
                ControlDestination(route: route, scope: scope)
            }
            .navigationDestination(for: HubEntry.self) { entry in
                HubDestination(entry: entry, scope: scope)
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .stands: StandsMapView(model: scope.chain).task { await scope.chain.load() }
                case .alerts: AlertsView(model: scope.alerts)
                case .sales: MySalesList(model: scope.pos)
                case .settings: SettingsView()
                case .deleteAccount: AccountDeletionView()
                case .ops: OpsHubView(model: scope.ops, handovers: scope.handovers, competitions: scope.competitions, embedded: true)
                case .insights: InsightsHubView(scope: scope, embedded: true)
                case .goals: GoalSettingsScreen()
                case .partners: PartnersView()
                case .requests: TicketListView(area: .office)
                case .shifts: ShiftBoardView()
                case .team: TeamFeedView()
                }
            }
            // The till for owners and managers (it doesn't fit their tab bar): a full sheet with its
            // own navigation, swiped away when done.
            .sheet(isPresented: $bell) {
                NavigationStack {
                    NotificationCenterView(scope: scope)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("action.close", systemImage: "xmark") { bell = false }
                            }
                        }
                }
            }
            .sheet(isPresented: $till) {
                PosView(model: scope.pos, proofs: scope.proofs)
                    .presentationDetents([.large])
            }
            .navigationDestination(for: ChainTodayView.Route.self) { route in
                if case .stand(let id) = route {
                    StandDetailView(model: StandDetailModel(api: app.api, branchID: id))
                }
            }
        }
    }

    enum Route: Hashable {
        case stands, alerts, sales, settings, deleteAccount
        case ops, insights
        /// The owner's daily goals (Settings → יעדים יומיים).
        case goals
        /// "שותפים": the business's owners and partner invites (owners only).
        case partners
        /// "בקשות": the employees' requests (owners, `ops:manage`, `staff:manage`).
        case requests
        /// "משמרות": the week's shifts by stand (`ops:read`; planning `ops:manage`).
        case shifts
        /// "קהילת הצוות": the team feed (everyone but stand employees, who open it from the station).
        case team
    }
}

/// Settings: language (the system's per-app language page), Face ID, notifications, the web
/// office for account settings, deleting the account in the app, the privacy policy, and (debug
/// builds) the environment and flags.
struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var environment = Preferences.environment
    @State private var billing: AppleBillingOut?

    var body: some View {
        Form {
            Section {
                if let user = app.session.me?.user {
                    LabeledContent("settings.name") { Text(user.name) }
                    LabeledContent("settings.email") { Text(user.email).environment(\.layoutDirection, .leftToRight) }
                }
                if let business = app.session.business {
                    LabeledContent("settings.business") { Text(business.name) }
                    LabeledContent("settings.role") { Text(MembershipRoleCopy.name(business.role)) }
                }
            }
            Section {
                Button("settings.language", systemImage: "globe") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                Toggle(isOn: Binding(get: { app.lock.enabled }, set: { app.lock.setEnabled($0) })) {
                    Label(AppLock.biometry == .faceID ? LocalizedStringKey("settings.faceID") : LocalizedStringKey("settings.touchID"),
                          systemImage: AppLock.biometry == .faceID ? "faceid" : "touchid")
                }
                .disabled(!AppLock.canLock)
                Button("settings.notifications", systemImage: app.push.authorized ? "bell.badge.fill" : "bell") {
                    Task { await app.push.registerIfAllowed() }
                }
                .disabled(!app.flags.businessAppPush)
            } footer: {
                Text(app.flags.businessAppPush ? LocalizedStringKey("settings.pushHint") : LocalizedStringKey("settings.pushSoon"))
            }
            if app.flags.businessAppPush && app.push.authorized {
                PushTestSection()
            }
            // "ההעדפות שלי": what reaches me and how (channels, my alert number, quiet hours).
            Section {
                NavigationLink {
                    NotificationPrefsScreen()
                } label: {
                    Label("notifications.prefs.title", systemImage: "slider.horizontal.3")
                }
            } footer: {
                Text("notifications.prefs.settingsHint")
            }
            // The business's own settings, for whoever may change them (also in More's sections).
            if !app.session.capabilities.employee,
               app.session.capabilities.isOwner || app.session.capabilities.manageOps
                || app.session.capabilities.permissions.contains("payments:manage") {
                Section("settings.business") {
                    if app.session.capabilities.isOwner || app.session.capabilities.manageOps {
                        NavigationLink {
                            OpsSettingsScreen()
                        } label: {
                            IconLabel(title: HubCopy.title(.opsSettings), symbol: HubCopy.symbol(.opsSettings))
                        }
                    }
                    if app.session.capabilities.isOwner || app.session.capabilities.permissions.contains("payments:manage") {
                        NavigationLink {
                            ProofSettingsScreen()
                        } label: {
                            IconLabel(title: HubCopy.title(.proofSettings), symbol: HubCopy.symbol(.proofSettings))
                        }
                    }
                }
            }
            BusinessPlanLink(billing: billing)
            // The business's presence: branding, WhatsApp, the app builder (WP6).
            PresenceSettingsSection()
            // "My goal today" for each worker or stand (`ops:manage`, like the web's /ops/settings).
            if app.session.capabilities.manageOps, !app.session.capabilities.employee {
                Section {
                    NavigationLink(value: MoreView.Route.goals) {
                        Label("goals.title", systemImage: "target")
                    }
                } footer: {
                    Text("goals.settingsHint")
                }
            }
            Section {
                // Profile, password, sign-in phone, 2FA and the businesses: native (WP5).
                NavigationLink {
                    AccountSettingsScreen()
                } label: {
                    Label("settings.account", systemImage: "person.crop.circle")
                }
                NavigationLink(value: MoreView.Route.deleteAccount) {
                    Label("settings.deleteAccount", systemImage: "person.crop.circle.badge.minus")
                        .foregroundStyle(BrandColor.danger)
                }
            } footer: {
                Text("settings.deleteHint")
            }
            Section {
                Button("settings.rateApp", systemImage: "star.bubble") { app.rating.openFromSettings() }
                    .accessibilityIdentifier("settings.rateApp")
            } footer: {
                Text("settings.rateAppHint")
            }
            Section {
                Link(destination: app.environment.privacyURL(locale: .current)) {
                    Label("settings.privacy", systemImage: "hand.raised")
                }
            }
            Section {
                LabeledContent("settings.version") {
                    Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                }
            }
            #if DEBUG
            DeveloperSection(environment: $environment)
            #endif
        }
        .navigationTitle(Text("more.settings"))
        .task {
            if app.session.capabilities.managePlan { billing = try? await app.api.send(API.getAppleBilling()) }
        }
    }
}

#if DEBUG
/// Debug builds: switch environment (takes effect on the next launch) and flip the flags of the
/// screens that wait on API work.
struct DeveloperSection: View {
    @Environment(AppModel.self) private var app
    @Binding var environment: AppEnvironment

    var body: some View {
        Section("Developer") {
            Picker("Environment", selection: $environment) {
                ForEach(AppEnvironment.allCases, id: \.self) { Text(verbatim: $0.rawValue).tag($0) }
            }
            .onChange(of: environment) { _, env in Preferences.setEnvironment(env) }
            flag("Business-app push", \.businessAppPush)
        }
    }

    private func flag(_ title: String, _ path: WritableKeyPath<FeatureFlags, Bool>) -> some View {
        Toggle(isOn: Binding(
            get: { app.flags[keyPath: path] },
            set: { value in
                var flags = app.flags
                flags[keyPath: path] = value
                app.setFlags(flags)
            })) {
            Text(verbatim: title)
        }
    }
}
#endif

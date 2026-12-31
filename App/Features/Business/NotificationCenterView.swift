import EponaKit
import SwiftUI
import UserNotifications

/// The notification centre: the staff bell (`/v1/ops/notifications`: rule alerts, transfer
/// suggestions, digests, exports ready), the chain's open alerts, and the pushes this device
/// received. A notification that points at a screen the app has opens it.
struct NotificationCenterView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Environment(\.dismiss) private var dismiss
    let scope: BusinessScope
    @State private var delivered: [Delivered] = []
    @State private var confirming: NotificationOut?

    struct Delivered: Identifiable, Hashable {
        let id: String
        let title: String
        let body: String
        let date: Date
    }

    private var inbox: InboxModel { scope.inbox }

    var body: some View {
        let caps = app.session.capabilities
        let allowed = Set(scope.hub.sections(caps).flatMap { $0.entries })
        SitePage(title: Text("bellCenter.title")) {
            SiteSections {
                if let problem = inbox.problem {
                    ProblemBanner(error: problem) { Task { await inbox.load() } }
                        .sitePlain()
                }
                Section {
                    if inbox.loaded && inbox.items.isEmpty {
                        Text("bellCenter.empty").foregroundStyle(BrandColor.inkMuted)
                    }
                    if !inbox.loaded {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                    ForEach(inbox.items) { item in
                        // The same mapper as a tapped push (`DeepLink`): control routes (an
                        // employee, the closes, the photos queue) open here; the control center
                        // and the tabs switch the app's tab.
                        let route = DeepLink.route(forWebPath: item.url)
                        VStack(alignment: .leading, spacing: Space.s2) {
                        Group {
                            switch route.presentation {
                            case .push where Self.opens(route, allowed: allowed):
                                NavigationLink(value: route) { NoticeRow(item: item) }.buttonStyle(.plain)
                            case .tab:
                                Button {
                                    app.pendingRoute = route
                                    dismiss()
                                } label: { NoticeRow(item: item) }
                                .buttonStyle(.plain)
                            default:
                                NoticeRow(item: item)
                            }
                        }
                        if let action = item.action, action.kind == .transfer, action.alertId != nil, caps.manageShop {
                            // The bell's one-tap action: the alert's transfer, after a confirmation.
                            HStack {
                                Spacer()
                                if inbox.acted.contains(item.id) {
                                    Label("bellCenter.transferDone", icon: "checkmark.circle.fill")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(BrandColor.success)
                                } else {
                                    Button {
                                        confirming = item
                                    } label: {
                                        HStack(spacing: Space.s1) {
                                            if inbox.acting == item.id { ProgressView().controlSize(.small) } else { BrandIcon("arrow.left.arrow.right") }
                                            Text(verbatim: action.label(fmt.locale))
                                        }
                                    }
                                    .buttonStyle(.brandPrimary)
                                    .controlSize(.small)
                                    .disabled(inbox.acting != nil)
                                }
                            }
                        }
                        }
                        .simultaneousGesture(TapGesture().onEnded { Task { await inbox.markRead(item) } })
                    }
                } header: {
                    Text("bellCenter.staff")
                }
                if caps.chain && !scope.alerts.alerts.filter({ !$0.resolved }).isEmpty {
                    Section("chain.alerts") {
                        ForEach(scope.alerts.alerts.filter { !$0.resolved }.prefix(20)) { alert in
                            HStack(spacing: Space.s2) {
                                    AlertRow(alert: alert)
                                    Button { Task { await scope.alerts.resolve(alert) } } label: { BrandIcon("checkmark").frame(minWidth: 44, minHeight: 44) }
                                        .buttonStyle(.plain)
                                        .foregroundStyle(BrandColor.success)
                                        .accessibilityLabel(Text("alert.resolve"))
                                }
                                .sitePlain()
                        }
                    }
                }
                Section("notifications.received") {
                    if delivered.isEmpty {
                        Text("notifications.none").foregroundStyle(BrandColor.inkMuted)
                    }
                    ForEach(delivered) { n in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(n.title).font(.body.weight(.semibold))
                                Spacer()
                                Text(fmt.clock(n.date)).font(.caption).foregroundStyle(BrandColor.inkMuted)
                            }
                            Text(n.body).font(.subheadline).foregroundStyle(BrandColor.inkMuted)
                        }
                    }
                }
                // "ההעדפות שלי" (the web's notification page keeps them next to the list).
                Section {
                    NavigationLink {
                        NotificationPrefsScreen()
                    } label: {
                        Label("notifications.prefs.title", icon: "slider.horizontal.3")
                    }
                    .buttonStyle(SiteRowStyle())
                } footer: {
                    Text("notifications.prefs.settingsHint")
                }
            }
        }
        .confirmationDialog(
            "bellCenter.transferConfirm",
            isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
            titleVisibility: .visible, presenting: confirming
        ) { item in
            Button(item.action?.label(fmt.locale) ?? "") { Task { await inbox.transfer(item) } }
            Button("action.cancel", role: .cancel) {}
        } message: { item in
            Text(item.body(fmt.locale) ?? item.title(fmt.locale))
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("bellCenter.markAll", systemImage: "checkmark.circle") { Task { await inbox.markAllRead() } }
                    .disabled(inbox.unread == 0)
            }
        }
        .navigationDestination(for: HubEntry.self) { entry in
            HubDestination(entry: entry, scope: scope)
        }
        .navigationDestination(for: DeepLink.self) { route in
            DeepLinkDestination(route: route, scope: scope)
        }
        .navigationDestination(for: ControlRoute.self) { route in
            ControlDestination(route: route, scope: scope)
        }
        .refreshable { await load(caps) }
        .task { await load(caps) }
    }

    /// A hub screen opens only when this person's role and the business's layout have it.
    private static func opens(_ route: DeepLink, allowed: Set<HubEntry>) -> Bool {
        if case .hub(let entry) = route { return allowed.contains(entry) }
        return true
    }

    private func load(_ caps: Capabilities) async {
        await inbox.load()
        if caps.chain { await scope.alerts.load() }
        let notes = await UNUserNotificationCenter.current().deliveredNotifications()
        delivered = notes.map {
            Delivered(id: $0.request.identifier, title: $0.request.content.title, body: $0.request.content.body, date: $0.date)
        }
        .sorted { $0.date > $1.date }
    }
}

/// One staff notification: severity dot, title, body, time; unread in bold.
struct NoticeRow: View {
    @Environment(\.fmt) private var fmt
    let item: NotificationOut

    var body: some View {
        HStack(alignment: .top, spacing: Space.s3) {
            Circle()
                .fill(item.read ? Color.clear : StatusTone.severity(item.severity).color)
                .overlay(Circle().strokeBorder(StatusTone.severity(item.severity).color, lineWidth: 1.5))
                .frame(width: 10, height: 10)
                .padding(.top, 5)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(item.title(fmt.locale))
                        .font(item.read ? .body : .body.weight(.semibold))
                        .foregroundStyle(BrandColor.ink)
                    Spacer()
                    Text(fmt.dateTime(item.createdAt)).font(.caption).foregroundStyle(BrandColor.inkMuted)
                }
                if let body = item.body(fmt.locale), !body.isEmpty {
                    Text(body).font(.subheadline).foregroundStyle(BrandColor.inkMuted).lineLimit(3)
                }
                if let branch = item.branch, !branch.isEmpty {
                    Label(branch, systemImage: "storefront")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(BrandColor.inkMuted)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(item.read ? Text("") : Text("bellCenter.unreadOne"))
    }
}

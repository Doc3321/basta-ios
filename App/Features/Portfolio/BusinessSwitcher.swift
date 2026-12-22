import EponaKit
import SwiftUI

/// The business switcher in every screen's toolbar: the current business's icon; tap for the
/// portfolio sheet. `POST /v1/auth/switch-business`, then everything reloads for that business.
struct BusinessSwitcherButton: View {
    @Environment(AppModel.self) private var app
    @Environment(Theme.self) private var theme
    @State private var open = false

    var body: some View {
        Button { open = true } label: {
            HStack(spacing: Space.s2) {
                if let path = theme.logoPath {
                    RemoteImage(path: path, size: 26)
                } else {
                    Image(systemName: "building.2")
                }
                if app.session.businesses.count > 1 {
                    Image(systemName: "chevron.down").font(.caption2.weight(.bold))
                }
            }
        }
        .accessibilityLabel(Text("switcher.label \(app.session.business?.name ?? "")"))
        .sheet(isPresented: $open) { PortfolioSheet() }
    }
}

/// Every business this account owns or manages, today (`GET /v1/portfolio`), plus the plain
/// memberships from `/me`.
struct PortfolioSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Environment(\.dismiss) private var dismiss
    @State private var switching: String?
    @State private var outcome: AppModel.SwitchOutcome = .done

    var body: some View {
        let portfolio = app.scope?.portfolio
        NavigationStack {
            List {
                if let p = portfolio?.portfolio {
                    Section {
                        HStack {
                            MetricTile(title: "portfolio.salesToday", value: fmt.money(p.salesTodayAgorot))
                            MetricTile(title: "portfolio.ordersToday", value: String(p.ordersToday))
                        }
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                    }
                }
                Section {
                    SwitchProblem(outcome: outcome)
                    ForEach(app.session.businesses) { b in
                        let figures = portfolio?.portfolio?.businesses.first { $0.id == b.id }
                        Button {
                            Task {
                                switching = b.slug
                                outcome = await app.switchBusiness(b.slug)
                                switching = nil
                                if case .done = outcome { dismiss() }
                            }
                        } label: {
                            HStack(spacing: Space.s3) {
                                RemoteImage(path: API.portfolioLogoPath(b.id), size: 40)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(b.name).font(.body.weight(.semibold)).foregroundStyle(BrandColor.ink)
                                    if let f = figures {
                                        Text("portfolio.line \(fmt.money(f.salesTodayAgorot)) \(f.ordersWaiting)")
                                            .font(.footnote)
                                            .foregroundStyle(BrandColor.inkMuted)
                                    } else {
                                        Text(MembershipRoleCopy.name(b.role)).font(.footnote).foregroundStyle(BrandColor.inkMuted)
                                    }
                                }
                                Spacer()
                                if switching == b.slug {
                                    ProgressView()
                                } else if b.id == app.session.business?.id {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint)
                                }
                                if let alerts = figures?.alertsOpen, alerts > 0 {
                                    Text(String(alerts))
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 6)
                                        .background(BrandColor.danger, in: .capsule)
                                        .accessibilityLabel(Text("stand.alerts \(alerts)"))
                                }
                            }
                        }
                        .disabled(switching != nil)
                    }
                } footer: {
                    if let hidden = portfolio?.portfolio?.hidden, hidden > 0 {
                        Text("portfolio.hidden \(hidden)")
                    }
                }
                // "התחבר לעסק קיים" (WP5); a new business is opened on the web only (3.1.1).
                Section {
                    NavigationLink {
                        LinkBusinessScreen()
                    } label: {
                        Label("portfolio.link.title", systemImage: "link.badge.plus")
                    }
                } footer: {
                    Text("portfolio.link.rowHint")
                }
            }
            .navigationTitle(Text("portfolio.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.close", systemImage: "xmark") { dismiss() }
                }
            }
            .task { await portfolio?.load() }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Why the business didn't change: sales still waiting on the phone, or the API's answer.
struct SwitchProblem: View {
    let outcome: AppModel.SwitchOutcome

    var body: some View {
        switch outcome {
        case .done:
            EmptyView()
        case .unsent(let count):
            Label("switcher.unsent \(count)", systemImage: "icloud.and.arrow.up")
                .font(.subheadline)
                .foregroundStyle(BrandColor.danger)
                .fixedSize(horizontal: false, vertical: true)
        case .failed(let error):
            ProblemBanner(error: error)
        }
    }
}

enum MembershipRoleCopy {
    static func name(_ role: String) -> LocalizedStringResource {
        switch role {
        case "owner": "role.owner"
        case "manager": "role.manager"
        default: "role.staff"
        }
    }
}

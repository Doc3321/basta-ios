import EponaKit
import QuickLook
import SwiftUI

// Shared pieces of the Business hub screens: the entry titles and symbols, status badges, the
// "edit on the web" link, the PDF / file row (QuickLook + share sheet), and the bell.

enum HubCopy {
    static func title(_ entry: HubEntry) -> LocalizedStringResource {
        switch entry {
        case .quotes: "hub.quotes"
        case .subscriptions: "hub.subscriptions"
        case .giftCards: "hub.giftCards"
        case .waOrdering: "hub.waOrdering"
        case .transfers: "hub.transfers"
        case .supplySplit: "hub.supplySplit"
        case .factors: "hub.factors"
        case .rules: "hub.rules"
        case .stallToday: "hub.stallToday"
        case .menu: "hub.menu"
        case .stock: "hub.stock"
        case .markdowns: "hub.markdowns"
        case .ordering: "hub.ordering"
        case .decisions: "hub.decisions"
        case .broadcasts: "hub.broadcasts"
        case .campaigns: "hub.campaigns"
        case .invoices: "hub.invoices"
        case .exports: "hub.exports"
        case .audit: "hub.audit"
        case .stands: "hub.stands"
        case .profit: "hub.profit"
        case .discounts: "hub.discounts"
        case .supplierOrder: "hub.supplierOrder"
        case .accountant: "hub.accountant"
        case .dayEnd: "hub.dayEnd"
        case .reach: "hub.reach"
        case .preorders: "hub.preorders"
        case .opsSettings: "hub.opsSettings"
        case .proofSettings: "hub.proofSettings"
        case .deliveries: "hub.deliveries"
        case .production: "hub.production"
        case .shopShifts: "hub.shopShifts"
        case .shopWorkers: "hub.shopWorkers"
        case .shopSetup: "hub.shopSetup"
        case .catalog: "catalog.title"
        case .payments: "hub.payments"
        case .compare: "hub.compare"
        case .staff: "hub.staff"
        }
    }

    static func symbol(_ entry: HubEntry) -> String {
        switch entry {
        case .quotes: "doc.text.magnifyingglass"
        case .subscriptions: "repeat"
        case .giftCards: "giftcard"
        case .waOrdering: "message"
        case .transfers: "arrow.left.arrow.right"
        case .supplySplit: "square.split.diagonal.2x2"
        case .factors: "chart.xyaxis.line"
        case .rules: "slider.horizontal.3"
        case .stallToday: "mappin.and.ellipse"
        case .menu: "square.grid.3x2"
        case .stock: "shippingbox"
        case .markdowns: "tag"
        case .ordering: "shippingbox.and.arrow.backward"
        case .decisions: "lightbulb"
        case .broadcasts: "megaphone"
        case .campaigns: "calendar.badge.clock"
        case .invoices: "doc.plaintext"
        case .exports: "square.and.arrow.down.on.square"
        case .audit: "list.bullet.clipboard"
        case .stands: "storefront"
        case .profit: "chart.line.uptrend.xyaxis"
        case .discounts: "percent"
        case .supplierOrder: "truck.box"
        case .accountant: "tablecells"
        case .dayEnd: "speaker.wave.2"
        case .reach: "qrcode"
        case .preorders: "bag"
        case .opsSettings: "slider.horizontal.below.rectangle"
        case .proofSettings: "checkmark.shield"
        case .deliveries: "truck.box"
        case .production: "list.bullet.clipboard"
        case .shopShifts: "clock"
        case .shopWorkers: "person.2.badge.gearshape"
        case .shopSetup: "plus.square.on.square"
        case .catalog: "shippingbox.circle"
        case .payments: "creditcard"
        case .compare: "chart.bar.xaxis"
        case .staff: "person.2.badge.key"
        }
    }

    static func section(_ section: HubSection) -> LocalizedStringResource {
        switch section {
        case .sales: "hub.section.sales"
        case .operations: "hub.section.operations"
        case .marketing: "hub.section.marketing"
        case .finance: "hub.section.finance"
        case .team: "hub.section.team"
        }
    }
}

/// The More tab's Business sections: Sales, Operations, Marketing, Finance, only what the role
/// opens and the business switched on.
struct HubSections: View {
    @Environment(AppModel.self) private var app
    let scope: BusinessScope

    var body: some View {
        let caps = app.session.capabilities
        ForEach(scope.hub.sections(caps)) { group in
            Section {
                ForEach(group.entries) { entry in
                    NavigationLink(value: entry) {
                        IconLabel(title: HubCopy.title(entry), symbol: HubCopy.symbol(entry))
                    }
                }
            } header: {
                Text(HubCopy.section(group.section))
            }
        }
    }
}

/// The screen behind a hub entry (More's navigation and the bell's links).
struct HubDestination: View {
    let entry: HubEntry
    let scope: BusinessScope

    var body: some View {
        switch entry {
        case .quotes: QuotesView(model: scope.quotes)
        case .subscriptions: SubscriptionsView(model: scope.subscriptions)
        case .giftCards: GiftCardsView(model: scope.giftCards)
        case .waOrdering: WaOrderingView(model: scope.waOrdering)
        case .transfers: TransfersView(model: scope.transfers)
        case .supplySplit: SupplySplitView(model: scope.supplySplit)
        case .factors: FactorsView(model: scope.factors)
        case .rules: RulesView(model: scope.rules)
        case .stallToday: StallTodayView(model: scope.stallToday)
        case .menu: MenuEditorView(model: scope.menu)
        case .stock: StockView(model: scope.stock)
        case .markdowns: MarkdownsView(model: scope.markdowns)
        case .ordering: SupplyOrderingView(model: scope.ordering)
        case .decisions: DecisionsView(model: scope.decisions)
        case .broadcasts: BroadcastsView(model: scope.broadcasts)
        case .campaigns: CampaignsView(model: scope.campaigns, broadcasts: scope.broadcasts)
        case .invoices: InvoicesView(model: scope.invoices)
        case .exports: ExportsView(model: scope.exports)
        case .audit: AuditLogView(model: scope.audit)
        case .stands: StandsManagerScreen()
        case .profit: ProfitCalculatorScreen()
        case .discounts: DiscountsReportScreen()
        case .supplierOrder: SupplierOrderScreen()
        case .accountant: AccountantScreen()
        case .dayEnd: DayVoiceScreen()
        case .reach: StandReachScreen()
        case .preorders: PreordersScreen()
        case .opsSettings: OpsSettingsScreen()
        case .proofSettings: ProofSettingsScreen()
        case .deliveries: DeliveriesScreen()
        case .production: ProductionScreen()
        case .shopShifts: ShopShiftsScreen()
        case .shopWorkers: ShopWorkersScreen()
        case .shopSetup: ShopSetupScreen()
        case .catalog: ShopCatalogScreen()
        case .payments: PaymentsTabsScreen()
        case .compare: ChainCompareScreen()
        case .staff: OfficeStaffScreen()
        }
    }
}

extension Tone {
    var color: Color {
        switch self {
        case .neutral: BrandColor.inkMuted
        case .info: BrandColor.info
        case .success: BrandColor.success
        case .warning: BrandColor.warning
        case .danger: BrandColor.danger
        }
    }
}

/// A status capsule ("Sent", "Failed"), coloured by tone; never colour alone (the text says it).
struct ToneBadge: View {
    let text: Text
    let tone: Tone

    var body: some View {
        text
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, Space.s2)
            .padding(.vertical, 3)
            .background(tone.color.opacity(0.14), in: .capsule)
            .foregroundStyle(tone.color)
    }
}

/// "Advanced editing is on the web": opens the office page in the browser.
struct WebEditLink: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    let entry: HubEntry
    var title: LocalizedStringResource = "hub.openOnWeb"

    var body: some View {
        Button {
            openURL(app.environment.officeWeb.appendingPathComponent(entry.webPath))
        } label: {
            Label {
                Text(title)
            } icon: {
                Image(systemName: "safari")
            }
        }
    }
}

/// Downloads a file (PDF or export) on tap, then previews it with QuickLook; the preview's own
/// share button and a ShareLink next to it hand it on.
struct FilePreviewButton: View {
    let title: LocalizedStringResource
    var symbol = "doc.richtext"
    let load: @MainActor () async -> URL?
    @State private var url: URL?
    @State private var preview: URL?
    @State private var loading = false

    var body: some View {
        HStack(spacing: Space.s3) {
            Button {
                Task {
                    loading = true
                    if url == nil { url = await load() }
                    loading = false
                    preview = url
                }
            } label: {
                HStack(spacing: Space.s2) {
                    if loading { ProgressView().controlSize(.small) } else { Image(systemName: symbol) }
                    Text(title)
                }
            }
            .buttonStyle(.brandSecondary)
            .disabled(loading)
            if let url {
                ShareLink(item: url) {
                    BrandIcon("square.and.arrow.up")
                }
                .buttonStyle(.brandSecondary)
                .accessibilityLabel(Text("action.share"))
            }
        }
        .quickLookPreview($preview)
    }
}

/// The bell: unread count from `/v1/ops/notifications/unread` (polled by the tab view), opens
/// the notification centre as a sheet.
struct BellButton: View {
    @Environment(AppModel.self) private var app
    /// The home's own round bell; elsewhere it sits in the navigation bar, which draws the count.
    var round = false
    /// In the site's top bar the round bell stands without its circle.
    var plain = false
    @State private var open = false

    var body: some View {
        let unread = app.scope?.inbox.unread ?? 0
        Group {
            if round, plain {
                Button { open = true } label: {
                    BrandIcon("bell").font(.sans(20))
                        .foregroundStyle(BrandColor.ink)
                        .frame(width: 44, height: 44)
                        .overlay(alignment: .topTrailing) {
                            if unread > 0 { CountBadge(count: unread).offset(x: 4, y: 0) }
                        }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
            } else if round {
                Button { open = true } label: {
                    BrandIcon("bell").font(.sans(19))
                        .frame(width: 48, height: 48)
                }
                .buttonStyle(.brandRound)
                .overlay(alignment: .topTrailing) {
                    if unread > 0 { CountBadge(count: unread).offset(x: 4, y: -2).allowsHitTesting(false) }
                }
            } else {
                Button { open = true } label: { BrandIcon("bell") }
                    .badge(unread)
            }
        }
        .accessibilityLabel(Text("bellCenter.title"))
        .accessibilityValue(Text("bellCenter.unread \(unread)"))
        .sheet(isPresented: $open) {
            if let scope = app.scope {
                NavigationStack {
                    NotificationCenterView(scope: scope)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("action.close", systemImage: "xmark") { open = false }
                            }
                        }
                }
            }
        }
    }
}

/// A labelled number for the hub screens' summary rows.
struct StatPill: View {
    let title: LocalizedStringKey
    let value: String
    var tone: Tone = .neutral

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(BrandColor.inkMuted)
            Text(value)
                .font(.headline)
                .monospacedDigit()
                .foregroundStyle(tone == .neutral ? BrandColor.ink : tone.color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.s3)
        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.md))
        .overlay(RoundedRectangle(cornerRadius: Radius.md).strokeBorder(BrandColor.line, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

extension Fmt {
    /// "04/10" for a business day.
    func day(_ day: LocalDate) -> String { Bidi.ltr(JerusalemTime.shortDate(day)) }

    /// "04/10 09:30" on the Jerusalem clock.
    func dateTime(_ date: Date) -> String {
        Bidi.ltr(JerusalemTime.shortDate(JerusalemTime.day(of: date)) + " " + JerusalemTime.clock(date))
    }
}

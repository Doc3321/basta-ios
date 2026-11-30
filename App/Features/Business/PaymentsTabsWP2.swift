import Charts
import EponaKit
import SwiftUI

// The payments screen's tabs (web `business/payments/PaymentsScreen.tsx`): Sales
// (`sales/SalesPanel.tsx` + `LeaderboardDialog.tsx`), the payments ledger, Coupons
// (`sales/CouponsPanel.tsx`) and Settings (`PaymentSettingsPanel.tsx`). The coach packages tabs
// (products, client packages) are not part of this app.

enum PaymentsTab: String, CaseIterable, Identifiable {
    case sales, ledger, coupons, settings
    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .sales: "payments.tab.sales"
        case .ledger: "payments.tab.ledger"
        case .coupons: "payments.tab.coupons"
        case .settings: "payments.tab.settings"
        }
    }
}

struct PaymentsTabsScreen: View {
    @Environment(AppModel.self) private var app
    @State private var tab: PaymentsTab = .sales
    @State private var ledger: PaymentsLedgerModel?
    @State private var sales: SalesSummaryModel?
    @State private var coupons: CouponsModel?

    var body: some View {
        content
            .safeAreaInset(edge: .top, spacing: 0) {
                Picker("payments.tab.label", selection: $tab) {
                    ForEach(PaymentsTab.allCases) { t in Text(t.title).tag(t) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, Space.s4)
                .padding(.vertical, Space.s2)
            }
            .navigationTitle(Text("payments.title"))
            .task(id: tab) { await open(tab) }
    }

    @ViewBuilder
    private var content: some View {
        switch tab {
        case .sales:
            if let sales { SalesTabView(model: sales) } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
        case .ledger:
            if let ledger { PaymentsLedgerView(model: ledger) } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
        case .coupons:
            if let coupons { CouponsTabView(model: coupons) } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
        case .settings:
            PaymentSettingsTabView()
        }
    }

    /// Each tab's model is made on first open and loaded then.
    private func open(_ tab: PaymentsTab) async {
        switch tab {
        case .sales:
            if sales == nil {
                let m = SalesSummaryModel(api: app.api)
                sales = m
                await m.load()
            }
        case .ledger:
            if ledger == nil {
                let m = PaymentsLedgerModel(api: app.api)
                ledger = m
                await m.load()
            }
        case .coupons:
            if coupons == nil {
                let m = CouponsModel(api: app.api)
                coupons = m
                await m.load()
            }
        case .settings:
            break
        }
    }
}

// MARK: sales

struct SalesTabView: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: SalesSummaryModel
    @State private var board: ChallengeStat?

    var body: some View {
        List {
            Section {
                Picker("sales.dashboard.range", selection: $model.days) {
                    ForEach(SalesSummaryModel.ranges, id: \.self) { d in Text("sales.dashboard.days \(d)").tag(d) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
            }
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }.listRowBackground(Color.clear)
            }
            if let s = model.summary {
                kpis(s)
                if s.payments == 0 && s.challenges.isEmpty {
                    EmptyState(title: "sales.dashboard.emptyTitle", message: "sales.dashboard.emptyBody", symbol: "chart.line.uptrend.xyaxis")
                        .listRowBackground(Color.clear)
                } else {
                    byDay(s)
                    byProduct(s)
                }
                if !s.challenges.isEmpty { challenges(s) }
                if !s.coupons.isEmpty { usedCoupons(s) }
            } else if model.problem == nil {
                ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Backdrop())
        .refreshable { await model.load() }
        .onChange(of: model.days) { _, _ in Task { await model.load() } }
        .sheet(item: $board) { c in
            NavigationStack { LeaderboardSheet(model: model, challenge: c) }
        }
    }

    private func kpis(_ s: SalesOut) -> some View {
        Section {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: Space.s3), GridItem(.flexible())], spacing: Space.s3) {
                kpi("sales.dashboard.gross", fmt.money(s.grossAgorot), Text("sales.dashboard.payments \(s.payments)"))
                kpi("sales.dashboard.net", fmt.money(s.netAgorot), Text("sales.dashboard.fees \(fmt.money(s.platformFeesAgorot))"))
                kpi("sales.dashboard.mrr", fmt.money(s.mrrAgorot), Text("sales.dashboard.subscriptions \(s.activeSubscriptions)"))
                kpi("sales.dashboard.discounts", fmt.money(s.discountsAgorot), Text("sales.dashboard.buyers \(s.buyers)"))
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        }
    }

    private func kpi(_ title: LocalizedStringKey, _ value: String, _ footer: Text) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            StatPill(title: title, value: value)
            footer.font(.caption2).foregroundStyle(BrandColor.inkMuted).padding(.horizontal, Space.s1)
        }
    }

    private func byDay(_ s: SalesOut) -> some View {
        Section("sales.dashboard.byDay") {
            Chart(s.byDay, id: \.day) { p in
                BarMark(x: .value("day", JerusalemTime.start(of: p.day), unit: .day),
                        y: .value("ils", Double(p.revenueAgorot) / 100))
                    .foregroundStyle(BrandColor.meadow)
            }
            .frame(height: 160)
            .environment(\.timeZone, JerusalemTime.zone)
            .accessibilityLabel(Text("sales.dashboard.byDayLabel"))
        }
    }

    private func byProduct(_ s: SalesOut) -> some View {
        Section("sales.dashboard.byProduct") {
            ForEach(Array(s.byProduct.enumerated()), id: \.offset) { _, p in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.name)
                        if let kind = p.kind { Text(Self.kind(kind)).font(.caption).foregroundStyle(BrandColor.inkMuted) }
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(fmt.money(p.revenueAgorot)).monospacedDigit()
                        Text("sales.dashboard.sold \(p.count)").font(.caption).foregroundStyle(BrandColor.inkMuted)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func challenges(_ s: SalesOut) -> some View {
        Section("sales.dashboard.challenges") {
            ForEach(s.challenges) { c in
                VStack(alignment: .leading, spacing: Space.s2) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.name).font(.body.weight(.semibold))
                            if let start = c.startsOn, let end = c.endsOn {
                                Text("sales.dashboard.dates \(fmt.day(start)) \(fmt.day(end))").font(.caption).foregroundStyle(BrandColor.inkMuted)
                            }
                        }
                        Spacer()
                        ToneBadge(text: Text(fmt.money(c.revenueAgorot)), tone: .success)
                    }
                    ProgressView(value: Double(c.participants), total: Double(max(c.capacity ?? c.participants, 1))) {
                        if let cap = c.capacity {
                            Text("sales.dashboard.of \(c.participants) \(cap)").font(.caption)
                        } else {
                            Text("sales.dashboard.participantsCount \(c.participants)").font(.caption)
                        }
                    }
                    .tint(BrandColor.meadow)
                    Button { board = c } label: { IconLabel(title: "sales.dashboard.leaderboard", symbol: "trophy") }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                }
                .padding(.vertical, Space.s1)
            }
        }
    }

    private func usedCoupons(_ s: SalesOut) -> some View {
        Section("sales.dashboard.coupons") {
            ForEach(s.coupons, id: \.code) { c in
                HStack {
                    Text(verbatim: c.code).font(.body.monospaced()).environment(\.layoutDirection, .leftToRight)
                    Spacer()
                    Text("sales.dashboard.codeLine \(c.redeemed) \(fmt.money(c.discountAgorot))").font(.caption).foregroundStyle(BrandColor.inkMuted)
                }
            }
        }
    }

    static func kind(_ k: String) -> LocalizedStringResource {
        switch k {
        case "package": "sales.kind.package"
        case "membership": "sales.kind.membership"
        case "challenge": "sales.kind.challenge"
        default: "sales.kind.oneOff"
        }
    }
}

/// A challenge's leaderboard (staff see full names) and how points are scored.
private struct LeaderboardSheet: View {
    @Environment(\.dismiss) private var dismiss
    let model: SalesSummaryModel
    let challenge: ChallengeStat

    var body: some View {
        List {
            if let b = model.board {
                Section {
                    if b.standings.isEmpty {
                        Text("sales.leaderboard.empty").foregroundStyle(BrandColor.inkMuted)
                    }
                    ForEach(Array(b.standings.enumerated()), id: \.offset) { _, s in
                        HStack(spacing: Space.s3) {
                            Text(verbatim: "\(s.rank)").font(.headline).monospacedDigit().frame(minWidth: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.name)
                                Text("sales.leaderboard.days \(s.daysActive)").font(.caption).foregroundStyle(BrandColor.inkMuted)
                            }
                            Spacer()
                            Text("sales.leaderboard.points \(s.points)").monospacedDigit()
                        }
                        .accessibilityElement(children: .combine)
                    }
                } header: {
                    Text("sales.leaderboard.participants \(b.participants)")
                }
                if !b.points.isEmpty {
                    Section("sales.leaderboard.rules") {
                        ForEach(b.points.keys.sorted(), id: \.self) { key in
                            HStack {
                                Text(Self.rule(key))
                                Spacer()
                                Text(verbatim: "\(b.points[key] ?? 0)").monospacedDigit()
                            }
                        }
                    }
                }
            } else if model.loadingBoard {
                ProgressView().frame(maxWidth: .infinity)
            } else if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.leaderboard(challenge) } }
            }
        }
        .navigationTitle(Text(challenge.name))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("action.close") { dismiss() } }
        }
        .task { await model.leaderboard(challenge) }
    }

    static func rule(_ key: String) -> LocalizedStringResource {
        switch key {
        case "meal": "sales.leaderboard.rule.meal"
        case "workout": "sales.leaderboard.rule.workout"
        case "weigh_in": "sales.leaderboard.rule.weighIn"
        case "check_in": "sales.leaderboard.rule.checkIn"
        default: "sales.leaderboard.rule.other"
        }
    }
}

// MARK: coupons

struct CouponsTabView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    let model: CouponsModel
    @State private var editing: CouponSheetItem?

    struct CouponSheetItem: Identifiable {
        let id = UUID()
        let coupon: CouponOut?
    }

    private var canManage: Bool {
        let caps = app.session.capabilities
        return caps.isOwner || caps.permissions.contains("payments:manage")
    }

    var body: some View {
        List {
            Section {
                Text("sales.coupons.intro").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
            }
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }.listRowBackground(Color.clear)
            }
            if let coupons = model.coupons {
                if coupons.isEmpty {
                    EmptyState(title: "sales.coupons.emptyTitle", message: "sales.coupons.emptyBody", symbol: "ticket")
                        .listRowBackground(Color.clear)
                }
                ForEach(coupons) { c in
                    Button {
                        if canManage { editing = CouponSheetItem(coupon: c) }
                    } label: {
                        row(c)
                    }
                    .buttonStyle(.plain)
                }
            } else if model.problem == nil {
                ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Backdrop())
        .refreshable { await model.load() }
        .toolbar {
            if canManage {
                ToolbarItem(placement: .primaryAction) {
                    Button("sales.coupons.new", systemImage: "plus") { editing = CouponSheetItem(coupon: nil) }
                }
            }
        }
        .sheet(item: $editing) { item in
            NavigationStack { CouponSheet(model: model, coupon: item.coupon) }
        }
    }

    private func row(_ c: CouponOut) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: c.code)
                    .font(.body.monospaced().weight(.semibold))
                    .environment(\.layoutDirection, .leftToRight)
                    .foregroundStyle(BrandColor.ink)
                Text(usage(c)).font(.caption).foregroundStyle(BrandColor.inkMuted)
                if let name = model.productName(c.productIds?.first) {
                    Text(name).font(.caption).foregroundStyle(BrandColor.inkMuted)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(value(c)).font(.headline).monospacedDigit().foregroundStyle(BrandColor.ink)
                if c.active == false { ToneBadge(text: Text("sales.coupons.inactive"), tone: .neutral) }
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private func value(_ c: CouponOut) -> LocalizedStringResource {
        if let pct = c.percentOff { return "sales.coupons.percentOff \(pct)" }
        return "sales.coupons.amountOff \(fmt.money(c.amountOffAgorot ?? 0))"
    }

    private func usage(_ c: CouponOut) -> String {
        let used = c.maxRedemptions.map { String(localized: "sales.coupons.redeemedOf \(c.redeemed) \($0)") }
            ?? String(localized: "sales.coupons.redeemed \(c.redeemed)")
        guard let until = c.expiresOn else { return used }
        return used + " · " + String(localized: "sales.coupons.until \(fmt.day(until))")
    }
}

/// Create or edit a coupon: code, percent or amount, uses, expiry, product, on/off.
private struct CouponSheet: View {
    @Environment(\.dismiss) private var dismiss
    let model: CouponsModel
    let coupon: CouponOut?
    @State private var code = ""
    @State private var byPercent = true
    @State private var value = ""
    @State private var maxUses = ""
    @State private var expires: LocalDate?
    @State private var productId: UUID?
    @State private var active = true
    @State private var codeError = false
    @State private var valueError = false
    @State private var filled = false

    var body: some View {
        Form {
            Section {
                TextField("sales.coupons.code", text: Binding(get: { code }, set: { code = String($0.uppercased().prefix(40)) }))
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .environment(\.layoutDirection, .leftToRight)
            } footer: {
                Text(codeError ? LocalizedStringKey("sales.coupons.errorCode") : LocalizedStringKey("sales.coupons.codeHint"))
                    .foregroundStyle(codeError ? BrandColor.danger : BrandColor.inkMuted)
            }
            Section {
                Picker("sales.coupons.type", selection: $byPercent) {
                    Text("sales.coupons.percent").tag(true)
                    Text("sales.coupons.amount").tag(false)
                }
                .pickerStyle(.segmented)
                TextField(byPercent ? LocalizedStringKey("sales.coupons.percent") : LocalizedStringKey("sales.coupons.amount"), text: $value)
                    .keyboardType(byPercent ? .numberPad : .decimalPad)
                    .monospacedDigit()
            } footer: {
                if valueError { Text("sales.coupons.errorValue").foregroundStyle(BrandColor.danger) }
            }
            Section {
                TextField("sales.coupons.max", text: Binding(get: { maxUses }, set: { maxUses = QuoteBuilderRules.digits($0, max: 6) }))
                    .keyboardType(.numberPad)
                Toggle("sales.coupons.hasExpiry", isOn: WP2Time.isSet($expires, fallback: JerusalemTime.adding(days: 30, to: JerusalemTime.today())))
                if expires != nil {
                    DatePicker("sales.coupons.expires", selection: WP2Time.binding($expires), displayedComponents: .date)
                        .environment(\.timeZone, JerusalemTime.zone)
                }
                Picker("sales.coupons.products", selection: $productId) {
                    Text("sales.coupons.allProducts").tag(UUID?.none)
                    ForEach(model.products) { p in Text(p.name).tag(UUID?.some(p.id)) }
                }
                Toggle("sales.coupons.active", isOn: $active)
            } footer: {
                Text("sales.coupons.maxHint")
            }
            if let problem = model.problem {
                ProblemBanner(error: problem).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
        }
        .navigationTitle(coupon == nil ? Text("sales.coupons.newTitle") : Text("sales.coupons.editTitle"))
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(model.saving)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    Task { await save() }
                } label: {
                    if model.saving { ProgressView() } else { Text("action.save") }
                }
                .disabled(model.saving)
            }
        }
        .onAppear(perform: fill)
    }

    private func fill() {
        guard !filled else { return }
        filled = true
        guard let c = coupon else { return }
        code = c.code
        byPercent = c.amountOffAgorot == nil
        value = c.amountOffAgorot.map { MoneyInput.text($0) } ?? c.percentOff.map(String.init) ?? ""
        maxUses = c.maxRedemptions.map(String.init) ?? ""
        expires = c.expiresOn
        productId = c.productIds?.first
        active = c.active ?? true
    }

    private func save() async {
        let clean = code.trimmingCharacters(in: .whitespaces)
        let percent = byPercent ? CouponRules.validPercent(value) : nil
        let amount = byPercent ? nil : Money.parse(value)
        codeError = !CouponRules.validCode(clean)
        valueError = byPercent ? percent == nil : (amount ?? 0) <= 0
        guard !codeError, !valueError else { return }
        let uses = Int(maxUses).flatMap { $0 > 0 ? $0 : nil }
        let body = CouponIn(
            code: clean, percentOff: percent, amountOffAgorot: amount, maxRedemptions: uses,
            expiresOn: expires, productIds: productId.map { [$0] } ?? [], active: active)
        if await model.save(body, coupon: coupon?.id) { dismiss() }
    }
}

// MARK: settings

/// What the web's payment settings say: Epona's fee on online payments (with an example and this
/// month's fees), online card payments' state, and getting paid in person.
struct PaymentSettingsTabView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @State private var summary: RevenueSummary?

    /// Epona's fee on online payments (`payments/providers.py DEFAULT_PLATFORM_FEE_BPS`).
    static let feeBps = 150

    var body: some View {
        let example = 10_000
        let fee = (example * Self.feeBps + 5_000) / 10_000
        List {
            Section {
                Text(verbatim: Bidi.ltr("1.5%")).font(.largeTitle.weight(.bold)).monospacedDigit()
                Text("payments.settings.feeBody")
                Text("payments.settings.feeExample \(fmt.money(example)) \(fmt.money(fee)) \(fmt.money(example - fee))")
                Text("payments.settings.feeManual")
                Text("payments.settings.feeRefund")
                if let s = summary {
                    Text("payments.settings.feeThisMonth \(fmt.money(s.feesAgorot)) \(fmt.money(s.grossAgorot))")
                        .font(.caption)
                        .foregroundStyle(BrandColor.inkMuted)
                }
            } header: {
                Text("payments.settings.feeTitle")
            } footer: {
                Text("payments.settings.feeSubtitle")
            }
            Section("payments.settings.providerTitle") {
                ToneBadge(text: Text("payments.settings.providerDemo"), tone: .warning)
                Text("payments.settings.providerBody")
            }
            Section("payments.settings.methodsTitle") {
                Text("payments.settings.methodsBody")
            }
            if app.session.capabilities.isOwner || app.session.capabilities.permissions.contains("payments:manage") {
                Section {
                    NavigationLink {
                        ProofSettingsScreen()
                    } label: {
                        IconLabel(title: "payments.settings.proofSettings", symbol: "checkmark.shield")
                    }
                }
            }
        }
        .font(.subheadline)
        .scrollContentBackground(.hidden)
        .background(Backdrop())
        .task {
            if summary == nil {
                summary = try? await app.api.send(API.getRevenueSummary(start: PaymentsLedgerModel.monthStart(today: JerusalemTime.today())))
            }
        }
    }
}

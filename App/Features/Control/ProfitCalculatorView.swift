import EponaKit
import SwiftUI

/// "מחשבון רווח" from More (owners and `finance:read`): its own model, kept for the screen's life.
struct ProfitCalculatorScreen: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ProfitCalculatorHost(api: app.api)
    }
}

private struct ProfitCalculatorHost: View {
    @State private var model: ProfitModel
    @State private var assistant: ProfitAssistantModel
    @State private var entries: ProfitEntriesModel

    init(api: APIClient) {
        _model = State(initialValue: ProfitModel(api: api))
        _assistant = State(initialValue: ProfitAssistantModel(api: api))
        _entries = State(initialValue: ProfitEntriesModel(api: api))
    }

    var body: some View { ProfitCalculatorView(model: model, assistant: assistant, entries: entries) }
}

/// מחשבון רווח (the web's `ProfitCalculator.tsx`): first the simple summary (הכנסות בפועל, עלות
/// זרים, שכר עובדים, בונוסים, הוצאות נוספות, רווח נקי; never VAT), the "מחירון" and "שכר יומי"
/// sheets, then what each unit costs, what it sells for and what stays in the pocket after
/// goods, waste, workers, bonuses and expenses. A period (היום · 7
/// ימים · 30 ימים · החודש), the stand when there is more than one, the period's other costs
/// (counted, not saved); the hero "נשאר בכיס" with per unit and margin; "איך זה מחושב" step by
/// step; a notice when products have no cost; each product with its numbers and, for
/// `shop:manage`, its cost field; each stand when there is more than one.
struct ProfitCalculatorView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Bindable var model: ProfitModel
    /// "עוזר חכם למחשבון" (`shop:manage`, managers of every stand).
    let assistant: ProfitAssistantModel
    /// "משכורות והוצאות שהוספת".
    let entries: ProfitEntriesModel
    @State private var sheet: SetupSheet?
    @State private var confirmReset = false

    enum SetupSheet: String, Identifiable {
        case prices, wages
        var id: String { rawValue }
    }

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        let canCost = app.session.capabilities.manageShop
        List {
            Section {
                Text("control.profit.subtitle")
                    .font(.subheadline)
                    .foregroundStyle(BrandColor.inkMuted)
                    .listRowBackground(Color.clear)
            }
            if canCost && assistant.visible {
                Section {
                    ProfitAssistantCard(model: assistant) { Task { await model.load() } }
                }
            }
            filters
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }
                    .listRowBackground(Color.clear)
            }
            if let name = model.savedCost {
                NoticeBanner(text: "control.profit.costSaved \(name)")
                    .listRowBackground(Color.clear)
                    .task(id: name) {
                        try? await Task.sleep(for: .seconds(4))
                        if !Task.isCancelled { model.savedCost = nil }
                    }
            }
            if model.resetDone {
                NoticeBanner(text: "control.profit.resetDone")
                    .listRowBackground(Color.clear)
                    .task {
                        try? await Task.sleep(for: .seconds(4))
                        if !Task.isCancelled { model.resetDone = false }
                    }
            }
            if let d = model.profit {
                if model.isCurrent, let since = d.since {
                    Text("control.profit.since \(fmt.dateTime(since))")
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(BrandColor.inkMuted)
                        .listRowBackground(Color.clear)
                }
                if let s = d.summary { summary(s) }
                if canCost {
                    ProfitEntriesSection(
                        model: entries, start: d.start, end: d.end,
                        defaultDay: model.isCurrent ? d.end : JerusalemTime.today(),
                        stands: model.stands
                    ) { Task { await model.load() } }
                }
                Section {
                    Button { sheet = .prices } label: {
                        Label("control.profit.priceList", systemImage: "tag")
                    }
                    Button { sheet = .wages } label: {
                        Label("control.profit.wages", systemImage: "person.2")
                    }
                    // "אפס מחשבון": the running calculation goes to the history, nothing is deleted.
                    if canCost {
                        Button { confirmReset = true } label: {
                            Label("control.profit.reset", systemImage: "arrow.counterclockwise")
                        }
                        .disabled(model.resetting)
                    }
                }
                Section { tiles(d.totals) }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                Section { hero(d.totals) }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                steps(d)
                if !d.missingCost.isEmpty {
                    Section {
                        Label {
                            Text("control.profit.missing \(d.missingCost.count)")
                        } icon: {
                            Image(systemName: "info.circle.fill").foregroundStyle(BrandColor.info)
                        }
                        .font(.subheadline)
                        .foregroundStyle(BrandColor.ink)
                    }
                }
                Section {
                    if d.products.isEmpty {
                        Text("control.profit.noSales").foregroundStyle(BrandColor.inkMuted)
                    }
                    ForEach(d.products) { p in
                        ProfitProductRow(model: model, product: p, missing: d.missingCost.contains(p.productId),
                                         canCost: canCost, locale: locale)
                    }
                } header: {
                    Text("control.profit.byProduct")
                }
                if d.stands.count > 1 {
                    Section {
                        ForEach(d.stands) { s in standRow(s) }
                    } header: {
                        Text("control.profit.byStand")
                    }
                }
                if !model.history.isEmpty {
                    ProfitHistorySection(history: model.history)
                }
            } else if model.problem == nil {
                ProgressView().frame(maxWidth: .infinity, minHeight: 240)
                    .listRowBackground(Color.clear)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Backdrop())
        .navigationTitle(Text("hub.profit"))
        .refreshable {
            await model.load()
            await model.loadHistory()
            if canCost { await assistant.load() }
        }
        .task {
            await model.loadBranches()
            await model.loadHistory()
            if canCost { await assistant.load() }
        }
        .confirmationDialog("control.profit.resetTitle", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("control.profit.resetConfirm") { Task { await model.reset() } }
            Button("action.cancel", role: .cancel) {}
        } message: {
            Text("control.profit.resetBody")
        }
        .sheet(item: $sheet) { which in
            NavigationStack {
                ProfitSetupHost(api: app.api, which: which, canEdit: canCost) {
                    Task {
                        await model.load()
                        if canCost { await assistant.load() }
                    }
                }
            }
        }
        // Asks again when the period, the stand or the extra costs change (typing settles first).
        .task(id: model.queryKey) {
            if model.profit != nil { try? await Task.sleep(for: .milliseconds(500)) }
            guard !Task.isCancelled else { return }
            await model.load()
        }
    }

    // MARK: filters

    @ViewBuilder
    private var filters: some View {
        Section {
            // Five periods ("חישוב נוכחי" first): a row of chips rather than a cramped segmented control.
            ProfitPeriodChips(selection: $model.period)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: Space.s1, leading: 0, bottom: Space.s1, trailing: 0))
            if model.stands.count > 1 {
                Picker("control.profit.stand", selection: $model.branch) {
                    Text("control.profit.allStands").tag(UUID?.none)
                    ForEach(model.stands) { b in
                        Text(verbatim: b.name).tag(UUID?.some(b.id))
                    }
                }
            }
            TextField("control.profit.extra", text: $model.extraText)
                .keyboardType(.decimalPad)
                .ltrInput(.leading)
                .monospacedDigit()
        } footer: {
            Text(model.extraInvalid ? LocalizedStringKey("control.profit.costInvalid") : LocalizedStringKey("control.profit.extraHint"))
                .foregroundStyle(model.extraInvalid ? BrandColor.danger : BrandColor.inkMuted)
        }
    }

    static func periodTitle(_ p: ProfitPeriod) -> LocalizedStringResource {
        switch p {
        case .current: "control.profit.period.current"
        case .today: "control.profit.period.today"
        case .week: "control.profit.period.week"
        case .month: "control.profit.period.month"
        case .thisMonth: "control.profit.period.thisMonth"
        }
    }

    // MARK: "סיכום": the simple view, never with VAT

    private func summary(_ s: DaySummaryOut) -> some View {
        Section {
            step("control.profit.sumRevenue", fmt.money(s.revenueAgorot))
            step("control.profit.sumFlowers", fmt.money(-s.flowersAgorot))
            LabeledContent {
                Text(verbatim: fmt.money(-s.wagesAgorot)).monospacedDigit().foregroundStyle(BrandColor.ink)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("control.profit.sumWages").foregroundStyle(BrandColor.inkMuted)
                    if s.workerDays > 0 {
                        Text("control.profit.workerDays \(s.workerDays)").font(.caption).foregroundStyle(BrandColor.inkMuted)
                    }
                }
            }
            .font(.subheadline)
            step("control.profit.sumBonuses", fmt.money(-s.bonusesAgorot))
            step("control.profit.sumExpenses", fmt.money(-s.expensesAgorot))
            VStack(alignment: .leading, spacing: Space.s1) {
                Text("control.profit.sumNet")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(BrandColor.inkMuted)
                Text(verbatim: fmt.money(s.netAgorot))
                    .font(.system(.largeTitle, design: .rounded).weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(s.netAgorot < 0 ? BrandColor.danger : BrandColor.ink)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
            }
            .padding(.vertical, Space.s1)
            .accessibilityElement(children: .combine)
        } header: {
            Text("control.profit.summary")
        } footer: {
            Text("control.profit.summaryHint")
        }
    }

    // MARK: מחזור · עלויות · מע״מ · רווח נקי

    private func tiles(_ t: ProfitTotalsOut) -> some View {
        Grid(horizontalSpacing: Space.s2, verticalSpacing: Space.s2) {
            GridRow {
                ProfitTile(title: "control.profit.tileRevenue", value: fmt.money(t.revenueAgorot))
                ProfitTile(title: "control.profit.tileCosts", value: fmt.money(ProfitLogic.costs(t)))
            }
            GridRow {
                // VAT shows only when the calculation takes it out (it doesn't by default).
                if t.vatAgorot != 0 {
                    ProfitTile(title: "control.profit.tileVat", value: fmt.money(t.vatAgorot))
                }
                ProfitTile(title: "control.profit.tileNet", value: fmt.money(t.netAgorot), negative: t.netAgorot < 0)
            }
        }
    }

    // MARK: "נשאר בכיס"

    private func hero(_ t: ProfitTotalsOut) -> some View {
        Card {
            HStack(spacing: Space.s2) {
                Image(systemName: "banknote")
                    .foregroundStyle(BrandColor.meadow)
                    .accessibilityHidden(true)
                Text("control.profit.net")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(BrandColor.inkMuted)
            }
            Text(verbatim: fmt.money(t.netAgorot))
                .font(.system(.largeTitle, design: .rounded).weight(.bold))
                .monospacedDigit()
                .foregroundStyle(t.netAgorot < 0 ? BrandColor.danger : BrandColor.ink)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Group {
                if let per = t.perUnitAgorot {
                    if let margin = t.marginPct {
                        Text("control.profit.perUnit \(fmt.money(per))") + Text(verbatim: " · ")
                            + Text("control.profit.margin \(NumberText.percent(margin / 100, locale: AppLocale.current))")
                    } else {
                        Text("control.profit.perUnit \(fmt.money(per))")
                    }
                } else {
                    Text("control.profit.noSales")
                }
            }
            .font(.subheadline)
            .foregroundStyle(BrandColor.inkMuted)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: "איך זה מחושב"

    @ViewBuilder
    private func steps(_ d: ProfitOut) -> some View {
        let t = d.totals
        Section {
            step("control.profit.revenue", fmt.money(t.revenueAgorot))
            if ProfitLogic.vatPercent(d.vatBps) > 0 {
                let pct = NumberText.number(ProfitLogic.vatPercent(d.vatBps), locale: AppLocale.current) + "%"
                step("control.profit.vat \(Bidi.ltr(pct))", fmt.money(-t.vatAgorot))
            }
            step("control.profit.goods", fmt.money(-t.goodsAgorot))
            step("control.profit.waste", fmt.money(-t.wasteAgorot))
            step("control.profit.labor", fmt.money(-t.laborAgorot))
            if let bonuses = t.bonusesAgorot, bonuses != 0 {
                step("control.profit.sumBonuses", fmt.money(-bonuses))
            }
            step("control.profit.expenses", fmt.money(-t.expensesAgorot))
            LabeledContent {
                Text(verbatim: fmt.money(t.netAgorot))
                    .font(.body.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(t.netAgorot < 0 ? BrandColor.danger : BrandColor.ink)
            } label: {
                Text("control.profit.net").font(.body.weight(.bold)).foregroundStyle(BrandColor.ink)
            }
        } header: {
            Text("control.profit.how")
        } footer: {
            Text("control.profit.laborHint")
        }
    }

    private func step(_ label: LocalizedStringKey, _ value: String) -> some View {
        LabeledContent {
            Text(verbatim: value).monospacedDigit().foregroundStyle(BrandColor.ink)
        } label: {
            Text(label).foregroundStyle(BrandColor.inkMuted)
        }
        .font(.subheadline)
    }

    // MARK: "לפי דוכן"

    private func standRow(_ s: ProfitStandOut) -> some View {
        HStack(spacing: Space.s3) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: s.name).font(.body.weight(.semibold)).foregroundStyle(BrandColor.ink).lineLimit(1)
                Text("control.profit.standLine \(fmt.money(s.revenueAgorot)) \(s.units)")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(BrandColor.inkMuted)
            }
            Spacer(minLength: Space.s2)
            Text(verbatim: fmt.money(s.netAgorot))
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(s.netAgorot < 0 ? BrandColor.danger : BrandColor.ink)
        }
        .frame(minHeight: 48)
        .accessibilityElement(children: .combine)
    }
}

/// One product: its name ("אין עלות" when it has none), what stays per unit, the line "נמכרו 12 ·
/// מחיר ₪15 · עלות ₪6 · רווח ₪80" (+ waste), and for `shop:manage` its cost field with "שמירה".
private struct ProfitProductRow: View {
    @Environment(\.fmt) private var fmt
    let model: ProfitModel
    let product: ProfitProductOut
    let missing: Bool
    let canCost: Bool
    let locale: String
    @State private var cost: String

    init(model: ProfitModel, product: ProfitProductOut, missing: Bool, canCost: Bool, locale: String) {
        self.model = model
        self.product = product
        self.missing = missing
        self.canCost = canCost
        self.locale = locale
        _cost = State(initialValue: ProfitLogic.costText(product.costAgorot))
    }

    var body: some View {
        let p = product
        let name = p.name(locale: locale)
        let edit = ProfitLogic.costEdit(cost, saved: p.costAgorot)
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s2) {
                Text(verbatim: name).font(.body.weight(.semibold)).foregroundStyle(BrandColor.ink)
                if missing {
                    ToneBadge(text: Text("control.profit.noCost"), tone: .warning)
                }
                Spacer(minLength: Space.s2)
                Group {
                    if let per = p.perUnitAgorot {
                        Text("control.profit.perUnitShort \(fmt.money(per))")
                    } else {
                        Text(verbatim: fmt.money(p.netAgorot))
                    }
                }
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(p.netAgorot < 0 ? BrandColor.danger : BrandColor.ink)
            }
            Group {
                let price = fmt.money(p.avgPriceAgorot ?? p.priceAgorot)
                let unitCost = p.costAgorot.map { fmt.money($0) } ?? "—"
                let net = fmt.money(p.netAgorot)
                let line = Text("control.profit.productLine \(p.units) \(price) \(unitCost) \(net)")
                if p.wasteUnits > 0 {
                    line + Text(verbatim: " · ") + Text("control.profit.wasteLine \(p.wasteUnits)")
                } else {
                    line
                }
            }
            .font(.footnote)
            .monospacedDigit()
            .foregroundStyle(BrandColor.inkMuted)
            if canCost {
                HStack(spacing: Space.s2) {
                    TextField(text: $cost) {
                        Text("control.profit.costLabel \(name)")
                    }
                    .keyboardType(.decimalPad)
                    .ltrInput(.leading)
                    .monospacedDigit()
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel(Text("control.profit.costLabel \(name)"))
                    Button {
                        Task { await model.saveCost(p, agorot: edit.value, locale: locale) }
                    } label: {
                        if model.savingCost == p.productId {
                            ProgressView().controlSize(.small)
                        } else {
                            Text("control.profit.saveCost")
                        }
                    }
                    .buttonStyle(.glass)
                    .disabled(!edit.changed || model.savingCost != nil)
                }
                if edit.invalid {
                    Text("control.profit.costInvalid")
                        .font(.caption)
                        .foregroundStyle(BrandColor.danger)
                }
            }
        }
        .padding(.vertical, Space.s1)
        .onChange(of: p.costAgorot) { _, saved in cost = ProfitLogic.costText(saved) }
    }
}

/// One of the four summary tiles above "נשאר בכיס" (the web's `pf-tile`).
private struct ProfitTile: View {
    let title: LocalizedStringKey
    let value: String
    var negative = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(BrandColor.inkMuted)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Text(verbatim: value)
                .font(.system(.title3, design: .rounded).weight(.bold))
                .monospacedDigit()
                .foregroundStyle(negative ? BrandColor.danger : BrandColor.ink)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(Space.s3)
        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

// MARK: "מחירון" and "שכר יומי"

/// Keeps the sheet's model for its life.
private struct ProfitSetupHost: View {
    @State private var model: ProfitSetupModel
    let which: ProfitCalculatorView.SetupSheet
    let canEdit: Bool
    let saved: () -> Void

    init(api: APIClient, which: ProfitCalculatorView.SetupSheet, canEdit: Bool, saved: @escaping () -> Void) {
        _model = State(initialValue: ProfitSetupModel(api: api))
        self.which = which
        self.canEdit = canEdit
        self.saved = saved
    }

    var body: some View {
        Group {
            switch which {
            case .prices: PriceListSheet(model: model, canEdit: canEdit, saved: saved)
            case .wages: DailyWagesSheet(model: model, canEdit: canEdit, saved: saved)
            }
        }
        .task { await model.load() }
    }
}

/// "מחירון": each product's sale price and cost, edited together and saved at once. Prices and
/// costs are business-wide: read only without `shop:manage` or for managers of some stands.
private struct PriceListSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fmt) private var fmt
    @Bindable var model: ProfitSetupModel
    let canEdit: Bool
    let saved: () -> Void

    private var locale: String { AppLocale.current.rawValue }
    private var editable: Bool { canEdit && (model.setup?.canSetPrices ?? false) }

    var body: some View {
        List {
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }.listRowBackground(Color.clear)
            }
            if let s = model.setup {
                Section {
                    if s.products.isEmpty {
                        Text("control.profit.noProducts").foregroundStyle(BrandColor.inkMuted)
                    }
                    ForEach(s.products) { p in row(p) }
                } footer: {
                    Text(editable ? LocalizedStringKey("control.profit.priceListHint") : LocalizedStringKey("control.profit.readOnly"))
                }
            } else if model.problem == nil {
                ProgressView().frame(maxWidth: .infinity, minHeight: 160).listRowBackground(Color.clear)
            }
        }
        .navigationTitle(Text("control.profit.priceList"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { dismiss() } }
            if editable {
                ToolbarItem(placement: .confirmationAction) {
                    Button("control.profit.saveAll") {
                        Task {
                            if await model.savePrices() {
                                saved()
                                dismiss()
                            }
                        }
                    }
                    .disabled(model.busy || model.priceChanges.isEmpty || !model.invalidProducts.isEmpty)
                }
            }
        }
    }

    private func row(_ p: PriceListItemOut) -> some View {
        let name = p.name(locale: locale)
        return VStack(alignment: .leading, spacing: Space.s2) {
            Text(verbatim: name).font(.body.weight(.semibold)).foregroundStyle(BrandColor.ink)
            if editable {
                HStack(spacing: Space.s2) {
                    field("control.profit.salePrice", name: name, text: Binding(
                        get: { model.prices[p.productId] ?? "" }, set: { model.prices[p.productId] = $0 }))
                    field("control.profit.unitCost", name: name, text: Binding(
                        get: { model.costs[p.productId] ?? "" }, set: { model.costs[p.productId] = $0 }))
                }
                if model.invalidProducts.contains(p.productId) {
                    Text("control.profit.costInvalid").font(.caption).foregroundStyle(BrandColor.danger)
                }
            } else {
                let price = fmt.money(p.priceAgorot)
                let cost = p.costAgorot.map { fmt.money($0) } ?? "—"
                Text("control.profit.priceLine \(price) \(cost)")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(BrandColor.inkMuted)
            }
        }
        .padding(.vertical, Space.s1)
    }

    private func field(_ title: LocalizedStringKey, name: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(BrandColor.inkMuted)
            TextField(text: text) { Text(title) }
                .keyboardType(.decimalPad)
                .ltrInput(.leading)
                .monospacedDigit()
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel(Text(verbatim: name) + Text(verbatim: ", ") + Text(title))
        }
    }
}

/// "שכר יומי": the business's daily wage per worker (₪350 suggested while there is none) and
/// each worker's own (empty = the business's). Competition bonuses come on top by themselves.
private struct DailyWagesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fmt) private var fmt
    @Bindable var model: ProfitSetupModel
    let canEdit: Bool
    let saved: () -> Void
    @State private var confirmReset = false
    @State private var resetDone = false

    private var editable: Bool { canEdit && (model.setup?.canSetPrices ?? false) }

    var body: some View {
        Form {
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }.listRowBackground(Color.clear)
            }
            if let s = model.setup {
                Section {
                    if editable {
                        TextField("control.profit.dailyWage", text: $model.dailyWage)
                            .keyboardType(.decimalPad)
                            .ltrInput(.leading)
                            .monospacedDigit()
                    } else {
                        LabeledContent("control.profit.dailyWage") {
                            Text(verbatim: fmt.money(s.dailyWageAgorot)).monospacedDigit()
                        }
                    }
                } header: {
                    Text("control.profit.dailyWage")
                } footer: {
                    VStack(alignment: .leading, spacing: Space.s1) {
                        if s.dailyWageAgorot == 0 {
                            Text("control.profit.wageSuggested \(fmt.money(ProfitLogic.suggestedDailyWage))")
                        }
                        Text("control.profit.bonusesHint")
                    }
                }
                if !s.workers.isEmpty {
                    Section {
                        ForEach(s.workers) { w in worker(w) }
                    } header: {
                        Text("control.profit.workerWages")
                    } footer: {
                        Text("control.profit.workerWagesHint")
                    }
                }
                if !editable {
                    Section { Text("control.profit.readOnly").font(.footnote).foregroundStyle(BrandColor.inkMuted) }
                } else {
                    // "איפוס שכר": base, by type and every worker's own; hours × rate again.
                    Section {
                        Button(role: .destructive) { confirmReset = true } label: {
                            Label("control.profit.wagesReset", systemImage: "arrow.counterclockwise")
                        }
                        .disabled(model.busy)
                    } footer: {
                        if resetDone { Text("control.profit.wagesResetDone") }
                    }
                }
            } else if model.problem == nil {
                ProgressView().frame(maxWidth: .infinity, minHeight: 160).listRowBackground(Color.clear)
            }
        }
        .navigationTitle(Text("control.profit.wages"))
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("control.profit.wagesReset", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("control.profit.wagesResetConfirm", role: .destructive) {
                Task {
                    if await model.resetWages() {
                        resetDone = true
                        saved()
                    }
                }
            }
            Button("action.cancel", role: .cancel) {}
        } message: {
            Text("control.profit.wagesResetText")
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { dismiss() } }
            if editable {
                ToolbarItem(placement: .confirmationAction) {
                    Button("control.profit.saveAll") {
                        Task {
                            if await model.saveWages() {
                                saved()
                                dismiss()
                            }
                        }
                    }
                    .disabled(model.busy || model.wagesBody == nil)
                }
            }
        }
    }

    @ViewBuilder
    private func worker(_ w: WageWorkerOut) -> some View {
        let business = Money.parse(model.dailyWage) ?? model.setup?.dailyWageAgorot ?? 0
        if editable {
            LabeledContent {
                TextField(text: Binding(get: { model.workerWages[w.workerId] ?? "" }, set: { model.workerWages[w.workerId] = $0 })) {
                    Text("control.profit.wageDefault \(fmt.money(business))")
                }
                .keyboardType(.decimalPad)
                .ltrInput(.trailing)
                .monospacedDigit()
                .frame(maxWidth: 140)
                .accessibilityLabel(Text(verbatim: w.name))
            } label: {
                Text(verbatim: w.name)
            }
        } else {
            LabeledContent {
                Text(verbatim: fmt.money(w.dailyWageAgorot ?? business)).monospacedDigit()
            } label: {
                Text(verbatim: w.name)
            }
        }
    }
}

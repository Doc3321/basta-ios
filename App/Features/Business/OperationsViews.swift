import Charts
import EponaKit
import SwiftUI

// Operations: smart transfers, the supply split, learned factors, rules, the audit log and
// report exports (`/v1/ops/*`, `docs/runbooks/ops-rules.md`).

// MARK: smart transfers

/// Transfer suggestions as cards: from where, how many, why, with a one-tap transfer behind a
/// confirmation. Moving stock needs `shop:manage`; others see the suggestions only.
struct TransfersView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Bindable var model: TransfersModel
    @State private var confirming: SuggestionOut?
    @State private var confirmingAlert: OpsAlertOut?
    @State private var moved: Int?
    @State private var worth: WorthEstimates?
    @State private var dismissed = 0

    var body: some View {
        let canMove = app.session.capabilities.manageShop
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Space.s3) {
                if let problem = model.problem {
                    ProblemBanner(error: problem) { Task { await model.load() } }
                }
                if let moved {
                    Label {
                        Text("transfer.done \(moved)")
                    } icon: {
                        BrandIcon("checkmark.circle.fill")
                    }
                    .foregroundStyle(BrandColor.success)
                    .font(.subheadline.weight(.semibold))
                }
                if model.loaded && model.suggestions.isEmpty && model.alertSuggestions.isEmpty {
                    EmptyState(title: "transfer.emptyTitle", message: "transfer.emptyBody", symbol: "checkmark.seal")
                }
                ForEach(model.suggestions) { s in
                    SuggestionCard(suggestion: s, canMove: canMove, busy: model.busy,
                                   worth: worth?.value(WorthLogic.item(s))) { confirming = s }
                }
                if !model.alertSuggestions.isEmpty {
                    Text("transfer.fromAlerts").sectionTitle().padding(.top, Space.s3)
                    ForEach(model.alertSuggestions) { a in
                        if let s = a.suggestion {
                            SuggestionCard(suggestion: s, canMove: canMove, busy: model.busy, raisedAt: a.createdAt,
                                           worth: worth?.value(WorthLogic.item(s)),
                                           dismiss: { Task { if await model.dismiss(alert: a) { dismissed += 1 } } }) { confirmingAlert = a }
                        }
                    }
                }
                if !model.loaded { ProgressView().frame(maxWidth: .infinity, minHeight: 160) }
            }
            .padding(Space.s4)
        }
        .background(Backdrop())
        .navigationTitle(Text("hub.transfers"))
        .refreshable { await model.load() }
        .task { await model.load() }
        .task(id: estimateItems) {
            if worth == nil { worth = WorthEstimates(api: app.api) }
            await worth?.load(estimateItems)
        }
        .sensoryFeedback(.success, trigger: dismissed)
        .confirmationDialog(Text("transfer.confirmTitle"), isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }), titleVisibility: .visible, presenting: confirming) { s in
            Button("transfer.confirm \(s.quantity)") {
                Task { if await model.transfer(s) { moved = s.quantity } }
            }
            Button("action.cancel", role: .cancel) {}
        } message: { s in
            Text(s.message(fmt.locale))
        }
        .confirmationDialog(Text("transfer.confirmTitle"), isPresented: Binding(get: { confirmingAlert != nil }, set: { if !$0 { confirmingAlert = nil } }), titleVisibility: .visible, presenting: confirmingAlert) { a in
            Button("transfer.confirm \(a.suggestion?.quantity ?? 0)") {
                Task { if await model.transfer(alert: a) { moved = a.suggestion?.quantity } }
            }
            Button("action.cancel", role: .cancel) {}
        } message: { a in
            Text(a.body(fmt.locale))
        }
    }

    /// What each suggestion on screen would be worth ("שווה ~₪X"), asked in one batch.
    private var estimateItems: [DecisionEstimateItem] {
        let live = model.suggestions.compactMap { WorthLogic.item($0) }
        let raised = model.alertSuggestions.compactMap { a in a.suggestion.flatMap { WorthLogic.item($0) } }
        return live + raised
    }
}

struct SuggestionCard: View {
    @Environment(\.fmt) private var fmt
    let suggestion: SuggestionOut
    let canMove: Bool
    let busy: Bool
    var raisedAt: Date? = nil
    /// "שווה ~₪X" before acting, when the API has an estimate.
    var worth: Int? = nil
    /// "לא עכשיו" for a raised alert's suggestion (marks the alert handled).
    var dismiss: (() -> Void)? = nil
    let move: () -> Void

    var body: some View {
        Card {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(suggestion.product).font(.headline).foregroundStyle(BrandColor.ink)
                    Text("transfer.to \(suggestion.toBranch)").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
                }
                Spacer()
                Text("transfer.units \(suggestion.quantity)")
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(BrandColor.ink)
            }
            ForEach(suggestion.moves, id: \.fromBranchId) { m in
                HStack(spacing: Space.s2) {
                    BrandIcon("arrow.uturn.backward").foregroundStyle(BrandColor.meadow).accessibilityHidden(true)
                    Text("transfer.from \(m.fromBranch) \(m.quantity)").font(.subheadline)
                    Spacer()
                    Text("transfer.km \(fmt.number(m.km))").font(.caption).foregroundStyle(BrandColor.inkMuted)
                }
                Text("transfer.sourceLeft \(m.sourceRemaining) \(m.surplus)")
                    .font(.caption)
                    .foregroundStyle(BrandColor.inkMuted)
            }
            Text(suggestion.message(fmt.locale)).font(.footnote).foregroundStyle(BrandColor.inkMuted)
            WorthBadge(agorot: worth)
            HStack {
                if let raisedAt {
                    Text("transfer.raised \(fmt.clock(raisedAt))").font(.caption).foregroundStyle(BrandColor.inkMuted)
                }
                Spacer()
                if let dismiss {
                    Button("transfer.dismiss", action: dismiss)
                        .buttonStyle(.brandSecondary)
                        .disabled(busy)
                        .accessibilityHint(Text("transfer.dismissHint"))
                }
                if canMove {
                    Button(action: move) {
                        Label("transfer.move", icon: "arrow.left.arrow.right")
                    }
                    .buttonStyle(.brandPrimary)
                    .disabled(busy)
                }
            }
        }
    }
}

// MARK: supply split

/// Enter what arrived for one product; get each stand's share with the reason, then apply it
/// to that day's stock.
struct SupplySplitView: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: SupplySplitModel
    @State private var product: UUID?
    @State private var total = ""
    @State private var bunch = 1
    @State private var tomorrow = false
    @State private var confirmApply = false

    private var day: LocalDate {
        let today = JerusalemTime.today()
        return tomorrow ? JerusalemTime.adding(days: 1, to: today) : today
    }

    var body: some View {
        Form {
            if let problem = model.problem {
                ProblemBanner(error: problem).listRowBackground(Color.clear)
            }
            Section {
                Picker("supplySplit.product", selection: $product) {
                    Text("supplySplit.pick").tag(UUID?.none)
                    ForEach(model.products) { p in
                        Text(fmt.locale == .en ? p.nameEn : p.nameHe).tag(UUID?.some(p.productId))
                    }
                }
                TextField("supplySplit.total", text: $total)
                    .keyboardType(.numberPad)
                    .ltrInput(.leading)
                Stepper(value: $bunch, in: 1...100) {
                    Text("supplySplit.bunch \(bunch)")
                }
                Picker("supplySplit.day", selection: $tomorrow) {
                    Text("supplySplit.today").tag(false)
                    Text("supplySplit.tomorrow").tag(true)
                }
                .pickerStyle(.segmented)
                Button {
                    guard let product, let n = Int(total.filter(\.isNumber)) else { return }
                    Task { await model.split(product: product, total: n, bunch: bunch, day: day) }
                } label: {
                    HStack {
                        if model.busy { ProgressView().controlSize(.small) }
                        Text("supplySplit.run")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.brandPrimary)
                .disabled(product == nil || Int(total.filter(\.isNumber)) ?? 0 <= 0 || model.busy)
            } footer: {
                Text("supplySplit.hint")
            }
            if let plan = model.plan {
                Section {
                    HStack(spacing: Space.s2) {
                        StatPill(title: "supplySplit.allocated", value: String(plan.allocated))
                        StatPill(title: "supplySplit.left", value: String(plan.unallocated), tone: plan.unallocated > 0 ? .warning : .neutral)
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    ForEach(plan.lines, id: \.branchId) { line in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(line.branch).font(.body.weight(.semibold))
                                Spacer()
                                Text("supplySplit.units \(line.quantity)").font(.headline).monospacedDigit()
                            }
                            Text(line.reason(fmt.locale)).font(.caption).foregroundStyle(BrandColor.inkMuted)
                            Text("supplySplit.facts \(line.forecast) \(line.stock)").font(.caption2).foregroundStyle(BrandColor.inkMuted)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    if plan.applied {
                        Label("supplySplit.applied", icon: "checkmark.circle.fill").foregroundStyle(BrandColor.success)
                    } else {
                        Button("supplySplit.apply", systemImage: "tray.and.arrow.down") { confirmApply = true }
                            .buttonStyle(.brandPrimary)
                            .disabled(model.busy)
                    }
                } header: {
                    Text("supplySplit.planFor \(plan.product) \(fmt.day(plan.day))")
                }
            }
            if !model.plans.isEmpty {
                Section("supplySplit.recent") {
                    ForEach(model.plans.prefix(10)) { p in
                        Button {
                            model.show(p)
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(p.product).foregroundStyle(BrandColor.ink)
                                    Text(fmt.day(p.day)).font(.caption).foregroundStyle(BrandColor.inkMuted)
                                }
                                Spacer()
                                Text("supplySplit.units \(p.total)").monospacedDigit().foregroundStyle(BrandColor.ink)
                                ToneBadge(text: p.applied ? Text("supplySplit.appliedShort") : Text("supplySplit.draft"), tone: p.applied ? .success : .info)
                            }
                        }
                    }
                }
            }
        }
        .siteGround()
        .navigationTitle(Text("hub.supplySplit"))
        .task { await model.load() }
        .confirmationDialog(Text("supplySplit.applyTitle"), isPresented: $confirmApply, titleVisibility: .visible) {
            Button("supplySplit.apply") {
                if let plan = model.plan { Task { await model.apply(plan) } }
            }
            Button("action.cancel", role: .cancel) {}
        } message: {
            Text("supplySplit.applyBody")
        }
    }
}

// MARK: learned factors

/// What the forecast learned: best day, hour and stand, the weather and discount effects, and
/// how it did on past days (Swift Charts).
struct FactorsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    let model: FactorsModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s4) {
                if let problem = model.problem { ProblemBanner(error: problem) { Task { await model.load() } } }
                if let f = model.factors {
                    if f.fittedAt == nil || f.samples == 0 {
                        EmptyState(title: "factors.notYetTitle", message: "factors.notYetBody", symbol: "hourglass")
                    } else {
                        best(f)
                        effects(f)
                        backtest(f)
                        if !f.upcoming.isEmpty { weather(f) }
                        if let at = f.fittedAt {
                            Text("factors.fitted \(fmt.dateTime(at)) \(f.samples)").font(.caption).foregroundStyle(BrandColor.inkMuted)
                        }
                    }
                } else if !model.loaded {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                }
                if app.session.capabilities.permissions.contains("chain:manage") {
                    FactorsRefitButton(model: model)
                }
            }
            .padding(Space.s4)
        }
        .background(Backdrop())
        .navigationTitle(Text("hub.factors"))
        .refreshable { await model.load() }
        .task { await model.load() }
    }

    private func weekdayName(_ index: Int) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Locale(identifier: fmt.locale == .en ? "en_IL" : "he_IL")
        let names = cal.weekdaySymbols
        return names.indices.contains(index) ? names[index] : ""
    }

    @ViewBuilder
    private func best(_ f: FactorsOut) -> some View {
        Text("factors.best").sectionTitle()
        HStack(spacing: Space.s3) {
            if let b = f.best, let wd = b.weekday {
                MetricTile(title: "factors.bestDay", value: weekdayName(wd), change: b.weekdayLift.map(FactorsLogic.effect), positive: true, symbol: "calendar")
            }
            if let b = f.best, let h = b.hour {
                MetricTile(title: "factors.bestHour", value: Bidi.ltr(JerusalemTime.clock(minutes: h * 60)), change: b.hourShare.map(FactorsLogic.share), positive: true, symbol: "clock")
            }
        }
        if let b = f.best, let stand = b.stand {
            MetricTile(title: "factors.bestStand", value: stand, change: b.standPerDayAgorot.map { fmt.money(Int($0)) }, positive: true, symbol: "mappin")
        }
    }

    @ViewBuilder
    private func effects(_ f: FactorsOut) -> some View {
        Text("factors.effects").sectionTitle()
        Card {
            effectRow("factors.rain", "cloud.rain", FactorsLogic.summaryValue(f.summary, "rain"))
            effectRow("factors.heat", "sun.max", FactorsLogic.summaryValue(f.summary, "heat"))
            effectRow("factors.discount", "tag", FactorsLogic.summaryValue(f.summary, "discount_10pts"))
            effectRow("factors.trend", "chart.line.uptrend.xyaxis", FactorsLogic.summaryValue(f.summary, "trend_year"))
            if !f.tomorrow.isEmpty {
                Divider()
                Text("factors.tomorrow").font(.subheadline.weight(.semibold))
                ForEach(f.tomorrow, id: \.kind) { chip in
                    HStack {
                        Text(chip.label(fmt.locale))
                        Spacer()
                        Text(FactorsLogic.effect(chip.multiplier)).monospacedDigit().foregroundStyle(chip.multiplier >= 1 ? BrandColor.success : BrandColor.danger)
                    }
                    .font(.subheadline)
                }
            }
        }
    }

    @ViewBuilder
    private func effectRow(_ title: LocalizedStringKey, _ symbol: String, _ value: Double?) -> some View {
        if let value {
            HStack {
                Label(title, systemImage: symbol)
                Spacer()
                Text(FactorsLogic.effect(value))
                    .font(.body.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(value >= 1 ? BrandColor.success : BrandColor.danger)
            }
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder
    private func backtest(_ f: FactorsOut) -> some View {
        Text("factors.backtest").sectionTitle()
        Card {
            HStack(spacing: Space.s3) {
                if let acc = FactorsLogic.accuracy(f.mape) {
                    StatPill(title: "factors.accuracy", value: Bidi.ltr("\(acc)%"), tone: .success)
                }
                if let gain = FactorsLogic.gain(mape: f.mape, baseline: f.baselineMape) {
                    StatPill(title: "factors.vsNaive", value: NumberText.signed(gain, locale: fmt.locale, maxFraction: 1), tone: gain >= 0 ? .success : .danger)
                }
            }
            if !f.backtest.isEmpty {
                let actual = String(localized: "factors.actual")
                let predicted = String(localized: "factors.predicted")
                Chart {
                    ForEach(f.backtest, id: \.day) { p in
                        LineMark(x: .value("day", JerusalemTime.start(of: p.day)), y: .value("ils", p.actual / 100))
                            .foregroundStyle(by: .value("series", actual))
                        LineMark(x: .value("day", JerusalemTime.start(of: p.day)), y: .value("ils", p.predicted / 100))
                            .foregroundStyle(by: .value("series", predicted))
                            .lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 3]))
                    }
                }
                .chartForegroundStyleScale([actual: BrandColor.meadow, predicted: BrandColor.gallop])
                .frame(height: 200)
                .accessibilityLabel(Text("factors.backtest"))
            }
        }
    }

    @ViewBuilder
    private func weather(_ f: FactorsOut) -> some View {
        Text("factors.weather").sectionTitle()
        Card {
            ForEach(f.upcoming.prefix(7), id: \.self) { w in
                HStack {
                    Text(fmt.day(w.day)).monospacedDigit()
                    Text(w.city).foregroundStyle(BrandColor.inkMuted)
                    Spacer()
                    if w.rainy { BrandIcon("cloud.rain").accessibilityLabel(Text("factors.rain")) }
                    if w.hot { BrandIcon("sun.max").accessibilityLabel(Text("factors.heat")) }
                    if let max = w.tempMax { Text(Bidi.ltr(NumberText.decimal(max, maxFraction: 0) + "°")).monospacedDigit() }
                }
                .font(.subheadline)
            }
        }
    }
}

// MARK: rules

/// The business's rules, everything the web's `/chain/rules` edits: on/off and the main threshold
/// in the row; "כוונון" opens the full editor (name, thresholds, severity, scope, channels, who,
/// quiet hours, repeat window, delete); "בדיקה על אתמול", "לבדוק עכשיו" and "כלל חדש".
struct RulesView: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: RulesModel
    @State private var editing: RuleOut?
    @State private var adding = false
    @State private var testing = false

    var body: some View {
        List {
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }.listRowBackground(Color.clear)
            }
            if !model.canManage && model.data != nil {
                Text("rules.readOnly").font(.footnote).foregroundStyle(BrandColor.inkMuted)
            }
            if let run = model.lastRun {
                Label { Text("rules.ran \(run.created)") } icon: { BrandIcon("checkmark.circle") }
                    .font(.footnote).foregroundStyle(BrandColor.success)
            }
            ForEach(model.rules) { rule in
                RuleRow(rule: rule, type: model.type(of: rule), canManage: model.canManage, saving: model.saving.contains(rule.id), model: model,
                        onEdit: model.canManage ? { editing = rule } : nil)
                    .swipeActions(edge: .trailing) {
                        if model.canManage {
                            Button("rules.edit", systemImage: "slider.horizontal.3") { editing = rule }
                        }
                        Button("rules.test", systemImage: "flask") {
                            testing = true
                            Task { await model.test(RuleIn(rule: rule)) }
                        }
                        .tint(BrandColor.meadow)
                    }
                    .contextMenu {
                        if model.canManage {
                            Button("rules.edit", systemImage: "slider.horizontal.3") { editing = rule }
                        }
                        Button("rules.test", systemImage: "flask") {
                            testing = true
                            Task { await model.test(RuleIn(rule: rule)) }
                        }
                    }
            }
        }
        .siteGround()
        .navigationTitle(Text("hub.rules"))
        .toolbar {
            if model.canManage {
                ToolbarItem(placement: .primaryAction) {
                    Button("rules.add", systemImage: "plus") { adding = true }
                        .disabled(model.addable.isEmpty)
                }
                ToolbarItem(placement: .secondaryAction) {
                    Button("rules.runNow", systemImage: "play") { Task { await model.runNow() } }
                        .disabled(model.busy)
                }
            }
        }
        .sheet(item: $editing) { rule in
            RuleEditorSheet(model: model, rule: rule, type: model.type(of: rule))
        }
        .sheet(isPresented: $adding) {
            NewRuleSheet(model: model) { created in
                adding = false
                editing = created
            }
        }
        .sheet(isPresented: $testing, onDismiss: { model.clearPreview() }) {
            RulePreviewSheet(model: model)
        }
        .refreshable { await model.load() }
        .task { await model.load() }
    }
}

/// "כלל חדש": pick a catalogue type, then the editor opens on the created rule.
struct NewRuleSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fmt) private var fmt
    let model: RulesModel
    let onCreated: (RuleOut) -> Void
    @State private var picked: String?

    var body: some View {
        NavigationStack {
            List(model.addable) { type in
                Button {
                    picked = type.key
                } label: {
                    HStack(alignment: .top, spacing: Space.s3) {
                        Image(systemName: picked == type.key ? "largecircle.fill.circle" : "circle")
                            .foregroundStyle(picked == type.key ? BrandColor.meadow : BrandColor.inkMuted)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: type.name(fmt.locale)).font(.body.weight(.semibold)).foregroundStyle(BrandColor.ink)
                            Text(verbatim: type.describe(fmt.locale)).font(.caption).foregroundStyle(BrandColor.inkMuted)
                        }
                    }
                }
                .accessibilityAddTraits(picked == type.key ? .isSelected : [])
            }
            .siteGround()
            .navigationTitle(Text("rules.addTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("action.close", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("rules.add") {
                        guard let type = model.addable.first(where: { $0.key == picked }) else { return }
                        Task { if let created = await model.create(type) { onCreated(created) } }
                    }
                    .disabled(picked == nil || model.busy)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// The full rule, as the web's editor: every field the API takes.
struct RuleEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fmt) private var fmt
    let model: RulesModel
    let rule: RuleOut
    let type: RuleTypeOut?
    @State private var form: RuleIn
    @State private var texts: [String: String]
    @State private var quiet: Bool
    @State private var idsText: String
    @State private var confirmDelete = false
    @State private var testing = false
    @State private var invalid: RuleLogic.Invalid?

    init(model: RulesModel, rule: RuleOut, type: RuleTypeOut?) {
        self.model = model
        self.rule = rule
        self.type = type
        _form = State(initialValue: RuleIn(rule: rule))
        _texts = State(initialValue: RuleLogic.texts(rule, type))
        _quiet = State(initialValue: rule.quietStart != nil && rule.quietEnd != nil)
        _idsText = State(initialValue: (rule.scopeIds ?? []).joined(separator: ", "))
    }

    private var scopes: [String] { type?.scopes ?? ["business"] }
    private var scopeKind: String { form.scopeKind ?? "business" }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("rules.name", text: Binding(get: { form.name ?? "" }, set: { form.name = $0 }))
                    Toggle("rules.enabled", isOn: Binding(get: { form.enabled ?? true }, set: { form.enabled = $0 }))
                } footer: {
                    if let type { Text(verbatim: type.describe(fmt.locale)) }
                }
                if let params = type?.params, !params.isEmpty {
                    Section {
                        ForEach(params, id: \.key) { p in
                            LabeledContent {
                                TextField(p.label(fmt.locale), text: Binding(get: { texts[p.key] ?? "" }, set: { texts[p.key] = $0 }))
                                    .keyboardType(p.kind == "minute" ? .numbersAndPunctuation : .decimalPad)
                                    .ltrInput(.trailing)
                                    .monospacedDigit()
                            } label: {
                                Text(verbatim: p.label(fmt.locale) + unitSuffix(p))
                            }
                            .foregroundStyle(invalid == .param(p.key) ? BrandColor.danger : BrandColor.ink)
                        }
                    }
                }
                Section {
                    Picker("rules.severityLabel", selection: Binding(get: { form.severity ?? "" }, set: { form.severity = $0.isEmpty ? nil : $0 })) {
                        Text("rules.severityDefault").tag("")
                        ForEach(RuleLogic.severities, id: \.self) { s in Text(RuleCopy.severity(s)).tag(s) }
                    }
                    Picker("rules.scopeLabel", selection: Binding(get: { scopeKind }, set: { form.scopeKind = $0 })) {
                        ForEach(scopes, id: \.self) { s in Text(RuleCopy.scope(s)).tag(s) }
                    }
                    if scopeKind != "business" { scopePicker }
                }
                Section("rules.channelsLabel") {
                    ForEach(RuleLogic.channels, id: \.self) { c in
                        Toggle(RuleCopy.channel(c), isOn: Binding(
                            get: { (form.channels ?? ["inapp"]).contains(c) },
                            set: { on in form.channels = RuleLogic.toggle(c, on: on, in: form.channels, all: RuleLogic.channels, fallback: "inapp") }))
                    }
                }
                Section("rules.rolesLabel") {
                    ForEach(RuleLogic.roles, id: \.self) { r in
                        Toggle(RuleCopy.role(r), isOn: Binding(
                            get: { (form.roles ?? ["owner"]).contains(r) },
                            set: { on in form.roles = RuleLogic.toggle(r, on: on, in: form.roles, all: RuleLogic.roles, fallback: "owner") }))
                    }
                }
                Section {
                    Toggle("rules.quiet", isOn: $quiet)
                    if quiet {
                        DatePicker("rules.quietFrom", selection: minuteBinding(\.quietStart, fallback: 22 * 60), displayedComponents: .hourAndMinute)
                        DatePicker("rules.quietTo", selection: minuteBinding(\.quietEnd, fallback: 7 * 60), displayedComponents: .hourAndMinute)
                    }
                    Stepper(value: Binding(get: { form.dedupMinutes ?? type?.dedupMinutes ?? 240 }, set: { form.dedupMinutes = $0 }),
                            in: RuleLogic.dedupRange, step: 15) {
                        LabeledContent("rules.dedup") { Text(verbatim: String(form.dedupMinutes ?? type?.dedupMinutes ?? 240)).monospacedDigit() }
                    }
                } footer: {
                    Text("rules.quietHint")
                }
                if let problem = model.problem { Section { ProblemBanner(error: problem) } }
                Section {
                    Button("rules.test", systemImage: "flask") {
                        testing = true
                        Task { await model.test(built()) }
                    }
                    Button("rules.delete", systemImage: "trash", role: .destructive) { confirmDelete = true }
                }
            }
            .siteGround()
            .navigationTitle(Text(verbatim: rule.name ?? type?.name(fmt.locale) ?? rule.type))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("action.close", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("rules.save") { Task { await save() } }
                        .disabled(model.saving.contains(rule.id))
                }
            }
            .confirmationDialog("rules.delete", isPresented: $confirmDelete) {
                Button("rules.delete", role: .destructive) {
                    Task { if await model.delete(rule) { dismiss() } }
                }
            }
            .sheet(isPresented: $testing, onDismiss: { model.clearPreview() }) { RulePreviewSheet(model: model) }
            .task { if scopes.count > 1 { await model.loadScopeOptions() } }
        }
    }

    @ViewBuilder
    private var scopePicker: some View {
        let options: [(id: String, name: String)] = scopeKind == "branch"
            ? model.branches.map { ($0.id.uuidString.lowercased(), $0.name) }
            : scopeKind == "employee" ? model.workers.map { ($0.id.uuidString.lowercased(), $0.name) } : []
        if options.isEmpty {
            TextField("rules.scopeIds", text: $idsText)
                .textInputAutocapitalization(.never)
                .foregroundStyle(invalid == .scopeEmpty ? BrandColor.danger : BrandColor.ink)
        } else {
            ForEach(options, id: \.id) { o in
                Toggle(isOn: Binding(
                    get: { (form.scopeIds ?? []).contains(o.id) },
                    set: { on in
                        var ids = form.scopeIds ?? []
                        if on { if !ids.contains(o.id) { ids.append(o.id) } } else { ids.removeAll { $0 == o.id } }
                        form.scopeIds = ids
                    })) { Text(verbatim: o.name) }
            }
            if invalid == .scopeEmpty {
                Text("rules.scopeEmpty").font(.caption).foregroundStyle(BrandColor.danger)
            }
        }
    }

    private func unitSuffix(_ p: ParamOut) -> String {
        switch p.kind {
        case "agorot": " (₪)"
        case "pct": " (%)"
        default: ""
        }
    }

    private func minuteBinding(_ key: WritableKeyPath<RuleIn, Int?>, fallback: Int) -> Binding<Date> {
        Binding(
            get: {
                let m = form[keyPath: key] ?? fallback
                return Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: Date()) ?? Date()
            },
            set: { date in
                let c = Calendar.current.dateComponents([.hour, .minute], from: date)
                form[keyPath: key] = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            })
    }

    private func built() -> RuleIn {
        var f = form
        if !quiet {
            f.quietStart = nil
            f.quietEnd = nil
        } else {
            f.quietStart = f.quietStart ?? 22 * 60
            f.quietEnd = f.quietEnd ?? 7 * 60
        }
        // The ids field is used when there is no picker for the scope (product types, or the
        // stands/employees list didn't load); otherwise the picker's ticks are the ids.
        let hasPicker = (scopeKind == "branch" && !model.branches.isEmpty)
            || (scopeKind == "employee" && !model.workers.isEmpty)
        if scopeKind != "business" && !hasPicker {
            f.scopeIds = idsText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        return RuleLogic.body(f, type: type, texts: texts)
    }

    private func save() async {
        let body = built()
        invalid = RuleLogic.validate(body, type: type, texts: texts)
        guard invalid == nil else { return }
        if await model.update(rule, body) { dismiss() }
    }
}

/// "מה היה קורה אתמול": the hits of the rule against yesterday.
struct RulePreviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fmt) private var fmt
    let model: RulesModel

    var body: some View {
        NavigationStack {
            List {
                if let d = model.preview {
                    if !d.available {
                        Text("rules.previewUnavailable").foregroundStyle(BrandColor.inkMuted)
                    } else if d.hits.isEmpty {
                        ContentUnavailableView("rules.previewNone", systemImage: "checkmark.seal")
                    } else {
                        Section {
                            ForEach(Array(d.hits.enumerated()), id: \.offset) { _, h in
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack {
                                        Text(verbatim: fmt.clock(h.at)).font(.caption.weight(.semibold)).monospacedDigit()
                                        if !h.branch.isEmpty { Text(verbatim: h.branch).font(.caption).foregroundStyle(BrandColor.inkMuted) }
                                        Spacer()
                                        Text(RuleCopy.severity(h.severity)).font(.caption2)
                                    }
                                    Text(verbatim: h.title(fmt.locale)).font(.subheadline.weight(.semibold))
                                    Text(verbatim: h.body(fmt.locale)).font(.caption).foregroundStyle(BrandColor.inkMuted)
                                }
                            }
                        } header: {
                            Text("rules.previewCount \(d.hits.count)")
                        }
                    }
                } else if let problem = model.problem {
                    ProblemBanner(error: problem)
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .siteGround()
            .navigationTitle(Text("rules.previewTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("action.close", systemImage: "xmark") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

struct RuleRow: View {
    @Environment(\.fmt) private var fmt
    let rule: RuleOut
    let type: RuleTypeOut?
    let canManage: Bool
    let saving: Bool
    let model: RulesModel
    /// "כוונון": the full editor (managers of the whole chain only).
    var onEdit: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Toggle(isOn: Binding(get: { rule.isOn }, set: { on in Task { await model.setEnabled(rule, on) } })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(rule.name ?? type?.name(fmt.locale) ?? rule.type).font(.body.weight(.semibold))
                    Text(rule.describe(fmt.locale)).font(.caption).foregroundStyle(BrandColor.inkMuted)
                }
            }
            .disabled(!canManage || saving || !rule.available)
            if !rule.available {
                Text("rules.unavailable").font(.caption).foregroundStyle(BrandColor.warning)
            }
            if let param = RuleLogic.mainParam(type), rule.isOn {
                let value = RuleLogic.value(rule, param)
                Stepper(
                    value: Binding(get: { value }, set: { v in Task { await model.setValue(rule, param, v) } }),
                    in: param.min...max(param.min, param.max), step: RuleLogic.step(param)
                ) {
                    HStack {
                        Text(param.label(fmt.locale)).font(.subheadline)
                        Spacer()
                        Text(RuleLogic.display(value, param, locale: fmt.locale)).font(.subheadline.weight(.semibold)).monospacedDigit()
                    }
                }
                .disabled(!canManage || saving)
            }
            HStack {
                if let fired = rule.fired7d, fired > 0 {
                    Text("rules.fired \(fired)").font(.caption2).foregroundStyle(BrandColor.inkMuted)
                }
                Spacer()
                if let onEdit {
                    Button("rules.edit", systemImage: "slider.horizontal.3", action: onEdit)
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.borderless)
                }
            }
        }
        .padding(.vertical, Space.s1)
        .opacity(saving ? 0.6 : 1)
    }
}

// MARK: audit log

/// Who did what (`audit:read`): filter by action and range, newest first, more on scroll.
struct AuditLogView: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: AuditModel

    var body: some View {
        List {
            Section {
                Picker("audit.range", selection: $model.range) {
                    ForEach(ExportRange.allCases, id: \.self) { r in Text(RangeCopy.title(r)).tag(r) }
                }
                Picker("audit.action", selection: $model.action) {
                    Text("audit.allActions").tag(String?.none)
                    ForEach(model.actions, id: \.self) { a in Text(verbatim: a).tag(String?.some(a)) }
                }
            }
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }.listRowBackground(Color.clear)
            }
            Section {
                if model.rows.isEmpty && !model.loading {
                    Text("audit.empty").foregroundStyle(BrandColor.inkMuted)
                }
                ForEach(model.rows) { row in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(verbatim: row.action).font(.subheadline.weight(.semibold)).environment(\.layoutDirection, .leftToRight)
                            Spacer()
                            Text(fmt.dateTime(row.createdAt)).font(.caption).foregroundStyle(BrandColor.inkMuted)
                        }
                        HStack(spacing: Space.s2) {
                            Label(row.actor.isEmpty ? row.actorType : row.actor, systemImage: "person")
                            if !row.branch.isEmpty { Label(row.branch, systemImage: "mappin") }
                        }
                        .font(.caption)
                        .foregroundStyle(BrandColor.inkMuted)
                    }
                    .onAppear {
                        if row.id == model.rows.last?.id { Task { await model.loadMore() } }
                    }
                }
                if model.loading { ProgressView().frame(maxWidth: .infinity) }
            }
        }
        .siteGround()
        .navigationTitle(Text("hub.audit"))
        .refreshable { await model.load() }
        .task { await model.load() }
        .onChange(of: model.range) { _, _ in Task { await model.load() } }
        .onChange(of: model.action) { _, _ in Task { await model.load() } }
    }
}

enum RangeCopy {
    static func title(_ r: ExportRange) -> LocalizedStringResource {
        switch r {
        case .today: "range.today"
        case .yesterday: "range.yesterday"
        case .week: "range.week"
        case .month: "range.month"
        }
    }
}

// MARK: exports

/// Ask for a report (type, range, stand, format); it's built in the background and listed with
/// its status; finished files open in the share sheet.
struct ExportsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Bindable var model: ExportsModel
    @State private var kind: ExportKind = .sales
    @State private var range: ExportRange = .week
    @State private var format = "xlsx"
    @State private var branch: UUID?
    @State private var branches: [BranchOut] = []

    var body: some View {
        SitePage(title: Text("hub.exports")) {
            SiteSections {
                Section {
                    LabeledContent("exports.kind") {
                        Picker("exports.kind", selection: $kind) {
                            ForEach(ExportKind.requestable, id: \.self) { k in Text(ExportCopy.kind(k)).tag(k) }
                        }
                        .labelsHidden()
                    }
                    LabeledContent("exports.range") {
                        Picker("exports.range", selection: $range) {
                            ForEach(ExportRange.allCases, id: \.self) { r in Text(RangeCopy.title(r)).tag(r) }
                        }
                        .labelsHidden()
                    }
                    if branches.count > 1 {
                        LabeledContent("exports.stand") {
                            Picker("exports.stand", selection: $branch) {
                                Text("exports.allStands").tag(UUID?.none)
                                ForEach(branches) { b in Text(b.name).tag(UUID?.some(b.id)) }
                            }
                            .labelsHidden()
                        }
                    }
                    Picker("exports.format", selection: $format) {
                        Text(verbatim: "Excel").tag("xlsx")
                        Text(verbatim: "PDF").tag("pdf")
                        Text(verbatim: "CSV").tag("csv")
                    }
                    .pickerStyle(.segmented)
                    Button {
                        let dates = range.dates(today: JerusalemTime.today())
                        Task { await model.request(OpsExportIn(kind: kind, start: dates.start, end: dates.end, branchId: branch, format: format, locale: fmt.locale)) }
                    } label: {
                        HStack {
                            if model.busy { ProgressView().controlSize(.small) }
                            Text("exports.request")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.brandPrimary)
                    .disabled(model.busy)
                }
                if let problem = model.problem {
                    ProblemBanner(error: problem).sitePlain()
                }
                if app.session.capabilities.isOwner {
                    BackupSection(exports: model)
                }
                Section("exports.recent") {
                    if model.jobs.isEmpty { Text("exports.none").foregroundStyle(BrandColor.inkMuted) }
                    ForEach(model.jobs) { job in
                        VStack(alignment: .leading, spacing: Space.s2) {
                            HStack {
                                Text(ExportCopy.kind(job.exportKind)).font(.body.weight(.semibold))
                                Spacer()
                                ToneBadge(text: ExportCopy.status(job), tone: StatusTone.export(job))
                            }
                            HStack(spacing: Space.s2) {
                                Text(fmt.dateTime(job.createdAt))
                                Text(verbatim: job.format.uppercased())
                                if let size = FileSize.text(job.size) { Text(verbatim: size) }
                            }
                            .font(.caption)
                            .foregroundStyle(BrandColor.inkMuted)
                            if job.done {
                                FilePreviewButton(title: "exports.open", symbol: "doc.text") { await model.file(job) }
                            }
                            if let error = job.error, job.failed {
                                Text(error).font(.caption).foregroundStyle(BrandColor.danger)
                            }
                        }
                    }
                }
            }
        }
        .refreshable { await model.load() }
        .task {
            await model.load()
            branches = (try? await app.api.send(API.listShopBranches())) ?? []
        }
        .task { await model.watch() }
    }
}

enum ExportCopy {
    static func kind(_ k: ExportKind) -> LocalizedStringResource {
        switch k {
        case .sales: "exports.kind.sales"
        case .dailyClose: "exports.kind.dailyClose"
        case .employeePerformance: "exports.kind.employees"
        case .discounts: "exports.kind.discounts"
        case .cashGaps: "exports.kind.cashGaps"
        case .transfers: "exports.kind.transfers"
        case .alerts: "exports.kind.alerts"
        case .businessData: "exports.kind.backup"
        case .unknown: "exports.kind.other"
        }
    }

    static func status(_ job: ExportJobOut) -> Text {
        if job.done { return Text("exports.ready") }
        if job.failed { return Text("exports.failed") }
        return Text("exports.building")
    }
}


/// The rule editor's words for API values, as literal keys (the string checker sees each one; an
/// unknown value from a newer API shows as itself).
enum RuleCopy {
    static func scope(_ v: String) -> LocalizedStringKey {
        switch v {
        case "business": "ops.scope.business"
        case "branch": "ops.scope.branch"
        case "employee": "ops.scope.employee"
        case "product_type": "ops.scope.product_type"
        default: LocalizedStringKey(stringLiteral: v)
        }
    }

    static func channel(_ v: String) -> LocalizedStringKey {
        switch v {
        case "inapp": "ops.channels.inapp"
        case "push": "ops.channels.push"
        case "whatsapp": "ops.channels.whatsapp"
        case "sms": "ops.channels.sms"
        default: LocalizedStringKey(stringLiteral: v)
        }
    }

    static func role(_ v: String) -> LocalizedStringKey {
        switch v {
        case "owner": "ops.roles.owner"
        case "manager": "ops.roles.manager"
        default: LocalizedStringKey(stringLiteral: v)
        }
    }

    static func severity(_ v: String) -> LocalizedStringKey {
        switch v {
        case "info": "ops.severity.info"
        case "warning": "ops.severity.warning"
        case "critical": "ops.severity.critical"
        default: LocalizedStringKey(stringLiteral: v)
        }
    }
}

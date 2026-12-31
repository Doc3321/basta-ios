import EponaKit
import SwiftUI

// The shop's back room, from the web office's `/shop/*` tabs: the production list, the delivery
// run, clock shifts with fixes, the workers' sales report and the ready-made products. Content
// sits on solid surfaces (grouped lists); glass is left to the bars and buttons. Every number is
// the API's.

// MARK: shared pieces

/// The day picker of the production list and the delivery run: previous / next day around the
/// day's title, and the system date picker.
private struct DayStepper: View {
    @Binding var day: LocalDate
    let step: (Int) -> Void

    var body: some View {
        HStack(spacing: Space.s2) {
            Button { step(-1) } label: {
                Label("shopops.prevDay", systemImage: "chevron.backward").labelStyle(.iconOnly)
            }
            .buttonStyle(.brandSecondary)
            DatePicker("shopops.day", selection: Binding(
                get: { JerusalemTime.start(of: day).addingTimeInterval(12 * 3600) },
                set: { day = JerusalemTime.day(of: $0) }), displayedComponents: .date)
                .labelsHidden()
                .frame(maxWidth: .infinity)
            Button { step(1) } label: {
                Label("shopops.nextDay", systemImage: "chevron.forward").labelStyle(.iconOnly)
            }
            .buttonStyle(.brandSecondary)
        }
    }
}

/// The reports' period: today · week · month · dates.
private struct PeriodPickerRows: View {
    @Binding var period: ShopPeriod
    @Binding var start: LocalDate
    @Binding var end: LocalDate

    var body: some View {
        Picker("shopPeriod.period", selection: $period) {
            Text("shopPeriod.day").tag(ShopPeriod.day)
            Text("shopPeriod.week").tag(ShopPeriod.week)
            Text("shopPeriod.month").tag(ShopPeriod.month)
            Text("shopPeriod.custom").tag(ShopPeriod.custom)
        }
        .pickerStyle(.segmented)
        if period == .custom {
            dateRow("shopPeriod.from", value: $start)
            dateRow("shopPeriod.to", value: $end)
        }
    }

    private func dateRow(_ title: LocalizedStringKey, value: Binding<LocalDate>) -> some View {
        DatePicker(title, selection: Binding(
            get: { JerusalemTime.start(of: value.wrappedValue).addingTimeInterval(12 * 3600) },
            set: { value.wrappedValue = JerusalemTime.day(of: $0) }), displayedComponents: .date)
    }
}

private func dayTitle(_ day: LocalDate) -> String {
    let date = JerusalemTime.start(of: day).addingTimeInterval(12 * 3600)
    return date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)
        .locale(Locale(identifier: AppLocale.current.rawValue)))
}

private func statRow(_ title: LocalizedStringKey, _ value: String) -> some View {
    LabeledContent(title) {
        Text(verbatim: value).monospacedDigit().foregroundStyle(BrandColor.ink)
    }
    .font(.subheadline)
}

// MARK: production list

struct ProductionScreen: View {
    @Environment(AppModel.self) private var app
    @State private var model: ProductionModel?

    var body: some View {
        Group {
            if let model { ProductionView(model: model) } else { ProgressView() }
        }
        .task {
            if model == nil { model = ProductionModel(api: app.api, locale: AppLocale.current.rawValue) }
        }
    }
}

/// "רשימת הכנה": how many of each product + options to prepare, per time slot and place, then
/// the day's totals (the web's `ProductionList`).
struct ProductionView: View {
    @Bindable var model: ProductionModel

    var body: some View {
        SitePage(title: Text("hub.production")) {
            SiteSections {
                Section {
                    DayStepper(day: $model.day) { model.step($0) }
                    if model.stands.count > 1 {
                        LabeledContent("production.stand") {
                            Picker("production.stand", selection: $model.branch) {
                                Text("production.allStands").tag(UUID?.none)
                                ForEach(model.stands) { b in Text(verbatim: b.name).tag(UUID?.some(b.id)) }
                            }
                                .labelsHidden()
                        }
                    }
                } header: {
                    Text("production.title \(dayTitle(model.day))").textCase(nil)
                } footer: {
                    if let p = model.production { Text("production.orders \(p.orders)").monospacedDigit() }
                }
                if let problem = model.problem {
                    ProblemBanner(error: problem) { Task { await model.load() } }
                        .sitePlain()
                }
                if let p = model.production {
                    if p.groups.isEmpty {
                        EmptyState(title: "production.emptyTitle", message: "production.emptyBody", symbol: "frying.pan")
                            .frame(minHeight: 220)
                            .sitePlain()
                    } else {
                        ForEach(p.groups) { g in
                            Section {
                                ForEach(g.rows) { r in row(r) }
                            } header: {
                                HStack {
                                    Text(verbatim: ShopOpsLogic.window(start: g.windowStart, end: g.windowEnd) ?? "")
                                    if g.windowStart == nil { Text("production.anyTime") }
                                    if !g.place.isEmpty { Text(verbatim: "· \(g.place)") }
                                    Spacer()
                                    Text("production.items \(g.total)").monospacedDigit()
                                }
                                .textCase(nil)
                            }
                        }
                        Section {
                            ForEach(p.totals) { r in row(r) }
                        } header: {
                            Text("production.totals").textCase(nil)
                        }
                    }
                } else if model.problem == nil {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 200).sitePlain()
                }
            }
        }
        .background(Backdrop())
        .refreshable { await model.load() }
        .task { await model.loadBranches() }
        .task(id: model.queryKey) { await model.load() }
    }

    private func row(_ r: ProductionRowOut) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s3) {
            Text(verbatim: String(r.quantity))
                .font(.title3.weight(.bold)).monospacedDigit()
                .frame(minWidth: 40, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: r.name).font(.body.weight(.semibold))
                if !r.optionsLabel.isEmpty {
                    Text(verbatim: r.optionsLabel).font(.caption).foregroundStyle(BrandColor.inkMuted)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: delivery run

struct DeliveriesScreen: View {
    @Environment(AppModel.self) private var app
    @State private var model: DeliveriesModel?

    var body: some View {
        Group {
            if let model { DeliveriesView(model: model) } else { ProgressView() }
        }
        .task {
            if model == nil { model = DeliveriesModel(api: app.api, locale: AppLocale.current.rawValue) }
        }
    }
}

/// "משלוחים": the day's run by time window: who gets it, the address (opens Maps), the phone
/// (calls), what goes, the card, paid or the amount to collect, and the courier; share as text.
struct DeliveriesView: View {
    @Environment(\.fmt) private var fmt
    @Environment(\.openURL) private var openURL
    @Bindable var model: DeliveriesModel

    var body: some View {
        SitePage(title: Text("hub.deliveries")) {
            SiteSections {
                Section {
                    DayStepper(day: $model.day) { model.step($0) }
                    if !model.couriers.isEmpty {
                        LabeledContent("deliveries.courier") {
                            Picker("deliveries.courier", selection: $model.courier) {
                                Text("deliveries.everyone").tag(UUID?.none)
                                ForEach(model.couriers) { w in Text(verbatim: w.name).tag(UUID?.some(w.id)) }
                            }
                                .labelsHidden()
                        }
                    }
                } header: {
                    Text("deliveries.title \(dayTitle(model.day))").textCase(nil)
                }
                if let problem = model.problem {
                    ProblemBanner(error: problem) { Task { await model.load() } }
                        .sitePlain()
                }
                if model.loaded && model.rows.isEmpty && model.problem == nil {
                    EmptyState(title: "deliveries.emptyTitle", message: "deliveries.emptyBody", symbol: "truck.box")
                        .frame(minHeight: 220)
                        .sitePlain()
                } else if !model.loaded {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 200).sitePlain()
                }
                ForEach(model.rows) { r in
                    Section { VStack(alignment: .leading, spacing: Space.s2) { card(r) } }
                }
            }
        }
        .background(Backdrop())
        .toolbar {
            if !model.rows.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: ShopOpsLogic.shareText(model.rows, cardLabel: String(localized: "deliveries.card"))) {
                        Label("deliveries.share", icon: "square.and.arrow.up")
                    }
                }
            }
        }
        .refreshable { await model.load() }
        .task { await model.loadWorkers() }
        .task(id: model.queryKey) { await model.load() }
    }

    @ViewBuilder
    private func card(_ r: ShopDeliveryOut) -> some View {
        HStack {
            Text(verbatim: "#\(r.number)").font(.headline).monospacedDigit()
            if let w = ShopOpsLogic.window(start: r.windowStart, end: r.windowEnd) {
                Text(verbatim: w).font(.subheadline.weight(.semibold)).monospacedDigit()
            }
            Spacer()
            if r.paymentStatus == "paid" {
                ToneBadge(text: Text("deliveries.paid"), tone: .success)
            } else {
                Text(verbatim: fmt.money(r.totalAgorot)).font(.subheadline.weight(.semibold)).monospacedDigit()
            }
        }
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: r.toName).font(.body.weight(.semibold))
            if let phone = r.toPhone, !phone.isEmpty, let url = URL(string: "tel:\(phone)") {
                Button { openURL(url) } label: {
                    Label(fmt.phone(phone), systemImage: "phone")
                }
                .font(.subheadline)
            }
        }
        if !r.fullAddress.isEmpty {
            Button {
                let query = r.fullAddress.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
                if let url = URL(string: "https://maps.apple.com/?q=\(query)") { openURL(url) }
            } label: {
                Label(r.fullAddress, systemImage: "mappin.and.ellipse")
            }
            .font(.subheadline)
        }
        Text(verbatim: r.items).font(.subheadline)
        if let card = r.cardMessage, !card.isEmpty {
            Label {
                Text(verbatim: card)
            } icon: {
                BrandIcon("envelope")
            }
            .font(.subheadline)
            .foregroundStyle(BrandColor.inkMuted)
        }
        if let courier = r.courierName, !courier.isEmpty {
            LabeledContent("deliveries.courier") { Text(verbatim: courier) }
                .font(.subheadline)
        }
    }
}

// MARK: clock shifts

struct ShopShiftsScreen: View {
    @Environment(AppModel.self) private var app
    @State private var model: ShopShiftsModel?

    var body: some View {
        Group {
            if let model { ShopShiftsView(model: model) } else { ProgressView() }
        }
        .task { if model == nil { model = ShopShiftsModel(api: app.api) } }
    }
}

/// "משמרות": who is on shift now, the period's shifts (hours, cash / Bit / card, expected and
/// counted cash, the difference) and fixing a forgotten clock-out with a reason (audited).
struct ShopShiftsView: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: ShopShiftsModel
    @State private var fixing: PosShiftOut?

    var body: some View {
        SitePage(title: Text("hub.shopShifts")) {
            SiteSections {
                Section("shopShifts.nowTitle") {
                    if model.onShift.isEmpty {
                        Text("shopShifts.nobody").foregroundStyle(BrandColor.inkMuted)
                    }
                    ForEach(model.onShift) { s in
                        HStack {
                            Text(verbatim: s.personName)
                            Spacer()
                            Text("shopShifts.since \(fmt.clock(s.openedAt))")
                                .font(.caption).foregroundStyle(BrandColor.inkMuted).monospacedDigit()
                            if s.sales > 0 {
                                Text("shopShifts.salesN \(s.sales)").font(.caption).foregroundStyle(BrandColor.inkMuted)
                            }
                        }
                    }
                }
                Section {
                    PeriodPickerRows(period: $model.period, start: $model.customStart, end: $model.customEnd)
                } footer: {
                    Text("shopShifts.fixHint")
                }
                if let problem = model.problem {
                    ProblemBanner(error: problem) { Task { await model.load() } }
                        .sitePlain()
                }
                if let shifts = model.shifts {
                    if shifts.isEmpty {
                        EmptyState(title: "shopShifts.empty", message: "shopShifts.fixHint", symbol: "clock")
                            .frame(minHeight: 200)
                            .sitePlain()
                    }
                    // A card each, and only those on screen: a month of a chain is hundreds.
                    LazyVStack(spacing: Space.s4) {
                        ForEach(shifts) { s in
                            ShiftRow(shift: s)
                                .brandSection()
                                .contentShape(Rectangle())
                                .onTapGesture { fixing = s }
                                .accessibilityAddTraits(.isButton)
                        }
                    }
                    .sitePlain()
                } else if model.problem == nil {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 200).sitePlain()
                }
            }
        }
        .background(Backdrop())
        .refreshable { await model.load() }
        .task(id: model.queryKey) { await model.load() }
        .sheet(item: $fixing) { s in ShiftFixSheet(model: model, shift: s) }
    }
}

/// One shift: who, when, hours, the money by method, expected vs counted cash and the gap.
struct ShiftRow: View {
    @Environment(\.fmt) private var fmt
    let shift: PosShiftOut

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            HStack {
                Text(verbatim: shift.personName).font(.body.weight(.semibold))
                Spacer()
                if shift.fixed == true { ToneBadge(text: Text("shopShifts.fixed"), tone: .info) }
                if let tone = ShopOpsLogic.differenceTone(shift.differenceAgorot), let diff = shift.differenceAgorot {
                    ToneBadge(text: Text(verbatim: fmt.signedMoney(diff)), tone: tone)
                }
            }
            Text(verbatim: when).font(.caption).foregroundStyle(BrandColor.inkMuted).monospacedDigit()
            Grid(alignment: .leading, horizontalSpacing: Space.s3, verticalSpacing: 2) {
                GridRow {
                    cell("shopShifts.hours", fmt.number(shift.hours))
                    cell("shopShifts.cash", fmt.money(shift.cashAgorot))
                    cell("shopShifts.bit", fmt.money(shift.bitAgorot))
                }
                GridRow {
                    cell("shopShifts.card", fmt.money(shift.cardAgorot))
                    cell("shopShifts.expected", fmt.money(shift.expectedCashAgorot))
                    if let counted = shift.countedCashAgorot {
                        cell("shopShifts.counted", fmt.money(counted))
                    } else {
                        VStack(alignment: .leading) {
                            Text("shopShifts.counted").font(.caption2).foregroundStyle(BrandColor.inkMuted)
                            Text("shopShifts.open").font(.subheadline.weight(.semibold)).foregroundStyle(BrandColor.warning)
                        }
                    }
                }
            }
        }
    }

    private var when: String {
        let start = shift.openedAt.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)
            .locale(Locale(identifier: AppLocale.current.rawValue)))
        let end = shift.closedAt.map { " – \(fmt.clock($0))" } ?? ""
        return "\(start) \(fmt.clock(shift.openedAt))\(end)"
    }

    private func cell(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading) {
            Text(title).font(.caption2).foregroundStyle(BrandColor.inkMuted)
            Text(verbatim: value).font(.subheadline.weight(.semibold)).monospacedDigit()
        }
    }
}

/// Fixing a forgotten clock-out: the end time, the counted cash (optional) and a reason.
struct ShiftFixSheet: View {
    @Environment(\.dismiss) private var dismiss
    let model: ShopShiftsModel
    let shift: PosShiftOut
    @State private var closedAt: Date
    @State private var counted = ""
    @State private var note = ""

    init(model: ShopShiftsModel, shift: PosShiftOut) {
        self.model = model
        self.shift = shift
        _closedAt = State(initialValue: shift.closedAt ?? max(shift.openedAt.addingTimeInterval(3600), shift.openedAt))
    }

    private var countedAgorot: Int? { counted.isEmpty ? nil : Money.parse(counted) }
    private var valid: Bool {
        ShopOpsLogic.canFix(shift, closedAt: closedAt, note: note) && (counted.isEmpty || countedAgorot != nil)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("shopShifts.closedAt", selection: $closedAt, in: shift.openedAt..., displayedComponents: [.date, .hourAndMinute])
                    TextField("shopShifts.counted", text: $counted)
                        .keyboardType(.decimalPad)
                        .ltrInput(.leading)
                    TextField("shopShifts.note", text: $note, axis: .vertical)
                        .lineLimit(1...3)
                } footer: {
                    Text("shopShifts.fixHint")
                }
                if let problem = model.fixProblem { Section { ProblemBanner(error: problem) } }
            }
            .siteGround()
            .navigationTitle(Text("shopShifts.fixTitle \(shift.personName)"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.close", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("shopShifts.fixSave") {
                        Task {
                            if await model.fix(shift, closedAt: closedAt, countedAgorot: countedAgorot, note: note) {
                                dismiss()
                            }
                        }
                    }
                    .disabled(!valid || model.saving)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: workers' sales

struct ShopWorkersScreen: View {
    @Environment(AppModel.self) private var app
    @State private var model: WorkerBoardModel?

    var body: some View {
        Group {
            if let model { ShopWorkersView(model: model) } else { ProgressView() }
        }
        .task {
            if model == nil {
                model = WorkerBoardModel(api: app.api, showBoard: app.session.capabilities.isOwner)
            }
        }
    }
}

/// "עובדים": the owner's sales leaderboard for the period (estimates, not payroll) and every
/// worker, each opening their own report. Managers add a worker or edit one's details, rates and
/// stands here (`WorkerFormSheet`); owners export the period's report. Invites and roles stay on
/// the employees screen (`EmployeesView`).
struct ShopWorkersView: View {
    @Environment(\.fmt) private var fmt
    @Environment(AppModel.self) private var app
    @Bindable var model: WorkerBoardModel
    /// The details form (WP5): a worker's id, or nil for a new one.
    @State private var editing: WorkerFormTarget?

    var body: some View {
        SitePage(title: Text("hub.shopWorkers")) {
            SiteSections {
                if model.showBoard {
                    Section {
                        PeriodPickerRows(period: $model.period, start: $model.customStart, end: $model.customEnd)
                    } header: {
                        Text("shopWorkers.leaderboard").textCase(nil)
                    } footer: {
                        Text("shopWorkers.estimateNote")
                    }
                    if let problem = model.problem {
                        ProblemBanner(error: problem) { Task { await model.load() } }
                            .sitePlain()
                    }
                    if let board = model.board {
                        Section {
                            ForEach(Array(board.rows.enumerated()), id: \.element.id) { index, r in
                                boardRow(rank: index + 1, r)
                            }
                        }
                    }
                    Section {
                        WorkerExportButton(start: model.range.start, end: model.range.end)
                    } footer: {
                        Text("team.export.footer")
                    }
                }
                Section("shopWorkers.workers") {
                    if model.workers.isEmpty {
                        Text("shopWorkers.emptyBody").foregroundStyle(BrandColor.inkMuted)
                    }
                    ForEach(model.workers) { w in
                        HStack(spacing: Space.s2) {
                            NavigationLink {
                                WorkerReportScreen(workerID: w.id)
                            } label: {
                                HStack {
                                    Text(verbatim: w.name)
                                    Spacer()
                                    if w.onShift { ToneBadge(text: Text("shopWorkers.onShift"), tone: .success) }
                                    if !w.active { ToneBadge(text: Text("shopWorkers.inactive"), tone: .neutral) }
                                }
                            }
                            .buttonStyle(SiteRowStyle())
                            if app.session.capabilities.manageShop {
                                Button { editing = WorkerFormTarget(workerID: w.id) } label: {
                                    BrandIcon("square.and.pencil").frame(minWidth: 44, minHeight: 44)
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(BrandColor.meadow)
                                .accessibilityLabel(Text("team.worker.editDetails"))
                            }
                        }
                    }
                }
            }
        }
        .toolbar {
            if app.session.capabilities.manageShop {
                ToolbarItem(placement: .primaryAction) {
                    Button("team.worker.new", systemImage: "person.badge.plus") {
                        editing = WorkerFormTarget(workerID: nil)
                    }
                }
            }
        }
        .sheet(item: $editing) { target in
            WorkerFormSheet(workerID: target.workerID) { _ in
                Task { await model.reloadWorkers() }
            }
        }
        .background(Backdrop())
        .refreshable { await model.load() }
        .task(id: model.queryKey) { await model.load() }
    }

    @ViewBuilder
    private func boardRow(rank: Int, _ r: WorkerStatsOut) -> some View {
        let label = HStack(spacing: Space.s3) {
            Text(verbatim: String(rank)).font(.headline).monospacedDigit().frame(minWidth: 24)
            VStack(alignment: .leading, spacing: 2) {
                if r.name.isEmpty { Text("shopWorkers.staffMember") } else { Text(verbatim: r.name) }
                Text("shopWorkers.boardLine \(r.sales) \(fmt.number(r.hours))")
                    .font(.caption).foregroundStyle(BrandColor.inkMuted).monospacedDigit()
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(verbatim: fmt.money(r.revenueAgorot)).font(.subheadline.weight(.semibold)).monospacedDigit()
                if let perHour = r.perHourAgorot {
                    Text("shopWorkers.perHourValue \(fmt.money(perHour))")
                        .font(.caption).foregroundStyle(BrandColor.inkMuted).monospacedDigit()
                }
            }
        }
        if r.kind == "worker" {
            NavigationLink { WorkerReportScreen(workerID: r.id) } label: { label }.buttonStyle(SiteRowStyle())
        } else {
            label
        }
    }
}

struct WorkerReportScreen: View {
    @Environment(AppModel.self) private var app
    let workerID: UUID
    @State private var model: WorkerReportModel?

    var body: some View {
        Group {
            if let model { WorkerReportView(model: model) } else { ProgressView() }
        }
        .task { if model == nil { model = WorkerReportModel(api: app.api, workerID: workerID) } }
    }
}

/// One worker's period (the web's `WorkerDetail`): the numbers, the estimates (not payroll), by
/// day, by product, and their shifts.
struct WorkerReportView: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: WorkerReportModel

    var body: some View {
        SitePage(title: Text(verbatim: model.detail?.name ?? "")) {
            SiteSections {
                Section {
                    PeriodPickerRows(period: $model.period, start: $model.customStart, end: $model.customEnd)
                }
                if let problem = model.problem {
                    ProblemBanner(error: problem) { Task { await model.load() } }
                        .sitePlain()
                }
                if let d = model.detail {
                    Section {
                        statRow("shopWorkers.revenue", fmt.money(d.revenueAgorot))
                        statRow("shopWorkers.sales", fmt.number(Double(d.sales)))
                        statRow("shopWorkers.average", fmt.money(d.averageAgorot))
                        if let perHour = d.perHourAgorot { statRow("shopWorkers.perHour", fmt.money(perHour)) }
                        statRow("shopWorkers.hours", fmt.number(d.hours))
                        statRow("shopWorkers.cashDiff", fmt.signedMoney(d.cashDifferenceAgorot))
                        statRow("shopWorkers.voids", fmt.number(Double(d.voids)))
                        statRow("shopWorkers.tips", fmt.money(d.tipsAgorot))
                    } header: {
                        Text(verbatim: d.name).font(.headline).textCase(nil)
                    }
                    if d.wageEstimateAgorot != nil || d.commissionEstimateAgorot != nil {
                        Section {
                            if let wage = d.wageEstimateAgorot { statRow("shopWorkers.wageEstimate", fmt.money(wage)) }
                            if let commission = d.commissionEstimateAgorot {
                                statRow("shopWorkers.commissionEstimate", fmt.money(commission))
                            }
                        } header: {
                            Text("shopWorkers.estimates").textCase(nil)
                        } footer: {
                            Text("shopWorkers.estimateNote")
                        }
                    }
                    if !d.byDay.isEmpty {
                        Section("shopWorkers.byDay") {
                            ForEach(d.byDay, id: \.key) { day in
                                LabeledContent {
                                    Text(verbatim: fmt.money(day.revenueAgorot)).monospacedDigit()
                                } label: {
                                    Text(verbatim: LocalDate(day.key).map(dayTitle) ?? day.key)
                                }
                                .font(.subheadline)
                            }
                        }
                    }
                    if !d.byProduct.isEmpty {
                        Section("shopWorkers.byProduct") {
                            ForEach(d.byProduct, id: \.name) { p in
                                HStack {
                                    Text(verbatim: p.name)
                                    Spacer()
                                    Text("shopWorkers.quantityValue \(p.quantity)")
                                        .foregroundStyle(BrandColor.inkMuted).monospacedDigit()
                                    Text(verbatim: fmt.money(p.revenueAgorot)).monospacedDigit()
                                }
                                .font(.subheadline)
                            }
                        }
                    }
                    if !d.shifts.isEmpty {
                        Section("hub.shopShifts") {
                            SiteLazyRows(items: d.shifts) { s in ShiftRow(shift: s) }
                        }
                    }
                } else if model.problem == nil {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 240).sitePlain()
                }
            }
        }
        .background(Backdrop())
        .refreshable { await model.load() }
        .task(id: model.queryKey) { await model.load() }
    }
}

// MARK: ready-made products

/// `/shop/setup`: the setup's sections (`ShopSetupWP1.swift`), the ready-made products among them.
struct ShopSetupScreen: View {
    var body: some View { ShopSetupHubView() }
}

/// "מוצרים מוכנים" (the web's `TemplatesCard`): one tap adds a product to the shop, always
/// without a price; until the shop is on, the screen says so.
struct ShopTemplatesView: View {
    @Bindable var model: ShopTemplatesModel

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        SitePage(title: Text("shopSetup.templates")) {
            SiteSections {
                Section {
                    Text("shopSetup.body").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
                } footer: {
                    Text("shopSetup.prices")
                }
                if let problem = model.problem {
                    ProblemBanner(error: problem) { Task { await model.load() } }
                        .sitePlain()
                }
                if model.unavailable {
                    Section { Text("shopSetup.unavailable").foregroundStyle(BrandColor.warning) }
                }
                if let added = model.added {
                    Section {
                        Label {
                            Text("shopSetup.added \(added.name(locale: locale))")
                        } icon: {
                            BrandIcon("checkmark.circle.fill").foregroundStyle(BrandColor.success)
                        }
                    }
                }
                if model.templates != nil {
                    ForEach(model.ordered) { tpl in
                        Section { VStack(alignment: .leading, spacing: Space.s2) { row(tpl) } }
                    }
                } else if model.problem == nil {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 200).sitePlain()
                }
            }
        }
        .background(Backdrop())
        .refreshable { await model.load() }
        .task { if model.templates == nil { await model.load() } }
    }

    @ViewBuilder
    private func row(_ tpl: ShopTemplateOut) -> some View {
        HStack(spacing: Space.s2) {
            Text(verbatim: tpl.name(locale: locale)).font(.body.weight(.semibold))
            if tpl.recommended { ToneBadge(text: Text("shopSetup.forYou"), tone: .success) }
            if tpl.preorder { ToneBadge(text: Text("shopSetup.preorder"), tone: .neutral) }
        }
        Text(verbatim: tpl.description(locale: locale)).font(.subheadline).foregroundStyle(BrandColor.inkMuted)
        Button {
            Task { await model.install(tpl) }
        } label: {
            if model.installing == tpl.key {
                ProgressView()
            } else {
                Label("shopSetup.add", icon: "plus.square.on.square")
            }
        }
        .buttonStyle(.brandSecondary)
        .disabled(model.unavailable || model.installing != nil)
    }
}

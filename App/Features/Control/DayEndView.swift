import EponaKit
import SwiftUI

// סגירת יום on the phone (the web's `components/control/DayEnd.tsx`): the same API, the same
// report, the same words. Every number is the API's; `DayEndLogic` only picks tones.

/// Opened from the employees screen's "סגירת יום" and from `/ops/day-end` links.
struct DayEndScreen: View {
    @Environment(AppModel.self) private var app
    var day: LocalDate? = nil

    var body: some View { DayEndHost(api: app.api, day: day) }
}

private struct DayEndHost: View {
    @State private var model: DayEndModel

    init(api: APIClient, day: LocalDate?) { _model = State(initialValue: DayEndModel(api: api, day: day)) }

    var body: some View { DayEndView(model: model) }
}

struct DayEndView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Environment(\.scenePhase) private var scenePhase
    @Bindable var model: DayEndModel
    @State private var confirming = false
    @State private var reopening = false

    private var reopenButton: some View {
        Button { reopening = true } label: {
            Label("control.dayEnd.reopen.button", icon: "arrow.uturn.backward").frame(maxWidth: .infinity, minHeight: 48)
        }
        .buttonStyle(.brandSecondary)
    }

    var body: some View {
        SitePage(title: Text("control.dayEnd.title"), subtitle: "ws.dayEnd.subtitle") {
            HStack(spacing: Space.s2) {
                NavigationLink { SupplierOrderScreen() } label: { Label("nav.supplierOrder", icon: "truck.box") }
                NavigationLink { AccountantScreen() } label: { Label("nav.accountant", icon: "tablecells") }
            }
            .buttonStyle(.brandGhost).controlSize(.small).lineLimit(1).minimumScaleFactor(0.8)
            DayStepper(model: model)
            if let notice = model.notice {
                NoticeBanner(text: notice == .closed ? "control.dayEnd.final.done" : "control.dayEnd.reopen.done")
                    .task(id: notice) {
                        try? await Task.sleep(for: .seconds(4))
                        if !Task.isCancelled { model.notice = nil }
                    }
            }
            if let problem = model.problem {
                if problem.problem?.key == "branch-not-allowed" {
                    Text("control.dayEnd.wholeBusiness").font(.sans(16)).foregroundStyle(BrandColor.inkMuted)
                } else {
                    ProblemBanner(error: problem) { Task { await model.load() } }
                }
            }
            if let d = model.data {
                DayVoiceButton(api: app.api, day: model.day).id(model.day)
                DayEndReportSections(report: d.report, closing: d.closing)
                if let closing = d.closing {
                    if d.canClose && closing.status == "closed" { reopenButton }
                } else if d.canClose {
                    FinalCloseSection(model: model, report: d.report) { confirming = true }
                } else {
                    Text("control.dayEnd.final.readOnly").font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
                }
            } else if model.problem == nil {
                ProgressView().frame(maxWidth: .infinity, minHeight: 240)
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: ControlRoute.dayEndHistory) {
                    Label("control.dayEnd.history", icon: "clock.arrow.circlepath")
                }
            }
        }
        .refreshable { await model.load() }
        .task { await model.load() }
        // Back from the background: read the day again (sales may have come in meanwhile).
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await model.load() } }
        }
        .sheet(isPresented: $confirming) {
            NavigationStack { CloseConfirmSheet(model: model) }
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $reopening) {
            NavigationStack {
                ReopenSheet(busy: model.busy, problem: model.closeProblem) { reason in
                    await model.reopen(reason: reason)
                }
            }
            .presentationDetents([.medium])
        }
    }
}

/// "הקשב לסיכום": the day in the phone's own voice, the words shown under it.
private struct DayVoiceButton: View {
    let day: LocalDate
    @State private var model: DayVoiceModel
    @State private var reader = SummaryReader()

    init(api: APIClient, day: LocalDate) {
        self.day = day
        _model = State(initialValue: DayVoiceModel(api: api))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            if let s = model.summary, SummaryReader.canSpeak(.current) {
                let words = s.text(locale: AppLocale.current.rawValue)
                Button { reader.toggle(words, locale: .current) } label: {
                    Label(reader.speaking ? LocalizedStringKey("dayVoice.stop") : LocalizedStringKey("dayVoice.listen"),
                          systemImage: reader.speaking ? "stop.fill" : "speaker.wave.2")
                        .frame(minHeight: 44)
                }
                .buttonStyle(.brandSecondary)
                if reader.speaking { Text(verbatim: words).font(.sans(15, relativeTo: .subheadline)).foregroundStyle(BrandColor.ink) }
            }
        }
        .task {
            model.day = day
            await model.load()
        }
        .onDisappear { if reader.speaking { reader.toggle("", locale: .current) } }
    }
}

/// "‹ יום רביעי, 7 באוקטובר ›": a day back, or forward up to today.
private struct DayStepper: View {
    let model: DayEndModel

    var body: some View {
        HStack(spacing: Space.s2) {
            Button { Task { await model.previousDay() } } label: {
                Image(systemName: "chevron.forward").frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel(Text("control.dayEnd.prevDay"))
            Spacer(minLength: 0)
            Group {
                if model.isToday {
                    Text("control.dayEnd.today")
                } else {
                    Text(verbatim: DayEndText.title(model.day))
                }
            }
            .font(.headline)
            .foregroundStyle(BrandColor.ink)
            Spacer(minLength: 0)
            Button { Task { await model.nextDay() } } label: {
                Image(systemName: "chevron.backward").frame(minWidth: 44, minHeight: 44)
            }
            .disabled(!model.canGoForward)
            .accessibilityLabel(Text("control.dayEnd.nextDay"))
        }
        .buttonStyle(.brandRound)
        // In RTL "forward" points left: chevron.forward / backward follow the layout direction.
    }
}

enum DayEndText {
    /// "יום רביעי, 7 באוקטובר" in the app's language, on the Jerusalem calendar.
    static func title(_ day: LocalDate) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: AppLocale.current.rawValue)
        f.timeZone = TimeZone(identifier: "Asia/Jerusalem")
        f.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        return f.string(from: JerusalemTime.start(of: day).addingTimeInterval(12 * 3600))
    }

    static func moment(_ date: Date) -> String {
        DayEndText.title(JerusalemTime.day(of: date)) + " · " + Bidi.ltr(JerusalemTime.clock(date))
    }
}

// MARK: the report (today, a past day or a frozen close)

struct DayEndReportSections: View {
    @Environment(\.fmt) private var fmt
    let report: DayEndReportOut
    let closing: DayClosingOut?

    var body: some View {
        let s = report.summary
        let state = DayEndLogic.headline(report, closing: closing)
        HeadlineCard(report: report, closing: closing, state: state)
        VStack(spacing: Space.s1) {
            BrandIcon("banknote").font(.sans(24))
            Text("control.dayEnd.net").font(.sansSemibold(15, relativeTo: .subheadline))
            Text(verbatim: fmt.money(s.netAgorot))
                .font(.display(40, relativeTo: .largeTitle))
                .monospacedDigit()
                .foregroundStyle(s.netAgorot < 0 ? BrandColor.danger : BrandColor.meadowStrong)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text("control.dayEnd.revenueLine \(fmt.money(s.revenueAgorot))")
                .font(.sans(15, relativeTo: .subheadline)).monospacedDigit()
        }
        .foregroundStyle(BrandColor.meadowStrong)
        .padding(Space.s4)
        .frame(maxWidth: .infinity)
        .background(BrandColor.meadowSoft, in: .rect(cornerRadius: Radius.lg))
        .accessibilityElement(children: .combine)
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
            DayEndTile(title: "control.dayEnd.tile.cash", value: fmt.money(s.cashAgorot), method: "cash")
            DayEndTile(title: "control.dayEnd.tile.bit", value: fmt.money(s.bitAgorot), method: "bit")
            DayEndTile(title: "control.dayEnd.tile.paybox", value: fmt.money(s.payboxAgorot), method: "paybox")
            if s.cardAgorot != 0 { DayEndTile(title: "control.dayEnd.tile.card", value: fmt.money(s.cardAgorot), method: "card") }
            DayEndTile(title: "control.dayEnd.tile.units", value: "\(s.units)")
            DayEndTile(title: "control.dayEnd.tile.sales", value: "\(s.salesCount ?? 0)")
            DayEndTile(title: "control.dayEnd.tile.discounts", value: fmt.money(s.discountsAgorot))
        }
        if let checks = report.checklist, !checks.isEmpty { ChecklistSection(checks: checks) }
        if !report.warnings.isEmpty { WarningsSection(warnings: report.warnings) }
        SiteCard(title: "control.dayEnd.how") {
            VStack(spacing: 0) {
                DayEndStep(label: "control.dayEnd.step.revenue", value: fmt.money(s.revenueAgorot))
                DayEndStep(label: "control.dayEnd.step.goods", value: fmt.money(-s.goodsAgorot), minus: true)
                DayEndStep(label: "control.dayEnd.step.wages", value: fmt.money(-s.wagesAgorot), minus: true)
                DayEndStep(label: "control.dayEnd.step.bonuses", value: fmt.money(-s.bonusesAgorot), minus: true)
                DayEndStep(label: "control.dayEnd.step.expenses", value: fmt.money(-s.expensesAgorot), minus: true)
                DayEndStep(label: "control.dayEnd.step.net", value: fmt.money(s.netAgorot), strong: true)
            }
        }
        EmployeesSection(rows: report.employees)
        if let stands = report.stands, !stands.isEmpty { StandsSection(stands: stands) }
        PaymentsSection(payments: report.payments)
        ExtrasSection(transfers: report.transfers, bonuses: report.bonuses ?? [])
    }
}

private struct HeadlineCard: View {
    let report: DayEndReportOut
    let closing: DayClosingOut?
    let state: DayEndLogic.Headline

    var body: some View {
        let tone = DayEndLogic.headlineTone(state)
        let open = DayEndLogic.openChecks(report).count
        HStack(alignment: .top, spacing: Space.s3) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(tone.color)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.s1) {
                Group {
                    switch state {
                    case .closed: Text("control.dayEnd.headline.closed")
                    case .blocked: Text("control.dayEnd.headline.blocked")
                    case .clean: Text("control.dayEnd.headline.clean")
                    case .check: Text("control.dayEnd.headline.check \(report.warnings.count)")
                    case .problem: Text("control.dayEnd.headline.problem \(report.warnings.count)")
                    }
                }
                .font(.display(19, relativeTo: .headline))
                .foregroundStyle(tone.color)
                if let closing {
                    Text("control.dayEnd.closedBy \(closing.closedByName.isEmpty ? "—" : closing.closedByName) \(DayEndText.moment(closing.closedAt))")
                        .font(.footnote)
                    if closing.status == "reopened", let at = closing.reopenedAt {
                        Text("control.dayEnd.reopenedBy \(closing.reopenedByName ?? "—") \(DayEndText.moment(at))")
                            .font(.footnote)
                    }
                    if let reason = closing.overrideReason {
                        Text("control.dayEnd.overrideNote \(reason)").font(.footnote)
                    }
                    if let note = closing.note {
                        Text("control.dayEnd.note \(note)").font(.footnote)
                    }
                    if let reason = closing.reopenReason {
                        Text("control.dayEnd.reopenReason \(reason)").font(.footnote)
                    }
                    if let changes = closing.changes, !changes.isEmpty {
                        ChangesList(changes: changes)
                    }
                } else {
                    Group {
                        switch state {
                        case .blocked: Text("control.dayEnd.sub.blocked \(open)")
                        case .clean: Text("control.dayEnd.sub.clean")
                        case .check: Text("control.dayEnd.sub.check")
                        case .problem: Text("control.dayEnd.sub.problem")
                        case .closed: EmptyView()
                        }
                    }
                    .font(.footnote)
                }
            }
            .foregroundStyle(BrandColor.ink)
            Spacer(minLength: 0)
        }
        .padding(Space.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tone.color.opacity(0.12), in: .rect(cornerRadius: Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(tone.color.opacity(0.35), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        switch state {
        case .closed: "lock.fill"
        case .clean: "checkmark.circle.fill"
        case .blocked, .problem: "xmark.octagon.fill"
        case .check: "exclamationmark.triangle.fill"
        }
    }
}

/// What a re-close changed against the reopened close before it.
private struct ChangesList: View {
    @Environment(\.fmt) private var fmt
    let changes: [DayEndChangeOut]

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("control.dayEnd.changes").font(.footnote.weight(.semibold))
            ForEach(changes) { c in
                Text("control.dayEnd.change \(String(localized: DayEndCopy.field(c.field))) \(show(c, c.before)) \(show(c, c.after))")
                    .font(.footnote)
                    .monospacedDigit()
            }
        }
    }

    private func show(_ c: DayEndChangeOut, _ v: Int) -> String {
        ["sales_count", "units", "discrepancies"].contains(c.field) ? "\(v)" : fmt.money(v)
    }
}

private struct ChecklistSection: View {
    @Environment(\.fmt) private var fmt
    let checks: [DayEndCheckOut]

    var body: some View {
        SiteCard(title: "control.dayEnd.checklist") {
            ForEach(checks) { c in
                let tone = DayEndLogic.checkTone(c)
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(DayEndCopy.check(c, money: fmt.money(c.amountAgorot ?? 0)))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(BrandColor.ink)
                        if !c.ok, let names = c.names, !names.isEmpty {
                            Text(verbatim: names.joined(separator: ", "))
                                .font(.footnote)
                                .foregroundStyle(BrandColor.inkMuted)
                        }
                    }
                } icon: {
                    Image(systemName: c.info == true ? "info.circle.fill" : (c.ok ? "checkmark.circle.fill" : "xmark.circle.fill"))
                        .foregroundStyle(tone.color)
                }
                .toneWash(tone)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

private struct WarningsSection: View {
    @Environment(\.fmt) private var fmt
    let warnings: [DayEndWarningOut]

    var body: some View {
        SiteCard(title: "control.dayEnd.warnings") {
            ForEach(warnings) { w in
                let tone: Tone = w.severity == "error" ? .danger : .warning
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(DayEndCopy.warning(w, money: fmt.signedMoney(w.amountAgorot)))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(BrandColor.ink)
                        if !w.names.isEmpty {
                            Text(verbatim: w.names.joined(separator: ", "))
                                .font(.footnote)
                                .foregroundStyle(BrandColor.inkMuted)
                        }
                    }
                } icon: {
                    Image(systemName: w.severity == "error" ? "xmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(tone.color)
                }
                .toneWash(tone)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

private struct EmployeesSection: View {
    @Environment(\.fmt) private var fmt
    let rows: [DayEndEmployeeOut]

    var body: some View {
        SiteCard(title: "control.dayEnd.employees") {
            if rows.isEmpty {
                Text("control.dayEnd.emp.empty").foregroundStyle(BrandColor.inkMuted)
            }
            ForEach(rows) { e in
                let tone = DayEndLogic.cashTone(e.status)
                VStack(alignment: .leading, spacing: Space.s2) {
                    HStack(spacing: Space.s2) {
                        Text(verbatim: e.name).font(.body.weight(.semibold)).foregroundStyle(BrandColor.ink)
                        Text(verbatim: e.branchName).font(.footnote).foregroundStyle(BrandColor.inkMuted)
                        Spacer(minLength: 0)
                        ToneBadge(text: Text(DayEndCopy.cashStatus(e.status)), tone: tone)
                    }
                    Grid(alignment: .leading, horizontalSpacing: Space.s3, verticalSpacing: Space.s1) {
                        GridRow {
                            Cell(label: "control.dayEnd.emp.cashExpected", value: fmt.money(e.expectedCashAgorot))
                            Cell(label: "control.dayEnd.emp.counted",
                                 value: e.countedCashAgorot.map { fmt.money($0) } ?? String(localized: "control.dayEnd.emp.notCounted"))
                        }
                        GridRow {
                            Cell(label: "control.dayEnd.emp.difference",
                                 value: e.differenceAgorot.map { fmt.signedMoney($0) } ?? "—", tone: tone, strong: true)
                            Cell(label: "control.dayEnd.emp.total", value: fmt.money(e.totalSalesAgorot), strong: true)
                        }
                        GridRow {
                            Cell(label: "control.dayEnd.emp.bit", value: fmt.money(e.bitAgorot))
                            Cell(label: "control.dayEnd.emp.paybox", value: fmt.money(e.payboxAgorot))
                        }
                        GridRow {
                            Cell(label: "control.dayEnd.emp.unitsSold", value: "\(e.unitsSold ?? 0)")
                            Cell(label: "control.dayEnd.emp.stockLeft", value: "\(e.stockLeft ?? 0)")
                        }
                    }
                }
                .toneEdge(tone)
                .accessibilityElement(children: .combine)
            }
            Text("control.dayEnd.emp.hint").font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
        }
    }
}

private struct StandsSection: View {
    @Environment(\.fmt) private var fmt
    let stands: [DayEndStandOut]

    var body: some View {
        SiteCard(title: "control.dayEnd.stands") {
            ForEach(stands) { s in
                VStack(alignment: .leading, spacing: Space.s2) {
                    HStack {
                        Text(verbatim: s.name).font(.body.weight(.semibold)).foregroundStyle(BrandColor.ink)
                        Spacer(minLength: 0)
                        Text("control.dayEnd.stand.people \(s.employees)").font(.footnote).foregroundStyle(BrandColor.inkMuted)
                    }
                    Grid(alignment: .leading, horizontalSpacing: Space.s3, verticalSpacing: Space.s1) {
                        GridRow {
                            Cell(label: "control.dayEnd.stand.revenue", value: fmt.money(s.revenueAgorot), strong: true)
                            Cell(label: "control.dayEnd.stand.sales", value: "\(s.salesCount)")
                        }
                        GridRow {
                            Cell(label: "control.dayEnd.stand.sold", value: "\(s.unitsSold)")
                            Cell(label: "control.dayEnd.stand.left", value: "\(s.stockLeft)")
                        }
                    }
                    if let lines = s.products, !lines.isEmpty {
                        DisclosureGroup("control.dayEnd.stand.products") {
                            ForEach(lines) { l in
                                LabeledContent {
                                    Text(verbatim: "\(l.left)").monospacedDigit().foregroundStyle(BrandColor.ink)
                                } label: {
                                    Text(verbatim: AppLocale.current == .en && !l.nameEn.isEmpty ? l.nameEn : l.nameHe)
                                }
                                .font(.subheadline)
                            }
                        }
                        .font(.subheadline.weight(.semibold))
                    } else {
                        Text("control.dayEnd.stand.empty").font(.footnote).foregroundStyle(BrandColor.inkMuted)
                    }
                }
                .toneEdge(.neutral)
            }
        }
    }
}

private struct PaymentsSection: View {
    @Environment(\.fmt) private var fmt
    let payments: DayEndPaymentsOut

    var body: some View {
        SiteCard(title: "control.dayEnd.payments") {
            if payments.transactions == 0 {
                Text("control.dayEnd.pay.none").foregroundStyle(BrandColor.inkMuted)
            } else {
                DayEndStep(label: "control.dayEnd.pay.transactions", value: "\(payments.transactions)")
                DayEndStep(label: "control.dayEnd.pay.total", value: fmt.money(payments.totalAgorot))
                DayEndStep(label: "control.dayEnd.pay.verified",
                           value: "\(payments.verifiedCount) · \(fmt.money(payments.verifiedAgorot))")
                ForEach(payments.buckets) { b in
                    let tone = DayEndLogic.bucketTone(b.bucket)
                    HStack {
                        Text(DayEndCopy.bucket(b.bucket)).font(.sansSemibold(15, relativeTo: .subheadline)).foregroundStyle(BrandColor.ink)
                        Spacer(minLength: 0)
                        Text(verbatim: "\(b.count) · \(fmt.money(b.amountAgorot))")
                            .font(.sansSemibold(15, relativeTo: .subheadline))
                            .monospacedDigit()
                            .foregroundStyle(BrandColor.ink)
                    }
                    .toneEdge(tone, ground: tone.color.opacity(0.08))
                }
                if payments.unresolved > 0 {
                    NavigationLink(value: ControlRoute.proofs) {
                        Label("control.dayEnd.pay.open", systemImage: "doc.text.magnifyingglass")
                    }
                }
            }
        }
    }
}

private struct ExtrasSection: View {
    @Environment(\.fmt) private var fmt
    let transfers: DayEndTransfersOut?
    let bonuses: [DayEndBonusOut]

    var body: some View {
        SiteCard(title: "control.dayEnd.extras") {
            if let t = transfers, (t.done ?? 0) + (t.pending ?? 0) + (t.suggested ?? 0) > 0 {
                Label("control.dayEnd.extras.done \(t.done ?? 0) \(t.doneUnits ?? 0)", icon: "arrow.left.arrow.right")
                    .foregroundStyle(BrandColor.ink)
                if (t.pending ?? 0) > 0 {
                    Label("control.dayEnd.extras.pending \(t.pending ?? 0) \(t.pendingUnits ?? 0)", icon: "hourglass")
                        .foregroundStyle(BrandColor.warning)
                }
                if (t.suggested ?? 0) > 0 {
                    Label("control.dayEnd.extras.suggested \(t.suggestedDone ?? 0) \(t.suggested ?? 0)", icon: "sparkles")
                        .foregroundStyle(BrandColor.inkMuted)
                }
            } else {
                Text("control.dayEnd.extras.noTransfers").foregroundStyle(BrandColor.inkMuted)
            }
            if bonuses.isEmpty {
                Text("control.dayEnd.extras.noBonuses").foregroundStyle(BrandColor.inkMuted)
            } else {
                ForEach(Array(bonuses.enumerated()), id: \.offset) { _, b in
                    LabeledContent {
                        Text(verbatim: fmt.money(b.amountAgorot)).monospacedDigit().foregroundStyle(BrandColor.ink)
                    } label: {
                        Text("control.dayEnd.extras.bonusLine \(b.name.isEmpty ? "—" : b.name) \(b.place) \(b.competition)")
                    }
                    .font(.subheadline)
                }
            }
        }
        .font(.subheadline)
    }
}

// MARK: the final close

private struct FinalCloseSection: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: DayEndModel
    let report: DayEndReportOut
    let onClose: () -> Void

    var body: some View {
        let s = report.summary
        let open = DayEndLogic.openChecks(report)
        SiteCard(title: "control.dayEnd.final") {
            DayEndStep(label: "control.dayEnd.step.revenue", value: fmt.money(s.revenueAgorot))
            DayEndStep(label: "control.dayEnd.final.byMethod",
                       value: "\(fmt.money(s.cashAgorot)) · \(fmt.money(s.bitAgorot)) · \(fmt.money(s.payboxAgorot))")
            DayEndStep(label: "control.dayEnd.step.goods", value: fmt.money(-s.goodsAgorot))
            DayEndStep(label: "control.dayEnd.step.wages", value: fmt.money(-s.wagesAgorot))
            DayEndStep(label: "control.dayEnd.step.bonuses", value: fmt.money(-s.bonusesAgorot))
            DayEndStep(label: "control.dayEnd.step.expenses", value: fmt.money(-s.expensesAgorot))
            DayEndStep(label: "control.dayEnd.step.net", value: fmt.money(s.netAgorot), strong: true)
            DayEndStep(label: "control.dayEnd.final.cashDiff",
                       value: report.discrepancies > 0 ? fmt.signedMoney(report.discrepancyAgorot) : String(localized: "control.dayEnd.final.none"),
                       tone: report.discrepancyAgorot < 0 ? .danger : (report.discrepancies > 0 ? .warning : .success))
            DayEndStep(label: "control.dayEnd.final.unverified",
                       value: report.payments.unresolved > 0 ? "\(report.payments.unresolved)" : String(localized: "control.dayEnd.final.none"),
                       tone: report.payments.unresolved > 0 ? .warning : .success)
            TextField("control.dayEnd.final.note", text: $model.note, axis: .vertical)
                .lineLimit(1...3)
                .fieldStyle()
            if !open.isEmpty {
                VStack(alignment: .leading, spacing: Space.s1) {
                    Label("control.dayEnd.final.blockedTitle", systemImage: "xmark.octagon.fill")
                        .font(.headline)
                        .foregroundStyle(BrandColor.danger)
                    ForEach(open) { c in
                        Text(verbatim: "• " + String(localized: DayEndCopy.check(c, money: fmt.money(c.amountAgorot ?? 0)))
                             + ((c.names ?? []).isEmpty ? "" : " · " + (c.names ?? []).joined(separator: ", ")))
                            .font(.footnote)
                            .foregroundStyle(BrandColor.ink)
                    }
                }
                .padding(.vertical, Space.s1)
            }
            Button(action: onClose) {
                Label(open.isEmpty ? "control.dayEnd.final.close" : "control.dayEnd.final.overrideButton", systemImage: "lock.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.brandPrimary)
            Text("control.dayEnd.final.closeHint").font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
        }
    }
}

/// The close's confirmation: with an open checklist line it asks the manager for a reason.
private struct CloseConfirmSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: DayEndModel

    var body: some View {
        let report = model.data?.report
        let blocked = report?.blocked == true
        let open = report.map { DayEndLogic.openChecks($0).count } ?? 0
        Form {
            Section {
                if blocked {
                    Text("control.dayEnd.final.overrideBody \(open)")
                } else if let r = report, DayEndLogic.needsAcknowledge(r) {
                    Text("control.dayEnd.final.confirmWarn \(r.warnings.count)")
                } else {
                    Text("control.dayEnd.final.confirmBody")
                }
            }
            if blocked {
                Section {
                    TextField("control.dayEnd.final.overrideReason", text: $model.overrideReason, axis: .vertical)
                        .lineLimit(2...4)
                } footer: {
                    Text("control.dayEnd.final.overrideHint")
                }
            }
            if let problem = model.closeProblem {
                ProblemBanner(error: problem).listRowBackground(Color.clear)
            }
        }
        .siteGround()
        .navigationTitle(Text(blocked ? "control.dayEnd.final.overrideTitle" : "control.dayEnd.final.confirmTitle"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("action.cancel") { dismiss() }.disabled(model.busy)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    Task {
                        if await model.close() {
                            app.rating.goodMoment(.dayClosed)
                            dismiss()
                        }
                    }
                } label: {
                    if model.busy {
                        ProgressView()
                    } else {
                        Text(blocked ? "control.dayEnd.final.overrideConfirm"
                             : (report.map(DayEndLogic.needsAcknowledge) == true ? "control.dayEnd.final.confirmAnyway" : "control.dayEnd.final.confirm"))
                    }
                }
                .disabled(model.busy || (blocked && !DayEndLogic.overrideValid(model.overrideReason)))
            }
        }
        .interactiveDismissDisabled(model.busy)
    }
}

private struct ReopenSheet: View {
    @Environment(\.dismiss) private var dismiss
    let busy: Bool
    let problem: APIError?
    let reopen: (String) async -> Bool
    @State private var reason = ""

    var body: some View {
        Form {
            Section {
                Text("control.dayEnd.reopen.body")
                TextField("control.dayEnd.reopen.reason", text: $reason, axis: .vertical)
                    .lineLimit(2...4)
            }
            if let problem {
                ProblemBanner(error: problem).listRowBackground(Color.clear)
            }
        }
        .siteGround()
        .navigationTitle(Text("control.dayEnd.reopen.title"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("action.cancel") { dismiss() }.disabled(busy)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("control.dayEnd.reopen.confirm") {
                    Task { if await reopen(reason) { dismiss() } }
                }
                .disabled(busy || reason.trimmingCharacters(in: .whitespacesAndNewlines).count < 2)
            }
        }
    }
}

// MARK: history and a past day

struct DayEndHistoryScreen: View {
    @Environment(AppModel.self) private var app

    var body: some View { DayEndHistoryHost(api: app.api) }
}

private struct DayEndHistoryHost: View {
    @State private var model: DayEndHistoryModel

    init(api: APIClient) { _model = State(initialValue: DayEndHistoryModel(api: api)) }

    var body: some View { DayEndHistoryView(model: model) }
}

struct DayEndHistoryView: View {
    @Environment(\.fmt) private var fmt
    let model: DayEndHistoryModel

    var body: some View {
        SitePage(title: Text("control.dayEnd.hist.title")) {
            if let problem = model.problem { ProblemBanner(error: problem) { Task { await model.load() } } }
            if let rows = model.rows {
                if rows.isEmpty { Text("control.dayEnd.hist.empty").font(.sans(16)).foregroundStyle(BrandColor.inkMuted) }
                ForEach(rows) { c in
                    NavigationLink(value: ControlRoute.dayEndClosing(c.id)) {
                        row(c).toneEdge(DayEndLogic.historyTone(c), ground: BrandColor.surfaceRaised)
                    }
                    .buttonStyle(.plain)
                }
            } else if model.problem == nil {
                ProgressView().frame(maxWidth: .infinity, minHeight: 200)
            }
        }
        .refreshable { await model.load() }
        .task { await model.load() }
    }

    private func row(_ c: DayClosingOut) -> some View {
        let tone = DayEndLogic.historyTone(c)
        return VStack(alignment: .leading, spacing: Space.s1) {
            HStack(spacing: Space.s2) {
                Text(verbatim: DayEndText.title(c.day)).font(.body.weight(.semibold)).foregroundStyle(BrandColor.ink)
                Spacer(minLength: 0)
                if c.status == "reopened" {
                    ToneBadge(text: Text("control.dayEnd.hist.reopened"), tone: .neutral)
                } else if tone == .success {
                    ToneBadge(text: Text("control.dayEnd.hist.balanced"), tone: .success)
                } else if c.discrepancies > 0 {
                    ToneBadge(text: Text("control.dayEnd.hist.issues \(c.discrepancies)"), tone: tone)
                } else {
                    ToneBadge(text: Text("control.dayEnd.hist.unverified \(c.unverified)"), tone: tone)
                }
            }
            Grid(alignment: .leading, horizontalSpacing: Space.s3, verticalSpacing: 2) {
                GridRow {
                    Cell(label: "control.dayEnd.hist.revenue", value: fmt.money(c.revenueAgorot))
                    Cell(label: "control.dayEnd.hist.net", value: fmt.money(c.netAgorot), strong: true)
                }
                GridRow {
                    Cell(label: "control.dayEnd.tile.cash", value: fmt.money(c.cashAgorot))
                    Cell(label: "control.dayEnd.tile.bit", value: fmt.money(c.bitAgorot))
                }
                GridRow {
                    Cell(label: "control.dayEnd.tile.paybox", value: fmt.money(c.payboxAgorot))
                    Cell(label: "control.dayEnd.hist.expenses", value: fmt.money(c.expensesAgorot))
                }
                if c.discrepancies > 0 {
                    GridRow {
                        Cell(label: "control.dayEnd.hist.discrepancy", value: fmt.signedMoney(c.discrepancyAgorot), tone: tone)
                    }
                }
            }
        }
        .padding(.vertical, Space.s1)
        .accessibilityElement(children: .combine)
    }
}

struct DayEndClosingScreen: View {
    @Environment(AppModel.self) private var app
    let closingID: UUID

    var body: some View { DayEndClosingHost(api: app.api, closingID: closingID) }
}

private struct DayEndClosingHost: View {
    @Environment(AppModel.self) private var app
    @State private var model: DayEndClosingModel
    @State private var reopening = false

    init(api: APIClient, closingID: UUID) {
        _model = State(initialValue: DayEndClosingModel(api: api, closingID: closingID))
    }

    var body: some View {
        let caps = app.session.capabilities
        SitePage(title: Text(verbatim: model.detail.map { DayEndText.title($0.closing.day) } ?? "")) {
            if let problem = model.problem { ProblemBanner(error: problem) { Task { await model.load() } } }
            if let d = model.detail {
                DayEndReportSections(report: d.report, closing: d.closing)
                if d.closing.status == "closed" && (caps.isOwner || caps.manageOps) {
                    Button { reopening = true } label: {
                        Label("control.dayEnd.reopen.button", icon: "arrow.uturn.backward").frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.brandSecondary)
                }
            } else if model.problem == nil {
                ProgressView().frame(maxWidth: .infinity, minHeight: 240)
            }
        }
        .refreshable { await model.load() }
        .task { await model.load() }
        .sheet(isPresented: $reopening) {
            NavigationStack {
                ReopenSheet(busy: model.busy, problem: model.problem) { reason in
                    await model.reopen(reason: reason)
                }
            }
            .presentationDetents([.medium])
        }
    }
}

// MARK: small pieces

private struct DayEndTile: View {
    let title: LocalizedStringKey
    let value: String
    var method: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            HStack(spacing: 6) {
                if let method { PaymentMark(method: method, style: .icon, compact: true, decorative: true) }
                Text(title).font(.sans(14, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
            }
            Text(verbatim: value)
                .font(.sansBold(20, relativeTo: .title3))
                .monospacedDigit()
                .foregroundStyle(BrandColor.ink)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
        }
        .padding(Space.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.md))
        .overlay(RoundedRectangle(cornerRadius: Radius.md).strokeBorder(BrandColor.line, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

/// `.pf-steps`: a line of the sum, the total larger.
private struct DayEndStep: View {
    let label: LocalizedStringKey
    let value: String
    var strong = false
    var minus = false
    var tone: Tone? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s2) {
            Text(label).font(.sans(strong ? 22 : 17, relativeTo: .body)).foregroundStyle(BrandColor.ink)
            Spacer(minLength: Space.s2)
            Text(verbatim: value)
                .font(strong ? .sansBold(22, relativeTo: .title3) : .sansSemibold(17, relativeTo: .body))
                .monospacedDigit()
                .foregroundStyle(tone?.color ?? (minus ? BrandColor.inkMuted : BrandColor.ink))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(minHeight: 43)
        .overlay(alignment: .bottom) { if !strong { BrandColor.line.frame(height: 1) } }
        .accessibilityElement(children: .combine)
    }
}

private struct Cell: View {
    let label: LocalizedStringKey
    let value: String
    var tone: Tone? = nil
    var strong = false

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.caption).foregroundStyle(BrandColor.inkMuted)
            Text(verbatim: value)
                .font(.subheadline)
                .fontWeight(strong ? .bold : .semibold)
                .monospacedDigit()
                .foregroundStyle(tone?.color ?? BrandColor.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }
}

/// The words for the API's keys (the same keys as the web's `stallOps.dayEnd` copy).
enum DayEndCopy {
    static func cashStatus(_ s: String) -> LocalizedStringResource {
        switch s {
        case "ok": "control.dayEnd.emp.status.ok"
        case "short": "control.dayEnd.emp.status.short"
        case "over": "control.dayEnd.emp.status.over"
        default: "control.dayEnd.emp.status.open"
        }
    }

    static func bucket(_ b: String) -> LocalizedStringResource {
        switch b {
        case "verified": "control.dayEnd.bucket.verified"
        case "pending": "control.dayEnd.bucket.pending"
        case "review": "control.dayEnd.bucket.review"
        case "flagged": "control.dayEnd.bucket.flagged"
        case "duplicate": "control.dayEnd.bucket.duplicate"
        case "rejected": "control.dayEnd.bucket.rejected"
        default: "control.dayEnd.bucket.none"
        }
    }

    static func check(_ c: DayEndCheckOut, money: String) -> LocalizedStringResource {
        let n = c.count ?? 0
        let units = c.amountAgorot ?? 0
        switch (c.key, c.ok) {
        case ("tills_submitted", true): return "control.dayEnd.check.tills.ok"
        case ("tills_submitted", false): return "control.dayEnd.check.tills.open \(n)"
        case ("bit_verified", true): return "control.dayEnd.check.bit.ok"
        case ("bit_verified", false): return "control.dayEnd.check.bit.open \(n) \(money)"
        case ("paybox_verified", true): return "control.dayEnd.check.paybox.ok"
        case ("paybox_verified", false): return "control.dayEnd.check.paybox.open \(n) \(money)"
        case ("no_duplicates", true): return "control.dayEnd.check.dups.ok"
        case ("no_duplicates", false): return "control.dayEnd.check.dups.open \(n) \(money)"
        case ("stock_counted", true): return "control.dayEnd.check.stock.ok"
        case ("stock_counted", false): return "control.dayEnd.check.stock.open \(n)"
        case ("shifts_closed", true): return "control.dayEnd.check.shifts.ok"
        case ("shifts_closed", false): return "control.dayEnd.check.shifts.open \(n)"
        case ("bonuses_calculated", true): return "control.dayEnd.check.bonuses.ok"
        case ("bonuses_calculated", false): return "control.dayEnd.check.bonuses.open \(n)"
        case ("transfers_completed", true): return "control.dayEnd.check.transfers.ok"
        case ("transfers_completed", false): return "control.dayEnd.check.transfers.open \(n) \(units)"
        case ("expenses_entered", _): return "control.dayEnd.check.expenses.info \(money)"
        default: return "control.dayEnd.check.unknown"
        }
    }

    static func warning(_ w: DayEndWarningOut, money: String) -> LocalizedStringResource {
        switch w.kind {
        case "cash_short": "control.dayEnd.warn.cashShort \(w.count) \(money)"
        case "cash_over": "control.dayEnd.warn.cashOver \(w.count) \(money)"
        case "not_closed": "control.dayEnd.warn.notClosed \(w.count)"
        case "proof_duplicate": "control.dayEnd.warn.proofDuplicate \(w.count) \(money)"
        case "proof_flagged": "control.dayEnd.warn.proofFlagged \(w.count) \(money)"
        case "proof_rejected": "control.dayEnd.warn.proofRejected \(w.count) \(money)"
        case "proof_review": "control.dayEnd.warn.proofReview \(w.count) \(money)"
        case "proof_pending": "control.dayEnd.warn.proofPending \(w.count) \(money)"
        case "missing_cost": "control.dayEnd.warn.missingCost \(w.count)"
        default: "control.dayEnd.check.unknown"
        }
    }

    static func field(_ f: String) -> LocalizedStringResource {
        switch f {
        case "revenue_agorot": "control.dayEnd.field.revenue"
        case "cash_agorot": "control.dayEnd.field.cash"
        case "bit_agorot": "control.dayEnd.field.bit"
        case "paybox_agorot": "control.dayEnd.field.paybox"
        case "card_agorot": "control.dayEnd.field.card"
        case "sales_count": "control.dayEnd.field.sales"
        case "units": "control.dayEnd.field.units"
        case "discounts_agorot": "control.dayEnd.field.discounts"
        case "goods_agorot": "control.dayEnd.field.goods"
        case "wages_agorot": "control.dayEnd.field.wages"
        case "bonuses_agorot": "control.dayEnd.field.bonuses"
        case "expenses_agorot": "control.dayEnd.field.expenses"
        case "net_agorot": "control.dayEnd.field.net"
        case "discrepancy_agorot": "control.dayEnd.field.discrepancy"
        case "discrepancies": "control.dayEnd.field.discrepancies"
        default: "control.dayEnd.check.unknown"
        }
    }
}

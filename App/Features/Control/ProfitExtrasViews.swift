import EponaKit
import SwiftUI

// The profit calculator's extras (the web's `ProfitCalculator.tsx` + `ProfitAssistant.tsx`):
// the period chips with "חישוב נוכחי", "משכורות והוצאות שהוספת", "חישובים קודמים" and the
// smart assistant. Numbers come from the API; answers go through the calculator's own endpoints.

// MARK: periods

/// "חישוב נוכחי · היום · 7 ימים · 30 ימים · החודש": the site's chips.
struct ProfitPeriodChips: View {
    @Binding var selection: ProfitPeriod

    var body: some View {
        SiteChips(label: "control.profit.period", value: $selection,
                  options: ProfitPeriod.allCases.map { ($0, Text(ProfitCalculatorView.periodTitle($0)), nil) })
    }
}

// MARK: "משכורות והוצאות שהוספת"

/// Salaries and expenses added by hand for the period shown (`shop:manage`): each row opens
/// its edit sheet, "הוספה" adds one. Every change reads the calculator again.
struct ProfitEntriesSection: View {
    @Environment(\.fmt) private var fmt
    let model: ProfitEntriesModel
    let start: LocalDate
    let end: LocalDate
    let defaultDay: LocalDate
    let stands: [BranchOut]
    let changed: () -> Void
    @State private var editing: Target?

    enum Target: Identifiable {
        case new
        case edit(ProfitEntryOut)
        var id: String {
            switch self {
            case .new: "new"
            case .edit(let e): e.id.uuidString
            }
        }

        var entry: ProfitEntryOut? {
            if case .edit(let e) = self { return e }
            return nil
        }
    }

    var body: some View {
        Section {
            if let notice = model.notice {
                NoticeBanner(text: notice == .saved ? LocalizedStringResource("control.profit.entrySaved")
                                                    : LocalizedStringResource("control.profit.entryRemoved"))
                    .sitePlain()
                    .task(id: notice) {
                        try? await Task.sleep(for: .seconds(3))
                        if !Task.isCancelled { model.notice = nil }
                    }
            }
            if let problem = model.problem, editing == nil {
                ProblemBanner(error: problem) { Task { await model.load(start: start, end: end) } }
                    .sitePlain()
            }
            if model.loaded && model.entries.isEmpty {
                Text("control.profit.entriesEmpty")
                    .font(.subheadline)
                    .foregroundStyle(BrandColor.inkMuted)
            }
            ForEach(model.entries) { e in
                Button { editing = .edit(e) } label: { row(e) }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text("control.profit.entryEdit"))
            }
        } header: {
            // The loads and the sheet hang on the header (always there), not on the Section, so
            // a List never repeats them per row.
            HStack {
                Text("control.profit.entries")
                Spacer()
                Button { editing = .new } label: {
                    Label("control.profit.entriesAdd", icon: "plus")
                }
                .buttonStyle(.brandPrimary)
                .controlSize(.small)
            }
            .task(id: "\(start)/\(end)") { await model.load(start: start, end: end) }
            .sheet(item: $editing) { target in
                ProfitEntrySheet(model: model, entry: target.entry, defaultDay: defaultDay, stands: stands) {
                    editing = nil
                    changed()
                }
            }
        }
    }

    private func row(_ e: ProfitEntryOut) -> some View {
        HStack(spacing: Space.s3) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: e.label).font(.body.weight(.semibold)).foregroundStyle(BrandColor.ink).lineLimit(2)
                Group {
                    if let stand = e.branchId.flatMap({ id in stands.first { $0.id == id } }) {
                        Text(Self.kindTitle(e.kind)) + Text(verbatim: " · \(fmt.day(e.day)) · \(stand.name)")
                    } else {
                        Text(Self.kindTitle(e.kind)) + Text(verbatim: " · \(fmt.day(e.day))")
                    }
                }
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(BrandColor.inkMuted)
            }
            Spacer(minLength: Space.s2)
            Text(verbatim: fmt.money(e.amountAgorot))
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(BrandColor.ink)
            Image(systemName: "chevron.forward")
                .font(.footnote)
                .foregroundStyle(BrandColor.inkMuted)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    static func kindTitle(_ k: ProfitEntryKind) -> LocalizedStringResource {
        k == .wage ? "control.profit.entryKind.wage" : "control.profit.entryKind.expense"
    }
}

/// Adding or editing one salary / expense: kind, description, amount, day, the stand (when
/// there is more than one; empty = the whole business). Editing can also remove it.
private struct ProfitEntrySheet: View {
    @Environment(\.dismiss) private var dismiss
    let model: ProfitEntriesModel
    let entry: ProfitEntryOut?
    let defaultDay: LocalDate
    let stands: [BranchOut]
    let done: () -> Void

    @State private var kind: ProfitEntryKind
    @State private var label: String
    @State private var amount: String
    @State private var day: LocalDate
    @State private var branch: UUID?
    @State private var confirmRemove = false

    init(model: ProfitEntriesModel, entry: ProfitEntryOut?, defaultDay: LocalDate, stands: [BranchOut], done: @escaping () -> Void) {
        self.model = model
        self.entry = entry
        self.defaultDay = defaultDay
        self.stands = stands
        self.done = done
        _kind = State(initialValue: entry?.kind == .expense ? .expense : .wage)
        _label = State(initialValue: entry?.label ?? "")
        _amount = State(initialValue: ProfitLogic.costText(entry?.amountAgorot))
        _day = State(initialValue: entry?.day ?? defaultDay)
        _branch = State(initialValue: entry?.branchId)
    }

    private var body_: ProfitEntryIn? {
        ProfitExtrasLogic.entryBody(kind: kind, label: label, amount: amount, day: day, branch: branch)
    }

    var body: some View {
        NavigationStack {
            Form {
                if let problem = model.problem {
                    ProblemBanner(error: problem).listRowBackground(Color.clear)
                }
                Section {
                    Picker("control.profit.entryKind", selection: $kind) {
                        ForEach(ProfitEntryKind.choices, id: \.self) { k in
                            Text(ProfitEntriesSection.kindTitle(k)).tag(k)
                        }
                    }
                    .pickerStyle(.segmented)
                    TextField(text: $label) {
                        Text(kind == .wage ? LocalizedStringKey("control.profit.entryWagePlaceholder")
                                           : LocalizedStringKey("control.profit.entryExpensePlaceholder"))
                    }
                    .accessibilityLabel(Text("control.profit.entryLabel"))
                    .onChange(of: label) { _, v in
                        if v.count > ProfitExtrasLogic.labelMax { label = String(v.prefix(ProfitExtrasLogic.labelMax)) }
                    }
                } header: {
                    Text("control.profit.entryLabel")
                }
                Section {
                    TextField("control.profit.entryAmount", text: $amount)
                        .keyboardType(.decimalPad)
                        .ltrInput(.leading)
                        .monospacedDigit()
                    DatePicker("control.profit.entryDay", selection: Binding(
                        get: { JerusalemTime.start(of: day).addingTimeInterval(12 * 3600) },
                        set: { day = JerusalemTime.day(of: $0) }),
                        displayedComponents: .date)
                        .environment(\.timeZone, JerusalemTime.zone)
                    if stands.count > 1 {
                        Picker("control.profit.entryStand", selection: $branch) {
                            Text("control.profit.entryAllStands").tag(UUID?.none)
                            ForEach(stands) { b in Text(verbatim: b.name).tag(UUID?.some(b.id)) }
                        }
                    }
                } footer: {
                    if ProfitExtrasLogic.amountInvalid(amount) {
                        Text("control.profit.entryInvalid").foregroundStyle(BrandColor.danger)
                    }
                }
                if entry != nil {
                    Section {
                        Button(role: .destructive) { confirmRemove = true } label: {
                            Label("control.profit.entryRemove", icon: "trash")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .disabled(model.busy)
                    }
                }
            }
            .siteGround()
            .navigationTitle(Text(entry == nil ? LocalizedStringKey("control.profit.entryAddTitle")
                                               : LocalizedStringKey("control.profit.entryEditTitle")))
            .navigationBarTitleDisplayMode(.inline)
            .confirmationDialog(Text("control.profit.entryRemoveConfirm \(entry?.label ?? "")"),
                                isPresented: $confirmRemove, titleVisibility: .visible) {
                if let entry {
                    Button("control.profit.entryRemove", role: .destructive) {
                        Task { if await model.delete(entry.id) { done() } }
                    }
                }
                Button("action.cancel", role: .cancel) {}
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") {
                        model.problem = nil
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("control.profit.entrySave") {
                        guard let body = body_ else { return }
                        Task { if await model.save(body, editing: entry?.id) { done() } }
                    }
                    .disabled(body_ == nil || model.busy)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: "חישובים קודמים"

/// Earlier calculations, each closed by "אפס מחשבון", with what came in and the net.
struct ProfitHistorySection: View {
    @Environment(\.fmt) private var fmt
    let history: [ProfitResetOut]

    var body: some View {
        Section {
            ForEach(history) { h in
                VStack(alignment: .leading, spacing: Space.s1) {
                    Text(verbatim: Bidi.ltr((h.startedAt.map { fmt.dateTime($0) + " – " } ?? "") + fmt.dateTime(h.resetAt)))
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(BrandColor.inkMuted)
                    if let s = h.summary {
                        HStack {
                            Text("control.profit.historyRevenue \(fmt.money(s.revenueAgorot))")
                                .foregroundStyle(BrandColor.ink)
                            Spacer(minLength: Space.s2)
                            Text("control.profit.historyNet \(fmt.money(s.netAgorot))")
                                .fontWeight(.semibold)
                                .foregroundStyle(s.netAgorot < 0 ? BrandColor.danger : BrandColor.ink)
                        }
                        .font(.subheadline)
                        .monospacedDigit()
                    }
                }
                .padding(.vertical, 2)
                .accessibilityElement(children: .combine)
            }
        } header: {
            Text("control.profit.history")
        }
    }
}

// MARK: "עוזר חכם למחשבון"

/// One question at a time (a product's cost, the daily wage, today's expenses) with ready
/// answers from the business's own records, or the owner's own words read into proposals to
/// tick. Saved only on the owner's tap; out of AI credits is a plain note.
struct ProfitAssistantCard: View {
    @Bindable var model: ProfitAssistantModel
    let changed: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            HStack(alignment: .top, spacing: Space.s3) {
                BrandIcon("sparkles")
                    .font(.sans(20, relativeTo: .title3))
                    .foregroundStyle(BrandColor.tintLilacInk)
                    .frame(width: 40, height: 40)
                    .background(BrandColor.tintLilac, in: .circle)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("control.profit.assistant.title")
                        .font(.sansBold(17, relativeTo: .headline))
                        .foregroundStyle(BrandColor.ink)
                    if let a = model.assistant {
                        Group {
                            if model.ready {
                                Text("control.profit.assistant.allSet")
                            } else {
                                Text("control.profit.assistant.progress \(a.productsWithCost) \(a.productsTotal)")
                            }
                        }
                        .font(.footnote)
                        .foregroundStyle(BrandColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            Button {
                model.writing.toggle()
                model.problem = nil
            } label: {
                Label(model.writing ? LocalizedStringKey("control.profit.assistant.backToQuestions")
                                    : LocalizedStringKey("control.profit.assistant.writeIt"),
                      icon: model.writing ? "list.bullet" : "text.bubble")
            }
            .buttonStyle(.brandGhost)
            .controlSize(.small)
            if !model.ready {
                ProgressView(value: model.progress)
                    .tint(BrandColor.meadow)
                    .accessibilityLabel(Text("control.profit.assistant.progressLabel"))
            }
            if let n = model.saved {
                Group {
                    if n == 1 {
                        NoticeBanner(text: "control.profit.assistant.saved")
                    } else {
                        NoticeBannerText(text: Text("control.profit.assistant.savedAll \(n)"))
                    }
                }
                .task(id: n) {
                    try? await Task.sleep(for: .seconds(3))
                    if !Task.isCancelled { model.saved = nil }
                }
            }
            if let problem = model.problem {
                ProblemBanner(error: problem)
            }
            if model.writing {
                ProfitAssistantRead(model: model, changed: changed)
            } else if let q = model.current {
                ProfitAssistantQuestion(model: model, question: q, left: model.open.count, changed: changed)
                    .id(q.key)
            } else if !model.ready {
                HStack(spacing: Space.s2) {
                    Text("control.profit.assistant.skippedAll")
                        .font(.footnote)
                        .foregroundStyle(BrandColor.inkMuted)
                    Button("control.profit.assistant.again") { model.skipped = [] }
                        .buttonStyle(.brandSecondary)
                        .controlSize(.small)
                }
            }
        }
        .padding(Space.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BrandColor.surface, in: .rect(cornerRadius: Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
    }
}

/// One question: why it matters, the ready answers, another amount, skip.
private struct ProfitAssistantQuestion: View {
    @Environment(\.fmt) private var fmt
    let model: ProfitAssistantModel
    let question: AssistantQuestionOut
    let left: Int
    let changed: () -> Void
    @State private var text = ""
    @State private var label: String

    init(model: ProfitAssistantModel, question: AssistantQuestionOut, left: Int, changed: @escaping () -> Void) {
        self.model = model
        self.question = question
        self.left = left
        self.changed = changed
        _label = State(initialValue: question.labels?.first ?? "other")
    }

    private var locale: String { AppLocale.current.rawValue }
    private var typed: Int? { Money.parse(text) }

    var body: some View {
        let q = question
        VStack(alignment: .leading, spacing: Space.s3) {
            title(q)
                .font(.sansBold(18, relativeTo: .headline))
                .foregroundStyle(BrandColor.ink)
            why(q)
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(BrandColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            if q.kind == .expense {
                // The expense kind: a native picker (segmented while it fits, a menu beyond five).
                let labels = ProfitExtrasLogic.expenseLabels(q)
                let picker = Picker(selection: $label) {
                    ForEach(labels, id: \.self) { l in Text(Self.labelTitle(l)).tag(l) }
                } label: {
                    Text("control.profit.assistant.expenseKind")
                }
                Group {
                    if labels.count <= 5 {
                        picker.pickerStyle(.segmented)
                    } else {
                        picker.pickerStyle(.menu)
                    }
                }
                .accessibilityLabel(Text("control.profit.assistant.expenseKind"))
            }
            let options = q.options ?? []
            let amounts = q.amounts ?? []
            if !options.isEmpty || !amounts.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: Space.s2, alignment: .top)], spacing: Space.s2) {
                    ForEach(Array(options.enumerated()), id: \.offset) { _, o in
                        quick(o.amountAgorot, why: o.basis == .similar
                            ? Text("control.profit.assistant.similar \(o.pct)")
                            : Text("control.profit.assistant.margin \(o.pct)"))
                    }
                    ForEach(Array(amounts.enumerated()), id: \.offset) { _, a in
                        quick(a, why: Text("control.profit.assistant.likeWorkers"))
                    }
                }
            }
            HStack(alignment: .bottom, spacing: Space.s2) {
                SiteField(label: "control.profit.assistant.other", text: $text, decimal: true)
                Button {
                    if let v = typed { save(v) }
                } label: {
                    if model.busy == .answer {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("control.profit.assistant.save", icon: "checkmark").frame(minHeight: 36)
                    }
                }
                .buttonStyle(.brandPrimary)
                .disabled((typed ?? 0) <= 0 || model.busy != nil)
            }
            HStack {
                Text("control.profit.assistant.left \(left)")
                    .font(.footnote)
                    .foregroundStyle(BrandColor.inkMuted)
                Spacer()
                Button(q.kind == .expense ? LocalizedStringKey("control.profit.assistant.noExpenses")
                                          : LocalizedStringKey("control.profit.assistant.skip")) {
                    model.skipped.insert(q.key)
                }
                .buttonStyle(.brandGhost)
                .controlSize(.small)
            }
        }
    }

    private func quick(_ agorot: Int, why: Text) -> some View {
        Button { save(agorot) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: fmt.money(agorot)).font(.sansBold(18, relativeTo: .headline)).monospacedDigit().foregroundStyle(BrandColor.ink)
                why.font(.sans(13, relativeTo: .caption)).foregroundStyle(BrandColor.inkMuted).multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .background(BrandColor.surface, in: .rect(cornerRadius: Radius.md))
            .overlay(RoundedRectangle(cornerRadius: Radius.md).strokeBorder(BrandColor.lineStrong, lineWidth: 1))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(model.busy != nil)
    }

    private func save(_ agorot: Int) {
        let expenseLabel = String(localized: Self.labelTitle(label))
        Task {
            if await model.answer(question, agorot: agorot, expenseLabel: expenseLabel) { changed() }
        }
    }

    @ViewBuilder
    private func title(_ q: AssistantQuestionOut) -> some View {
        switch q.kind {
        case .productCost: Text("control.profit.assistant.costQ \(q.name(locale: locale))")
        case .dailyWage: Text("control.profit.assistant.wageQ")
        default: Text("control.profit.assistant.expenseQ")
        }
    }

    @ViewBuilder
    private func why(_ q: AssistantQuestionOut) -> some View {
        switch q.kind {
        case .productCost:
            let price = fmt.money(q.priceAgorot ?? 0)
            if let sold = q.soldUnits, sold > 0 {
                Text("control.profit.assistant.costWhySold \(price) \(sold)")
            } else {
                Text("control.profit.assistant.costWhy \(price)")
            }
        case .dailyWage: Text("control.profit.assistant.wageWhy")
        default: Text("control.profit.assistant.expenseWhy")
        }
    }

    static func labelTitle(_ key: String) -> LocalizedStringResource {
        switch key {
        case "rent": "control.profit.assistant.label.rent"
        case "fuel": "control.profit.assistant.label.fuel"
        case "packaging": "control.profit.assistant.label.packaging"
        default: "control.profit.assistant.label.other"
        }
    }
}

/// "לכתוב במילים שלי": the owner's words, read by the server into proposals to tick, then
/// "שמירת הכל" through the calculator's endpoints.
private struct ProfitAssistantRead: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: ProfitAssistantModel
    let changed: () -> Void

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            Text("control.profit.assistant.writeLabel")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(BrandColor.ink)
            TextField("control.profit.assistant.writeHint", text: $model.text, axis: .vertical)
                .lineLimit(3...6)
                .textFieldStyle(.roundedBorder)
                .onChange(of: model.text) { _, v in
                    if v.count > 2000 { model.text = String(v.prefix(2000)) }
                }
            Button {
                Task { await model.readText() }
            } label: {
                HStack {
                    if model.busy == .read { ProgressView().controlSize(.small) }
                    Label("control.profit.assistant.read", icon: "sparkles")
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.brandPrimary)
            .disabled(model.text.trimmingCharacters(in: .whitespacesAndNewlines).count < 2 || model.busy != nil)
            if let read = model.read {
                Text(read.isEmpty ? LocalizedStringKey("control.profit.assistant.nothing")
                                  : LocalizedStringKey("control.profit.assistant.found"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(BrandColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(read.costs) { c in
                    proposal(ProfitExtrasLogic.costKey(c),
                             Text("control.profit.assistant.costLine \(c.name(locale: locale))")
                                + Text(verbatim: " · ")
                                + Text("control.profit.assistant.ofPrice \(fmt.money(c.priceAgorot))"),
                             amount: c.costAgorot)
                }
                if let wage = read.dailyWageAgorot, wage > 0 {
                    proposal(ProfitExtrasLogic.wageKey, Text("control.profit.assistant.wageLine"), amount: wage)
                }
                ForEach(Array(read.expenses.enumerated()), id: \.offset) { i, e in
                    proposal(ProfitExtrasLogic.expenseKey(i), Text("control.profit.assistant.expenseLine \(e.label)"),
                             amount: e.amountAgorot)
                }
                if !read.unmatched.isEmpty {
                    Text("control.profit.assistant.unmatched \(read.unmatched.joined(separator: ", "))")
                        .font(.footnote)
                        .foregroundStyle(BrandColor.inkMuted)
                }
                if !read.isEmpty {
                    Button {
                        Task { if (await model.saveAll() ?? 0) > 0 { changed() } }
                    } label: {
                        HStack {
                            if model.busy == .save { ProgressView().controlSize(.small) }
                            Label("control.profit.assistant.saveAll", icon: "checkmark")
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.brandPrimary)
                    .disabled(model.busy != nil)
                }
            }
        }
    }

    private func proposal(_ key: String, _ text: Text, amount: Int) -> some View {
        Toggle(isOn: Binding(get: { !model.off.contains(key) }, set: { _ in model.toggle(key) })) {
            HStack {
                text.font(.subheadline).foregroundStyle(BrandColor.ink)
                Spacer(minLength: Space.s2)
                Text(verbatim: fmt.money(amount)).font(.subheadline.weight(.semibold)).monospacedDigit()
            }
        }
        .tint(BrandColor.meadow)
        .frame(minHeight: 44)
    }
}

import EponaKit
import SwiftUI

// Correcting recorded sales (the web's `EmployeeSales.tsx`, `SaleDraftFields.tsx`,
// `SaleRequests.tsx`; `docs/runbooks/stall-control-center.md` → "Correcting a recorded sale",
// "Simple edits"). Numbers and rules are the API's; `SaleEditLogic` only previews the total.

// MARK: the employee screen's מכירות tab

/// מכירות on one employee's screen: one day's recorded sales (cancelled ones stay, marked
/// "בוטלה"), each with its payment check and corrections. `ops:manage` corrects ("ערוך מכירה")
/// or cancels a sale, always with a reason; a closed day says so and points to where it reopens.
struct EmployeeSalesSection: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    let workerID: UUID
    @State private var model: EmployeeSalesModel?
    @State private var editing: SaleEditModel?
    @State private var cancelling: SaleCancelModel?
    @State private var goDayEnd = false
    @State private var goCloses = false

    var body: some View {
        let canManage = app.session.capabilities.manageOps
        VStack(alignment: .leading, spacing: Space.s3) {
            if let model {
                content(model, canManage: canManage)
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 120)
            }
        }
        .task {
            if model == nil { model = EmployeeSalesModel(api: app.api, workerID: workerID) }
            while !Task.isCancelled {
                await model?.load()
                try? await Task.sleep(for: .seconds(30))
            }
        }
        .sheet(item: Binding(get: { editing.map { SaleEditItem(model: $0) } }, set: { editing = $0?.model }),
               onDismiss: { Task { await model?.load() } }) { item in
            SaleEditSheet(model: item.model, openDayEnd: { goDayEnd = true }) {
                model?.notice = .saved
            }
        }
        .sheet(item: Binding(get: { cancelling.map { SaleCancelItem(model: $0) } }, set: { cancelling = $0?.model }),
               onDismiss: { Task { await model?.load() } }) { item in
            SaleCancelSheet(model: item.model, openDayEnd: { goDayEnd = true }) {
                model?.notice = .cancelled
            }
        }
        .navigationDestination(isPresented: $goDayEnd) { DayEndScreen() }
        .navigationDestination(isPresented: $goCloses) {
            if let ops = app.scope?.ops {
                ClosesReviewView(model: ops)
            }
        }
    }

    @ViewBuilder
    private func content(_ model: EmployeeSalesModel, canManage: Bool) -> some View {
        @Bindable var model = model
        HStack(alignment: .firstTextBaseline) {
            Text("sale.edit.salesTitle").sectionTitle()
            Spacer(minLength: Space.s2)
            DatePicker("sale.edit.day", selection: Binding(
                get: { JerusalemTime.start(of: model.day ?? model.data?.day ?? JerusalemTime.today()).addingTimeInterval(12 * 3600) },
                set: { date in
                    model.day = JerusalemTime.day(of: date)
                    Task { await model.load() }
                }),
                in: ...Date(), displayedComponents: .date)
                .labelsHidden()
                .environment(\.timeZone, JerusalemTime.zone)
                .accessibilityLabel(Text("sale.edit.day"))
        }
        if canManage {
            NavigationLink(value: ControlRoute.saleCorrections) {
                Label("sale.fix.title", icon: "tray.and.arrow.down")
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
            }
        }
        if let notice = model.notice {
            NoticeBanner(text: notice == .saved ? LocalizedStringResource("sale.edit.saved") : LocalizedStringResource("sale.edit.cancelledToast"))
                .task(id: notice) {
                    try? await Task.sleep(for: .seconds(4))
                    model.notice = nil
                }
        }
        if let problem = model.problem {
            ProblemBanner(error: problem) { Task { await model.load() } }
        }
        if let data = model.data {
            Text("sale.edit.summary \(data.count) \(fmt.money(data.totalAgorot))")
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(BrandColor.inkMuted)
            if data.sales.isEmpty {
                Text("sale.edit.empty").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
            }
            ForEach(data.sales) { s in
                SaleRowCard(sale: s, employee: false) {
                    if canManage, s.status != .cancelled { managerActions(s, products: data.products) }
                }
            }
        }
    }

    @ViewBuilder
    private func managerActions(_ s: ManagedSaleOut, products: [SaleProductOut]) -> some View {
        if s.editable {
            HStack(spacing: Space.s2) {
                Button {
                    editing = SaleEditModel(api: app.api, sale: s, products: products)
                } label: {
                    Label("sale.edit.edit", icon: "pencil.line").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.brandSecondary)
                Button(role: .destructive) {
                    cancelling = SaleCancelModel(api: app.api, sale: s)
                } label: {
                    Label("sale.edit.cancel", systemImage: "nosign").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.brandSecondary)
            }
        } else if s.locked {
            // Which close locks it: End of Day reopens under סגירת יום, a till or stand close
            // under סגירות קופה.
            let dayEnd = SaleRowLogic.reopensInDayEnd(s)
            VStack(alignment: .leading, spacing: Space.s1) {
                Text(dayEnd ? LocalizedStringKey("sale.edit.locked") : LocalizedStringKey("sale.edit.lockedClose"))
                    .font(.footnote)
                    .foregroundStyle(BrandColor.tintSkyInk)
                Button {
                    if dayEnd { goDayEnd = true } else { goCloses = true }
                } label: {
                    Label(dayEnd ? LocalizedStringKey("sale.edit.lockedGo") : LocalizedStringKey("sale.edit.lockedCloseGo"),
                          systemImage: "lock.open")
                        .font(.footnote.weight(.semibold))
                        .frame(minHeight: 44)
                }
                .buttonStyle(.brandSecondary)
            }
            .padding(Space.s3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(BrandColor.tintSky, in: .rect(cornerRadius: Radius.md))
        } else {
            Text("sale.edit.notEditable").font(.footnote).foregroundStyle(BrandColor.inkMuted)
        }
    }

    struct SaleEditItem: Identifiable {
        let model: SaleEditModel
        var id: ObjectIdentifier { ObjectIdentifier(model) }
    }

    struct SaleCancelItem: Identifiable {
        let model: SaleCancelModel
        var id: ObjectIdentifier { ObjectIdentifier(model) }
    }
}

// MARK: one recorded sale

/// A recorded sale as a card: the time, the method's mark, the total; the items; the tags
/// (בוטלה, ממתין לאישור הקבלה, אומת אוטומטית ✓, תוקנה, the request's state); the corrections
/// log; then the caller's actions.
/// `.cc-sale`: a line of a card with the next one under it (a sale to report is washed red with a
/// red edge); on the manager's screen each sale is its own card.
private struct SaleRowGround: ViewModifier {
    let card: Bool
    let must: Bool

    func body(content: Content) -> some View {
        if card {
            content
                .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
                .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
        } else {
            content
                .background(must ? BrandColor.danger.opacity(0.06) : .clear)
                .overlay(alignment: .leading) { if must { BrandColor.danger.frame(width: 3) } }
                .overlay(alignment: .bottom) { BrandColor.line.frame(height: 1) }
        }
    }
}

struct SaleRowCard<Actions: View>: View {
    @Environment(\.fmt) private var fmt
    let sale: ManagedSaleOut
    /// The employee's own list: their request's state in every tone and "חובתך לדווח".
    let employee: Bool
    @ViewBuilder var actions: Actions

    var body: some View {
        let s = sale
        let cancelled = s.status == .cancelled
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack(spacing: Space.s2) {
                Text(verbatim: fmt.clock(s.soldAt))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(BrandColor.inkMuted)
                PaymentMark(method: s.method, compact: true)
                Spacer(minLength: Space.s2)
                Text(verbatim: fmt.money(s.totalAgorot))
                    .font(.headline)
                    .monospacedDigit()
                    .strikethrough(cancelled)
                    .foregroundStyle(cancelled ? BrandColor.inkMuted : BrandColor.ink)
            }
            Text(verbatim: SaleCopy.items(s.items))
                .font(.subheadline)
                .foregroundStyle(BrandColor.ink)
                .fixedSize(horizontal: false, vertical: true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.s1) { tags(s) }
                VStack(alignment: .leading, spacing: Space.s1) { tags(s) }
            }
            if employee, s.mustReport == true {
                Group {
                    if SaleRowLogic.missingPhoto(s) {
                        Text("sale.mine.mustReportPhoto")
                    } else {
                        Text("sale.mine.mustReportFault \((s.reportReasons ?? []).joined(separator: " · "))")
                    }
                }
                .font(.footnote)
                .foregroundStyle(BrandColor.danger)
                .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(s.corrections) { c in
                Group {
                    if c.kind == .cancel {
                        Text("sale.edit.logCancel \(c.byName.isEmpty ? "—" : c.byName) \(fmt.clock(c.at)) \(c.reason)")
                    } else {
                        Text("sale.edit.logEdit \(c.byName.isEmpty ? "—" : c.byName) \(fmt.clock(c.at)) \(fmt.money(c.beforeTotalAgorot)) \(fmt.money(c.afterTotalAgorot)) \(c.reason)")
                    }
                }
                .font(.caption)
                .foregroundStyle(BrandColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            }
            actions
        }
        .padding(.vertical, Space.s3)
        .padding(.horizontal, employee ? Space.s2 : Space.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(SaleRowGround(card: !employee, must: employee && s.mustReport == true))
        .opacity(cancelled ? 0.75 : 1)
    }

    @ViewBuilder
    private func tags(_ s: ManagedSaleOut) -> some View {
        let cancelled = s.status == .cancelled
        if employee, s.mustReport == true { ToneBadge(text: Text("sale.mine.mustReport"), tone: .danger) }
        if cancelled { ToneBadge(text: Text("sale.edit.cancelled"), tone: .danger) }
        if s.status == .held { ToneBadge(text: Text("sale.edit.held"), tone: .warning) }
        if s.autoVerified, !cancelled { ToneBadge(text: Text("sale.edit.autoVerified"), tone: .success) }
        if s.corrected { ToneBadge(text: Text("sale.edit.corrected"), tone: .info) }
        if let request = s.requestStatus {
            if employee {
                ToneBadge(text: Text(SaleCopy.myRequest(request)), tone: SaleCopy.tone(request))
            } else if request == .pending {
                ToneBadge(text: Text("sale.edit.requestPending"), tone: .warning)
            }
        }
        if !employee, !s.branchName.isEmpty {
            Text(verbatim: s.branchName).font(.caption).foregroundStyle(BrandColor.inkMuted)
        }
    }
}

// MARK: the correction's fields

/// The fields of a correction (`SaleDraftFields.tsx`), shared by "ערוך מכירה" and "דווח על
/// טעות": the method first, each line's quantity and price and "החלפת מוצר", another product
/// that was sold, a lower amount actually paid, the reason with one-tap reasons, the new total.
struct SaleDraftSections: View {
    @Environment(\.fmt) private var fmt
    @Bindable var editor: SaleDraftEditor
    let reasonLabel: LocalizedStringKey
    let reasonHint: LocalizedStringKey

    var body: some View {
        Section("sale.edit.method") {
            PayMethodButtons(methods: editor.methods, selection: $editor.draft.method)
                .listRowInsets(EdgeInsets(top: Space.s2, leading: Space.s3, bottom: Space.s2, trailing: Space.s3))
        }
        Section {
            ForEach(editor.draft.lines) { l in
                if let other = editor.swapped(l.line) {
                    addedLine(other, instead: l)
                } else {
                    recordedLine(l)
                }
            }
            ForEach(editor.extras) { a in addedLine(a, instead: nil) }
            if !editor.products.isEmpty {
                Menu {
                    ForEach(editor.products) { p in
                        Button {
                            editor.add(p)
                        } label: {
                            Text(verbatim: "\(p.name) · \(fmt.money(p.priceAgorot))")
                        }
                    }
                } label: {
                    Label("sale.edit.addProduct", icon: "plus.circle").frame(minHeight: 44)
                }
            }
        } header: {
            Text("sale.edit.items")
        } footer: {
            VStack(alignment: .leading, spacing: Space.s1) {
                if editor.problem == .empty { Text("sale.edit.emptyHint") }
                if editor.problem == .price { Text("catalog.issue.price").foregroundStyle(BrandColor.danger) }
                Text("sale.edit.stockNote")
            }
        }
        Section {
            HStack {
                TextField("sale.edit.amount", text: $editor.draft.amount)
                    .keyboardType(.decimalPad)
                    .ltrInput(.leading)
                Text(verbatim: "₪").foregroundStyle(BrandColor.inkMuted)
            }
            .frame(minHeight: 44)
        } header: {
            Text("sale.edit.amount")
        } footer: {
            if editor.problem == .amount {
                Text("sale.edit.amountTooHigh").foregroundStyle(BrandColor.danger)
            } else {
                Text("sale.edit.amountHint")
            }
        }
        Section {
            QuickReasonChips(reasons: SaleQuickReason.edit, value: editor.draft.reason) { text, quick in
                editor.pick(reason: text, quick: quick)
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            TextField(reasonLabel, text: Binding(
                get: { editor.draft.reason },
                set: { editor.draft.reason = String($0.prefix(SaleEditLogic.maxReason)) }), axis: .vertical)
                .lineLimit(2...5)
        } header: {
            Text(reasonLabel)
        } footer: {
            Text(reasonHint)
        }
        Section {
            Text("sale.edit.newTotal \(fmt.money(editor.sale.totalAgorot)) \(fmt.money(editor.total))")
                .font(.headline)
                .monospacedDigit()
                .contentTransition(.numericText())
        }
    }

    private func recordedLine(_ l: SaleDraftLine) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Stepper(value: Binding(get: { l.quantity }, set: { editor.setQuantity(line: l.line, $0) }), in: 0...10_000) {
                LabeledContent {
                    Text(verbatim: String(l.quantity)).monospacedDigit()
                } label: {
                    Text(verbatim: l.name).font(.body.weight(.semibold)).foregroundStyle(l.quantity == 0 ? BrandColor.inkMuted : BrandColor.ink)
                }
            }
            .accessibilityLabel(Text("sale.edit.quantityFor \(l.name)"))
            priceField(text: Binding(get: { editor.priceText(line: l) }, set: { editor.setPrice(line: l.line, text: $0) }))
            let choices = editor.swapChoices(l)
            if !choices.isEmpty {
                Menu {
                    ForEach(choices) { p in
                        Button {
                            editor.swap(line: l.line, to: p)
                        } label: {
                            Text(verbatim: "\(p.name) · \(fmt.money(p.priceAgorot))")
                        }
                    }
                } label: {
                    Label("sale.edit.swap", icon: "arrow.triangle.2.circlepath")
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                }
                .accessibilityHint(Text("sale.edit.swapPick"))
            }
        }
        .padding(.vertical, Space.s1)
    }

    private func addedLine(_ a: SaleDraftAdded, instead: SaleDraftLine?) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Stepper(value: Binding(get: { a.quantity }, set: { editor.setQuantity(added: a.key, $0) }), in: 0...10_000) {
                LabeledContent {
                    Text(verbatim: String(a.quantity)).monospacedDigit()
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Label {
                            Text(verbatim: a.name).font(.body.weight(.semibold))
                        } icon: {
                            Image(systemName: instead == nil ? "plus" : "arrow.triangle.2.circlepath")
                        }
                        if let instead {
                            Text("sale.edit.instead \(instead.name)").font(.caption).foregroundStyle(BrandColor.inkMuted)
                        }
                    }
                }
            }
            .accessibilityLabel(Text("sale.edit.quantityFor \(a.name)"))
            priceField(text: Binding(get: { editor.priceText(added: a) }, set: { editor.setPrice(added: a.key, text: $0) }))
            if let instead {
                Button {
                    editor.unswap(line: instead.line)
                } label: {
                    Label("sale.edit.swapUndo", icon: "arrow.uturn.backward")
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                }
            }
        }
        .padding(.vertical, Space.s1)
    }

    private func priceField(text: Binding<String>) -> some View {
        LabeledContent("sale.edit.unitPrice") {
            HStack(spacing: Space.s1) {
                TextField("sale.edit.unitPrice", text: text)
                    .keyboardType(.decimalPad)
                    .ltrInput(.trailing)
                    .monospacedDigit()
                    .frame(maxWidth: 110)
                Text(verbatim: "₪").foregroundStyle(BrandColor.inkMuted)
            }
        }
        .frame(minHeight: 44)
    }
}

/// One-tap reasons as glass chips (the words are the locale's; the API stores the text).
struct QuickReasonChips: View {
    let reasons: [SaleQuickReason]
    let value: String
    let pick: (_ text: String, _ quick: [String]) -> Void

    var body: some View {
        let texts = reasons.map { String(localized: SaleCopy.quick($0)) }
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: Space.s2) {
                HStack(spacing: Space.s2) {
                    ForEach(texts, id: \.self) { text in
                        let on = value.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix(text)
                        Button {
                            pick(text, texts)
                        } label: {
                            Text(verbatim: text)
                                .font(.subheadline.weight(on ? .semibold : .medium))
                                .foregroundStyle(BrandColor.ink)
                                .padding(.horizontal, Space.s3)
                                .frame(minHeight: 44)
                                .overlay(Capsule().strokeBorder(on ? BrandColor.meadow : Color.clear, lineWidth: 1.5))
                                .contentShape(.capsule)
                        }
                        .buttonStyle(.plain)
                        .brandSurface(.regular.tint(on ? BrandColor.meadow.opacity(0.25) : nil).interactive(), in: .capsule)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.horizontal, Space.s4)
                .padding(.vertical, Space.s1)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("sale.edit.quick.label"))
    }
}

// MARK: the manager's sheets

/// "ערוך מכירה" (`POST /v1/stall-ops/sales/{id}/edit`): one client uuid for the sheet's life, so a
/// retry after a dropped connection returns the same correction.
struct SaleEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: SaleEditModel
    let openDayEnd: () -> Void
    let done: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("sale.edit.editHint").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
                }
                if let problem = model.problem {
                    Section {
                        ProblemBanner(error: problem)
                        if model.dayLocked {
                            Button("sale.edit.lockedGo", systemImage: "lock.open") {
                                dismiss()
                                openDayEnd()
                            }
                            .frame(minHeight: 44)
                        }
                    }
                }
                SaleDraftSections(editor: model.editor, reasonLabel: "sale.edit.reason", reasonHint: "sale.edit.reasonHint")
            }
            .siteGround()
            .navigationTitle(Text("sale.edit.editTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("sale.edit.close") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task {
                            if await model.save() {
                                done()
                                dismiss()
                            }
                        }
                    } label: {
                        if model.busy { ProgressView() } else { Text("sale.edit.save") }
                    }
                    .disabled(!model.canSave)
                }
            }
        }
        .interactiveDismissDisabled(model.busy)
    }
}

/// "ביטול מכירה": the sale stays in the history as "בוטלה", stock goes back to the stand, no
/// refund is made.
struct SaleCancelSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fmt) private var fmt
    @Bindable var model: SaleCancelModel
    let openDayEnd: () -> Void
    let done: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("sale.edit.cancelHint \(fmt.money(model.sale.totalAgorot))")
                        .font(.subheadline)
                        .foregroundStyle(BrandColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let problem = model.problem {
                    Section {
                        ProblemBanner(error: problem)
                        if model.dayLocked {
                            Button("sale.edit.lockedGo", systemImage: "lock.open") {
                                dismiss()
                                openDayEnd()
                            }
                            .frame(minHeight: 44)
                        }
                    }
                }
                Section {
                    QuickReasonChips(reasons: SaleQuickReason.cancel, value: model.reason) { text, quick in
                        model.pick(reason: text, quick: quick)
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    TextField("sale.edit.reason", text: Binding(
                        get: { model.reason },
                        set: { model.reason = String($0.prefix(SaleEditLogic.maxReason)) }), axis: .vertical)
                        .lineLimit(2...5)
                } header: {
                    Text("sale.edit.reason")
                } footer: {
                    Text("sale.edit.reasonHint")
                }
                Section {
                    Button(role: .destructive) {
                        Task {
                            if await model.confirm() {
                                done()
                                dismiss()
                            }
                        }
                    } label: {
                        HStack(spacing: Space.s2) {
                            if model.busy { ProgressView() }
                            Text("sale.edit.cancelConfirm")
                        }
                        .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.brandPrimary)
                    .tint(BrandColor.danger)
                    .disabled(!model.ready)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }
            .siteGround()
            .navigationTitle(Text("sale.edit.cancelTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("sale.edit.close") { dismiss() }
                }
            }
        }
        .interactiveDismissDisabled(model.busy)
    }
}

// MARK: the managers' queue of requests

struct SaleCorrectionRequestsScreen: View {
    @Environment(AppModel.self) private var app

    var body: some View { SaleCorrectionRequestsHost(api: app.api) }
}

private struct SaleCorrectionRequestsHost: View {
    @State private var model: SaleCorrectionRequestsModel

    init(api: APIClient) { _model = State(initialValue: SaleCorrectionRequestsModel(api: api)) }

    var body: some View { SaleCorrectionRequestsView(model: model) }
}

/// "בקשות לתיקון מכירה" (the web's `/ops/sale-corrections`, `ops:manage`): what employees
/// reported as a mistake in their own sales. "אשר תיקון" applies it (stock, money, the payment
/// check, every total); "דחה בקשה" leaves the sale as it is.
struct SaleCorrectionRequestsView: View {
    @Bindable var model: SaleCorrectionRequestsModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s4) {
                Text("sale.fix.subtitle")
                    .font(.subheadline)
                    .foregroundStyle(BrandColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                Picker("sale.fix.filter", selection: $model.status) {
                    ForEach(StallReviewStatus.filters, id: \.self) { s in
                        Text(SaleCopy.queueStatus(s)).tag(s)
                    }
                }
                .pickerStyle(.segmented)
                if let decided = model.decided {
                    NoticeBanner(text: decided ? LocalizedStringResource("sale.fix.approved") : LocalizedStringResource("sale.fix.rejected"))
                        .task(id: decided) {
                            try? await Task.sleep(for: .seconds(4))
                            model.decided = nil
                        }
                }
                if let problem = model.problem {
                    ProblemBanner(error: problem) { Task { await model.load() } }
                }
                if let requests = model.requests {
                    if requests.isEmpty { empty }
                    ForEach(requests) { r in SaleCorrectionRequestRow(model: model, request: r) }
                } else if model.problem == nil {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 160)
                }
            }
            .padding(.horizontal, Space.s4)
            .padding(.bottom, Space.s12)
        }
        .background(Backdrop())
        .navigationTitle(Text("sale.fix.title"))
        .refreshable { await model.load() }
        .task(id: model.status) {
            while !Task.isCancelled {
                await model.load()
                try? await Task.sleep(for: .seconds(30))
            }
        }
        .sensoryFeedback(.success, trigger: model.decided == true)
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Label(model.status == .pending ? LocalizedStringKey("sale.fix.nonePending") : LocalizedStringKey("sale.fix.none"),
                  systemImage: "checklist.checked")
                .font(.headline)
                .foregroundStyle(BrandColor.ink)
            if model.status == .pending {
                Text("sale.fix.emptyBody")
                    .font(.subheadline)
                    .foregroundStyle(BrandColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Space.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
    }
}

/// One request: who, stand, when; the sale as recorded and as asked for (or "cancel it"); the
/// explanation and the photo; then (waiting) a note and approve / reject.
private struct SaleCorrectionRequestRow: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: SaleCorrectionRequestsModel
    let request: SaleCorrectionRequestOut

    var body: some View {
        let r = request
        Card {
            HStack(alignment: .top, spacing: Space.s3) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.kind == .cancel ? LocalizedStringKey("sale.fix.kindCancel") : LocalizedStringKey("sale.fix.kindEdit"))
                        .font(.body.weight(.semibold))
                        .foregroundStyle(BrandColor.ink)
                    Text("sale.fix.by \(r.workerName.isEmpty ? "—" : r.workerName) \(r.branchName) \(fmt.clock(r.createdAt)) \(fmt.clock(r.sale.soldAt))")
                        .font(.caption)
                        .foregroundStyle(BrandColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if r.status != .pending {
                    ToneBadge(text: Text(SaleCopy.queueStatus(r.status)), tone: r.status == .approved ? .success : .neutral)
                }
            }
            .accessibilityElement(children: .combine)
            lines(label: "sale.fix.original", method: r.sale.method, total: r.sale.totalAgorot, items: r.sale.items)
            if r.kind == .cancel {
                Text("sale.fix.cancelAsked").font(.subheadline).foregroundStyle(BrandColor.ink)
            } else {
                lines(label: "sale.fix.requested", method: r.requestedMethod, total: r.requestedTotalAgorot, items: r.requestedItems)
            }
            Text("sale.fix.reason \(r.reason)")
                .font(.subheadline)
                .foregroundStyle(BrandColor.ink)
                .fixedSize(horizontal: false, vertical: true)
            if let photo = r.photoUrl {
                SignedPhoto(path: photo)
                    .frame(maxHeight: 240)
                    .accessibilityLabel(Text("sale.fix.photo"))
            }
            if let name = r.decidedByName, let at = r.decidedAt {
                Text("sale.fix.decidedBy \(name) \(fmt.clock(at))").font(.caption).foregroundStyle(BrandColor.inkMuted)
            }
            if let note = r.decisionNote, !note.isEmpty {
                Text(verbatim: note).font(.caption).foregroundStyle(BrandColor.inkMuted)
            }
            if r.status == .pending {
                TextField("sale.fix.noteLabel", text: Binding(
                    get: { model.notes[r.id] ?? "" },
                    set: { model.notes[r.id] = String($0.prefix(300)) }), axis: .vertical)
                    .lineLimit(1...3)
                    .padding(Space.s3)
                    .background(BrandColor.surfaceSunken, in: .rect(cornerRadius: Radius.md))
                HStack(spacing: Space.s2) {
                    Button {
                        Task { await model.decide(r, approve: true) }
                    } label: {
                        HStack(spacing: Space.s1) {
                            if model.deciding == r.id { ProgressView() }
                            Label("sale.fix.approve", icon: "checkmark")
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.brandPrimary)
                    .tint(BrandColor.meadow)
                    Button {
                        Task { await model.decide(r, approve: false) }
                    } label: {
                        Label("sale.fix.reject", icon: "xmark").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.brandSecondary)
                }
                .disabled(model.deciding != nil)
                Text("sale.fix.hint").font(.caption).foregroundStyle(BrandColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let problem = model.rowProblems[r.id] {
                ProblemBanner(error: problem)
            }
        }
    }

    private func lines(label: LocalizedStringKey, method: String?, total: Int?, items: [ManagedSaleLineOut]) -> some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            HStack(spacing: Space.s2) {
                Text(label).font(.caption.weight(.semibold)).foregroundStyle(BrandColor.inkMuted)
                if let method { PaymentMark(method: method, compact: true) }
                Spacer(minLength: Space.s2)
                if let total {
                    Text(verbatim: fmt.money(total)).font(.subheadline.weight(.semibold)).monospacedDigit()
                }
            }
            Text(verbatim: SaleCopy.items(items)).font(.subheadline).foregroundStyle(BrandColor.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Space.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BrandColor.surfaceSunken, in: .rect(cornerRadius: Radius.md))
    }
}

/// "בקשות לתיקון מכירה" as a More row, with the number waiting.
struct SaleCorrectionsMoreLabel: View {
    @Environment(AppModel.self) private var app
    @State private var model: SaleCorrectionRequestsModel?

    var body: some View {
        HStack {
            Label("sale.fix.title", icon: "tray.and.arrow.down")
            Spacer()
            if let n = model?.pendingCount, n > 0 {
                Text(String(n))
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(BrandColor.gallop, in: .capsule)
                    .foregroundStyle(BrandColor.onGallop)
                    .accessibilityLabel(Text("sale.fix.waiting \(n)"))
            }
        }
        .task {
            if model == nil { model = SaleCorrectionRequestsModel(api: app.api) }
            await model?.loadPendingCount()
        }
    }
}

// MARK: copy

/// The fixed words of the sale screens (one literal key per value, so the catalog check sees
/// every one).
enum SaleCopy {
    /// "2 × ורד · 1 × זר" (the names as recorded).
    static func items(_ items: [ManagedSaleLineOut]) -> String {
        items.map { "\(Bidi.ltr(String($0.quantity))) × \($0.name)" }.joined(separator: " · ")
    }

    static func quick(_ r: SaleQuickReason) -> LocalizedStringResource {
        switch r {
        case .method: "sale.edit.quick.method"
        case .price: "sale.edit.quick.price"
        case .quantity: "sale.edit.quick.quantity"
        case .product: "sale.edit.quick.product"
        case .double: "sale.edit.quick.double"
        case .notSold: "sale.edit.quick.notSold"
        }
    }

    static func queueStatus(_ s: StallReviewStatus) -> LocalizedStringResource {
        switch s {
        case .pending, .unknown: "sale.fix.status.pending"
        case .approved: "sale.fix.status.approved"
        case .rejected: "sale.fix.status.rejected"
        }
    }

    /// The employee's request on a sale, in their words.
    static func myRequest(_ s: StallReviewStatus) -> LocalizedStringResource {
        switch s {
        case .pending, .unknown: "sale.mine.status.pending"
        case .approved: "sale.mine.status.approved"
        case .rejected: "sale.mine.status.rejected"
        }
    }

    static func tone(_ s: StallReviewStatus) -> Tone {
        switch s {
        case .pending, .unknown: .warning
        case .approved: .success
        case .rejected: .neutral
        }
    }
}

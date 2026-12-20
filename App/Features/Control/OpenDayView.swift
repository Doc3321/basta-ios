import EponaKit
import SwiftUI

/// פתיחת יום: pick the worker, then the stand, then how many of each kind with the products'
/// photos and a running total; sent through `POST /v1/stall-ops/stations/issue` (`issued`, or
/// `received` when the worker's day is already open). The employee sees "היום קיבלת 34 זרים"
/// and confirms.
///
/// On a day already closed for that worker at that stand (End of Day, the stand's close or their
/// own, `GET /v1/stall-ops/day-lock`) it says when and by whom, and "פתח את היום מחדש ושלח"
/// reopens exactly those closes after a confirmation, then sends; without the right to reopen it
/// names who can. Mirrors the web's `OpenDay.tsx`.
struct OpenDayView: View {
    @Bindable var model: StockIssueModel
    @State private var sent = 0
    @State private var confirmReopen = false

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        let unit = model.unit(locale: locale)
        Form {
            if let done = model.done {
                Section {
                    NoticeBanner(text: doneText(name: done.name, total: done.total, kind: done.kind, unit: unit))
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
            }
            Section {
                Picker("control.openDay.worker", selection: Binding(get: { model.worker }, set: { model.pick(worker: $0) })) {
                    Text("control.openDay.pickWorker").tag(UUID?.none)
                    ForEach(model.workers) { w in
                        Text(w.name).tag(UUID?.some(w.id))
                    }
                }
                if model.worker != nil {
                    Picker("control.openDay.stand", selection: Binding(get: { model.stand }, set: { model.branch = $0 })) {
                        Text("control.openDay.pickStand").tag(UUID?.none)
                        ForEach(model.workerStands) { b in
                            Text(b.name).tag(UUID?.some(b.id))
                        }
                    }
                }
            } footer: {
                if model.worker != nil && model.opened && !model.startsNewDay {
                    Text("control.openDay.already \(model.chosenWorker?.name ?? "")")
                } else {
                    Text("control.openDay.subtitle")
                }
            }
            if model.locked, let name = model.chosenWorker?.name {
                Section {
                    DayLockNotice(locks: model.locks, name: name)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
            }
            if model.worker != nil && model.stand != nil {
                // "כמו פעם שעברה": the last order fills the grid, then anything can change.
                Section {
                    Button { model.repeatLastIssue() } label: {
                        Label("control.pack.lastTime", systemImage: "clock.arrow.circlepath")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.glass)
                    .disabled(model.lastIssue?.lines.isEmpty ?? true)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                } footer: {
                    if let day = model.lastIssue?.day {
                        Text("control.pack.lastTimeOf \(Bidi.ltr(JerusalemTime.shortDate(day)))")
                    } else if model.lastIssue != nil {
                        Text("control.pack.lastTimeNone")
                    }
                }
                Section {
                    StockStepperGrid(model: model)
                        .listRowInsets(EdgeInsets(top: Space.s2, leading: Space.s2, bottom: Space.s2, trailing: Space.s2))
                        .listRowBackground(Color.clear)
                } header: {
                    Text("control.openDay.stock")
                }
            }
            if let problem = model.problem {
                Section { ProblemBanner(error: problem) }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Backdrop())
        .navigationTitle(Text("control.openDay"))
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if model.worker != nil && model.stand != nil {
                if model.locked {
                    StockSubmitBar(total: model.total, unit: unit, busy: model.busy, enabled: model.canReopenAndSend,
                                   title: "control.openDay.reopenAndSend") {
                        confirmReopen = true
                    }
                } else {
                    StockSubmitBar(total: model.total, unit: unit, busy: model.busy, enabled: model.canSubmit,
                                   title: model.opened && !model.startsNewDay ? "control.openDay.addSubmit \(model.total) \(unit)" : "control.openDay.submit") {
                        Task {
                            if await model.submit(workerName: model.chosenWorker?.name ?? "") != nil { sent += 1 }
                        }
                    }
                }
            }
        }
        .confirmationDialog(
            Text("control.openDay.reopenTitle"),
            isPresented: $confirmReopen, titleVisibility: .visible
        ) {
            Button("control.openDay.reopenConfirm \(model.total) \(unit)") {
                Task {
                    let name = model.chosenWorker?.name ?? ""
                    let reason = String(localized: "control.openDay.reopenReason")
                    if await model.reopenAndSend(workerName: name, reason: reason) != nil { sent += 1 }
                }
            }
            Button("action.cancel", role: .cancel) {}
        } message: {
            Text("control.openDay.reopenLead \(model.chosenWorker?.name ?? "")")
        }
        .sensoryFeedback(.success, trigger: sent)
        .task { await model.load() }
        .task(id: lockKey) {
            await model.loadLock()
            await model.loadLastIssue()
        }
    }

    /// The day-lock read follows the chosen worker and stand.
    private var lockKey: String {
        "\(model.worker?.uuidString ?? "")|\(model.stand?.uuidString ?? "")"
    }

    private func doneText(name: String, total: Int, kind: IssueKind, unit: String) -> LocalizedStringResource {
        if kind == .issued {
            return "control.openDay.done \(name) \(total) \(unit)"
        }
        return "control.openDay.added \(name)"
    }
}

/// "היום נסגר ב-21:04 ע״י דנה": what closed the day (each close with its time and who), that stock
/// sent now wouldn't count for today, and, when the viewer can't reopen it, who can.
struct DayLockNotice: View {
    @Environment(\.fmt) private var fmt
    let locks: [DayLockOut]
    let name: String

    var body: some View {
        let names = DayLockPlan.reopeners(locks)
        VStack(alignment: .leading, spacing: Space.s2) {
            Label {
                VStack(alignment: .leading, spacing: Space.s1) {
                    if let main = DayLockPlan.main(locks) {
                        if main.closerName.isEmpty {
                            Text("control.openDay.lockedAt \(fmt.clock(main.closedAt))")
                                .font(.subheadline.weight(.bold))
                        } else {
                            Text("control.openDay.lockedAtBy \(fmt.clock(main.closedAt)) \(main.closerName)")
                                .font(.subheadline.weight(.bold))
                        }
                    }
                    ForEach(DayLockPlan.steps(locks)) { lock in
                        let kind = String(localized: kindText(lock))
                        if lock.closerName.isEmpty {
                            Text("control.openDay.lockItem \(kind) \(fmt.clock(lock.closedAt))")
                        } else {
                            Text("control.openDay.lockItemBy \(kind) \(fmt.clock(lock.closedAt)) \(lock.closerName)")
                        }
                    }
                    .font(.footnote)
                    Text("control.openDay.lockedBody")
                        .font(.footnote)
                    if !DayLockPlan.canReopenAll(locks) {
                        if names.isEmpty {
                            Text("control.openDay.cantReopenAnyone").font(.footnote.weight(.semibold))
                        } else {
                            Text("control.openDay.cantReopen \(names.joined(separator: ", "))")
                                .font(.footnote.weight(.semibold))
                        }
                    }
                }
            } icon: {
                Image(systemName: "lock.fill")
            }
        }
        .foregroundStyle(BrandColor.tintSkyInk)
        .padding(Space.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BrandColor.tintSky, in: .rect(cornerRadius: Radius.md))
        .accessibilityElement(children: .combine)
    }

    private func kindText(_ lock: DayLockOut) -> LocalizedStringResource {
        switch lock.closedBy {
        case .dayEnd: "control.openDay.lockKind.dayEnd"
        case .stand: "control.openDay.lockKind.stand"
        case .station: "control.openDay.lockKind.station \(name)"
        }
    }
}

/// "+ הוסף מלאי" for one worker (from their screen or a restock action): the same grid, sent
/// as `received`; the employee confirms it.
struct AddStockSheet: View {
    @Environment(\.dismiss) private var dismiss
    /// Kept for the sheet's life (the presenting screen re-renders while it polls).
    @State private var model: StockIssueModel
    let done: () -> Void

    init(model: StockIssueModel, done: @escaping () -> Void) {
        _model = State(initialValue: model)
        self.done = done
    }

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        let unit = model.unit(locale: locale)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s3) {
                    if let problem = model.problem { ProblemBanner(error: problem) }
                    if model.loading && model.products.isEmpty {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                    }
                    StockStepperGrid(model: model)
                }
                .padding(Space.s4)
            }
            .background(Backdrop())
            .navigationTitle(Text("control.employee.addStock"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("action.close", systemImage: "xmark") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                StockSubmitBar(total: model.total, unit: unit, busy: model.busy, enabled: model.canSubmit,
                               title: "control.openDay.addSubmit \(model.total) \(unit)") {
                    Task {
                        if await model.submit() != nil {
                            done()
                            dismiss()
                        }
                    }
                }
            }
            .task { await model.load() }
        }
        .presentationDetents([.large])
    }
}

/// A photo tile and a stepper per product, in the catalog's order.
struct StockStepperGrid: View {
    @Bindable var model: StockIssueModel

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: Space.s3), GridItem(.flexible())], spacing: Space.s3) {
            ForEach(model.products) { p in
                StockStepperTile(product: p, quantity: model.quantity(p.productId)) { value in
                    model.set(p.productId, value)
                }
            }
        }
    }
}

struct StockStepperTile: View {
    let product: ProductCardOut
    let quantity: Int
    let set: (Int) -> Void

    private var locale: String { AppLocale.current.rawValue }

    /// The number on the tile: whole packs for a product that has one, else units.
    private var shown: Int {
        guard let pack = product.pack else { return quantity }
        return PackLogic.packs(in: quantity, size: pack.size)
    }

    /// Units after one tap: a whole pack for a product that has one, else one unit.
    private func step(_ by: Int) -> Int {
        guard let pack = product.pack else { return quantity + by }
        return PackLogic.units(forPacks: shown + by, current: quantity, size: pack.size)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack(alignment: .top, spacing: Space.s2) {
                ProductThumb(name: product.name(locale: locale), path: product.photoUrl, size: 56)
                Text(product.name(locale: locale))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(BrandColor.ink)
                    .lineLimit(2)
                Spacer(minLength: 0)
            }
            HStack(spacing: Space.s2) {
                Button { set(step(-1)) } label: {
                    Image(systemName: "minus").frame(width: 44, height: 44)
                }
                .buttonStyle(.glass)
                .disabled(quantity <= 0)
                .accessibilityLabel(Text("control.openDay.less"))
                Text(String(shown))
                    .font(.system(.title2, design: .rounded).weight(.semibold))
                    .monospacedDigit()
                    .frame(maxWidth: .infinity)
                    .contentTransition(.numericText())
                Button { set(step(1)) } label: {
                    Image(systemName: "plus").frame(width: 44, height: 44)
                }
                .buttonStyle(.glass)
                .accessibilityLabel(Text("control.openDay.more"))
            }
            // A product that comes in buckets/cartons counts in them; what is sent stays units.
            if let pack = product.pack {
                Group {
                    if pack.unit == "carton" {
                        Text("control.pack.cartons \(pack.size) \(quantity)")
                    } else {
                        Text("control.pack.buckets \(pack.size) \(quantity)")
                    }
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(BrandColor.meadow)
                .monospacedDigit()
            }
        }
        .padding(Space.s3)
        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: Radius.lg)
            .strokeBorder(quantity > 0 ? BrandColor.meadow : BrandColor.line, lineWidth: quantity > 0 ? 2 : 1))
        .accessibilityElement(children: .contain)
        .accessibilityValue(Text(String(quantity)))
    }
}

/// The running total ("סה״כ 34 זרים") and the send button, floating over the grid.
struct StockSubmitBar: View {
    let total: Int
    let unit: String
    let busy: Bool
    let enabled: Bool
    let title: LocalizedStringKey
    let send: () -> Void

    var body: some View {
        HStack(spacing: Space.s3) {
            Text("control.openDay.total \(total) \(unit)")
                .font(.headline)
                .monospacedDigit()
                .contentTransition(.numericText())
            Spacer(minLength: Space.s2)
            Button(action: send) {
                HStack(spacing: Space.s2) {
                    if busy { ProgressView() }
                    Text(title).lineLimit(1).minimumScaleFactor(0.8)
                }
                .frame(minHeight: 48)
                .padding(.horizontal, Space.s2)
            }
            .buttonStyle(.glassProminent)
            .disabled(!enabled)
        }
        .padding(.horizontal, Space.s4)
        .padding(.vertical, Space.s3)
        .glassEffect(.regular, in: .rect(cornerRadius: Radius.lg))
        .padding(.horizontal, Space.s4)
        .padding(.bottom, Space.s2)
    }
}

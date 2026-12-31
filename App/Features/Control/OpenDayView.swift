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
        SitePage(title: Text("control.openDay"), subtitle: "control.openDay.subtitle") {
            if let done = model.done {
                NoticeBanner(text: doneText(name: done.name, total: done.total, kind: done.kind, unit: unit))
            }
            who
            VStack(alignment: .leading, spacing: Space.s3) {
                Text("control.openDay.stock").font(.sansBold(16, relativeTo: .headline)).foregroundStyle(BrandColor.ink)
                    .accessibilityAddTraits(.isHeader)
                if model.worker != nil && model.stand != nil { again }
                if model.loading && model.products.isEmpty {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                } else if model.products.isEmpty && model.problem == nil {
                    EmptyState(title: "control.openDay.noProducts", message: "control.openDay.noProductsBody", symbol: "camera.macro")
                } else {
                    StockStepperGrid(model: model)
                }
            }
            if let problem = model.problem { ProblemBanner(error: problem) }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if model.locked {
                StockSubmitBar(total: model.total, unit: unit, busy: model.busy, enabled: model.canReopenAndSend,
                               title: "control.openDay.reopenAndSend", icon: "lock.open", why: why) {
                    confirmReopen = true
                }
            } else {
                StockSubmitBar(total: model.total, unit: unit, busy: model.busy, enabled: model.canSubmit,
                               title: model.opened && !model.startsNewDay ? "control.openDay.addSubmit \(model.total) \(unit)" : "control.openDay.submit",
                               why: why) {
                    Task {
                        if await model.submit(workerName: model.chosenWorker?.name ?? "") != nil { sent += 1 }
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

    /// `.cc-open__who`: the face, then who and where, as the site's card.
    private var who: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            if let w = model.chosenWorker { WorkerFace(name: w.name, photo: nil, size: 56, id: w.id) }
            SiteSelect(
                label: "control.openDay.worker", placeholder: "control.openDay.pickWorker",
                value: Binding(get: { model.worker }, set: { model.pick(worker: $0) }),
                options: model.workers.map { w in (w.id, w.number.map { "\(w.name) · \(Bidi.ltr("#\($0)"))" } ?? w.name) })
            SiteSelect(
                label: "control.openDay.stand", placeholder: "control.openDay.pickStand",
                value: Binding(get: { model.stand }, set: { model.branch = $0 }),
                options: model.workerStands.map { b in
                    (b.id, b.takenBy.isEmpty ? b.name
                        : String(localized: "control.openDay.standTaken \(b.name) \(b.takenBy.joined(separator: ", "))"))
                })
            if let w = model.chosenWorker, model.opened, !model.locked, !model.startsNewDay {
                note("control.openDay.already \(w.name)")
            }
            if model.worker != nil && model.startsNewDay { note("control.openDay.newDayNotice") }
            if model.locked, let name = model.chosenWorker?.name { DayLockNotice(locks: model.locks, name: name) }
            if !model.loading && model.workers.isEmpty && model.problem == nil { note("control.openDay.noWorkers") }
        }
        .padding(Space.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.sansSemibold(16)).foregroundStyle(BrandColor.warning)
    }

    /// "כמו פעם שעברה": the last order fills the grid, then anything can change.
    private var again: some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            Button { model.repeatLastIssue() } label: {
                Label("control.pack.lastTime", icon: "clock.arrow.circlepath")
            }
            .buttonStyle(.brandSecondary)
            .disabled(model.lastIssue?.lines.isEmpty ?? true)
            Group {
                if let day = model.lastIssue?.day {
                    Text("control.pack.lastTimeOf \(Bidi.ltr(JerusalemTime.shortDate(day)))")
                } else if model.lastIssue != nil {
                    Text("control.pack.lastTimeNone")
                }
            }
            .font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
        }
    }

    private var why: LocalizedStringKey? {
        switch model.missing {
        case .worker: "control.openDay.whyWorker"
        case .stand: "control.openDay.whyStand"
        case .quantity: "control.openDay.whyQty"
        case .reopening: "control.openDay.whyLocked"
        case nil: nil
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
                BrandIcon("lock.fill")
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

/// A photo tile and a stepper per product, in the catalog's order (`.cc-grid`: two on a phone).
struct StockStepperGrid: View {
    @Bindable var model: StockIssueModel

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: Space.s3, alignment: .top)], spacing: Space.s3) {
            ForEach(model.products) { p in
                StockStepperTile(product: p, quantity: model.quantity(p.productId), busy: model.busy) { value in
                    model.set(p.productId, value)
                } setPack: { pack in
                    await model.setPack(p.productId, pack)
                }
            }
        }
    }
}

/// `.cc-tile`: the photo, the name, − n +, and the product's buckets or cartons.
struct StockStepperTile: View {
    let product: ProductCardOut
    let quantity: Int
    let busy: Bool
    let set: (Int) -> Void
    let setPack: (PackLogic.Pack?) async -> Bool
    /// Counted in single units on this phone although it comes in packs.
    @AppStorage private var inUnits: Bool
    @State private var editing = false
    @State private var unit: String
    @State private var size: String

    init(product: ProductCardOut, quantity: Int, busy: Bool, set: @escaping (Int) -> Void,
         setPack: @escaping (PackLogic.Pack?) async -> Bool) {
        self.product = product
        self.quantity = quantity
        self.busy = busy
        self.set = set
        self.setPack = setPack
        _inUnits = AppStorage(wrappedValue: false, "stockUnits.\(product.productId.uuidString)")
        _unit = State(initialValue: product.pack?.unit ?? "bucket")
        _size = State(initialValue: product.pack.map { String($0.size) } ?? "")
    }

    private var name: String { product.name(locale: AppLocale.current.rawValue) }
    /// The pack the stepper counts in; nil counts units.
    private var pack: PackLogic.Pack? { inUnits ? nil : product.pack }
    private var typed: PackLogic.Pack? { PackLogic.pack(size: Int(size), unit: unit) }

    var body: some View {
        VStack(spacing: Space.s2) {
            ProductThumb(name: name, path: product.photoUrl, size: 72)
            Text(name)
                .font(.sansSemibold(16))
                .foregroundStyle(BrandColor.ink)
                .frame(minHeight: 42, alignment: .top)
            if editing {
                editor
            } else {
                CountStepper(value: Binding(get: { shown }, set: { set(units($0)) }), label: name,
                             range: 0...(pack.map { 999 / $0.size } ?? 999))
                packs
            }
        }
        .multilineTextAlignment(.center)
        .padding(Space.s3)
        .frame(maxWidth: .infinity)
        .background(quantity > 0 ? BrandColor.meadowSoft.opacity(0.45) : .clear)
        .background(BrandColor.surfaceRaised)
        .clipShape(.rect(cornerRadius: Radius.md))
        .overlay(RoundedRectangle(cornerRadius: Radius.md)
            .strokeBorder(quantity > 0 ? BrandColor.meadow.opacity(0.55) : BrandColor.line, lineWidth: 1))
        .accessibilityElement(children: .contain)
    }

    /// The number on the tile: whole packs for a product counted in them, else units.
    private var shown: Int { pack.map { PackLogic.packs(in: quantity, size: $0.size) } ?? quantity }

    private func units(_ n: Int) -> Int {
        guard let pack else { return n }
        return PackLogic.units(forPacks: n, current: quantity, size: pack.size)
    }

    @ViewBuilder
    private var packs: some View {
        if let pack {
            Group {
                if pack.unit == "carton" {
                    Text("control.pack.cartons \(pack.size) \(quantity)")
                } else {
                    Text("control.pack.buckets \(pack.size) \(quantity)")
                }
            }
            .font(.sansSemibold(14, relativeTo: .footnote)).foregroundStyle(BrandColor.meadowStrong).monospacedDigit()
            link("control.pack.toUnits") { inUnits = true }
            link("control.pack.edit") { editing = true }
        } else if let has = product.pack {
            link(has.unit == "carton" ? "control.pack.toCartons \(has.size)" : "control.pack.toBuckets \(has.size)") { inUnits = false }
        } else {
            link("control.pack.convert") { editing = true }
        }
    }

    private func link(_ title: LocalizedStringKey, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Text(title).font(.sansSemibold(14, relativeTo: .footnote)).underline()
                .foregroundStyle(BrandColor.meadowStrong)
                .frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    /// "כמה יחידות בדלי": set once on the product, remembered from then on.
    private var editor: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            SiteSegments(label: "control.pack.unit", value: $unit,
                         options: [("bucket", "control.pack.bucket"), ("carton", "control.pack.carton")])
            Text(unit == "carton" ? "control.pack.sizeCarton" : "control.pack.sizeBucket")
                .font(.sansSemibold(14, relativeTo: .footnote))
            TextField(text: $size) { Text(verbatim: "") }
                .keyboardType(.numberPad)
                .fieldStyle()
                .accessibilityLabel(Text(unit == "carton" ? "control.pack.sizeCarton" : "control.pack.sizeBucket"))
            if !size.isEmpty && typed == nil {
                Text("control.pack.sizeHint").font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.danger)
            }
            Button { save(typed) } label: { Text("action.save").frame(maxWidth: .infinity) }
                .buttonStyle(.brandPrimary)
                .disabled(typed == nil || busy)
            Button { editing = false } label: { Text("action.cancel").frame(maxWidth: .infinity) }
                .buttonStyle(.brandGhost)
            if product.pack != nil { link("control.pack.clear") { save(nil) } }
        }
        .multilineTextAlignment(.leading)
    }

    private func save(_ pack: PackLogic.Pack?) {
        Task {
            guard await setPack(pack) else { return }
            if pack != nil { inUnits = false }
            editing = false
        }
    }
}

/// `.cc-open__bar`: what is still missing, the running total ("סה״כ 34 זרים") and the button.
struct StockSubmitBar: View {
    let total: Int
    let unit: String
    let busy: Bool
    let enabled: Bool
    let title: LocalizedStringKey
    var icon = "checkmark.circle"
    var why: LocalizedStringKey? = nil
    let send: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            if let why {
                Text(why).font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.s3) {
                    sum
                    Spacer(minLength: Space.s2)
                    button
                }
                VStack(alignment: .leading, spacing: Space.s2) {
                    sum
                    button
                }
            }
        }
        .padding(.horizontal, Space.s4)
        .padding(.vertical, Space.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.md))
        .overlay(RoundedRectangle(cornerRadius: Radius.md).strokeBorder(BrandColor.line, lineWidth: 1))
        .shadow(color: .black.opacity(0.1), radius: 12, y: 4)
        .padding(.horizontal, Space.s4)
        .padding(.bottom, Space.s2)
    }

    private var sum: some View {
        Text("control.openDay.total \(total) \(unit)")
            .font(.sansSemibold(18, relativeTo: .headline))
            .foregroundStyle(BrandColor.ink)
            .monospacedDigit()
            .contentTransition(.numericText())
    }

    private var button: some View {
        Button(action: send) {
            HStack(spacing: Space.s2) {
                if busy { ProgressView() } else { BrandIcon(icon) }
                Text(title).lineLimit(1).fixedSize()
            }
            .frame(minHeight: 52)
        }
        .buttonStyle(.brandPrimary)
        .disabled(!enabled)
    }
}

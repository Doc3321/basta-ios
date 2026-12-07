import EponaKit
import SwiftUI

/// "העברת זרים" (the web's `/ops/transfers/new`, `ManualTransfer.tsx`): three steps (מאיזה דוכן →
/// לאיזה דוכן → מה ומה הכמות), photo tiles with − / + / "הכל" and both stands' before → after
/// live, a confirmation, then the stock moves at once on both sides
/// (`POST /v1/stall-ops/transfers/manual`). A closed day reopens exactly its locks first; the
/// success screen offers "ביטול" while nothing of it was sold.
struct ManualTransferView: View {
    @Bindable var model: ManualTransferModel
    @State private var confirm = false
    @State private var sent = 0

    private var locale: String { AppLocale.current.rawValue }
    private var unit: String { model.setup?.unit(locale: locale) ?? String(localized: "control.manual.unitFallback") }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s4) {
                if let problem = model.problem {
                    ProblemBanner(error: problem)
                }
                if let result = model.result {
                    ManualTransferResult(result: result, unit: unit, busy: model.busy,
                                         undo: { Task { await model.undo() } },
                                         another: { model.another() })
                } else if model.setup == nil {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 120)
                } else if model.stands.count < 2 {
                    Text("control.manual.noStands").foregroundStyle(BrandColor.inkMuted)
                } else {
                    stepHeader
                    switch model.step {
                    case .from: fromStep
                    case .to: toStep
                    case .what: whatStep
                    }
                }
            }
            .padding(Space.s4)
            .padding(.bottom, 120)
        }
        .background(Backdrop())
        .navigationTitle(Text("control.manual.title"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if model.result == nil && model.step != .from {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("control.manual.back") { model.back() }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if model.result == nil && model.step == .what { bar }
        }
        .confirmationDialog(Text("control.manual.confirmTitle"), isPresented: $confirm, titleVisibility: .visible) {
            Button("control.manual.confirm") {
                Task { if await model.send() { sent += 1 } }
            }
            Button("action.cancel", role: .cancel) {}
        } message: {
            if let s = model.source, let d = model.destination {
                Text("control.manual.confirmLead \(model.total) \(unit) \(s.name) \(d.name)")
            }
        }
        .sensoryFeedback(.success, trigger: sent)
        .refreshable { await model.load() }
        .task {
            // Polled like the web page (every 20 s) while the screen is open.
            while !Task.isCancelled {
                await model.load()
                try? await Task.sleep(for: .seconds(20))
            }
        }
    }

    // MARK: steps

    private var stepHeader: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("control.manual.stepOf \(model.step.rawValue)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(BrandColor.meadowStrong)
            Text(stepTitle).font(.title3.weight(.bold)).foregroundStyle(BrandColor.ink)
            Text(stepHint).font(.footnote).foregroundStyle(BrandColor.inkMuted)
        }
        .accessibilityElement(children: .combine)
    }

    private var stepTitle: LocalizedStringKey {
        switch model.step {
        case .from: "control.manual.step.from"
        case .to: "control.manual.step.to"
        case .what: "control.manual.step.what"
        }
    }

    private var stepHint: LocalizedStringKey {
        switch model.step {
        case .from: "control.manual.stepHint.from"
        case .to: "control.manual.stepHint.to"
        case .what: "control.manual.stepHint.what"
        }
    }

    private var fromStep: some View {
        VStack(spacing: Space.s2) {
            ForEach(model.stands) { s in
                ManualStandRow(stand: s, unit: unit, selected: s.branchId == model.from,
                               closed: s.closedFrom, receiver: nil, showReceiver: false) {
                    model.pickFrom(s.branchId)
                }
                .disabled(s.left == 0 && s.branchId != model.from)
            }
        }
    }

    private var toStep: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            ForEach(model.destinations) { s in
                ManualStandRow(stand: s, unit: unit, selected: s.branchId == model.to,
                               closed: ManualTransferLogic.toClosed(s, receiver: s.receiver),
                               receiver: s.receiver, showReceiver: true) {
                    model.pickTo(s.branchId)
                }
            }
        }
    }

    private var whatStep: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            if let s = model.source, let d = model.destination {
                HStack(spacing: Space.s2) {
                    Text(verbatim: s.name).font(.headline)
                    Image(systemName: "arrow.forward").flipsForRightToLeftLayoutDirection(true)
                        .accessibilityHidden(true)
                    Text(verbatim: d.name).font(.headline)
                    Spacer()
                    Button("control.manual.change") { model.step = .from }
                        .buttonStyle(.glass)
                        .frame(minHeight: 48)
                }
                receiverPicker(d)
            }
            if model.shrank {
                NoticeBanner(text: "control.manual.shortNotice")
            }
            if model.closedOnly && !model.locks.isEmpty {
                DayLockNotice(locks: model.locks, name: model.receiver?.name ?? "")
            }
            if model.products.isEmpty {
                Text("control.manual.nothingHere").foregroundStyle(BrandColor.inkMuted)
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: Space.s3), GridItem(.flexible())],
                          spacing: Space.s3) {
                    ForEach(model.products) { p in
                        ManualProductTile(
                            product: p, quantity: model.quantity(p.productId), held: model.held(p.productId),
                            fromName: model.source?.name ?? "", toName: model.destination?.name ?? "",
                            toBefore: ManualTransferLogic.left(model.destination, p.productId),
                            set: { model.set(p.productId, $0) },
                            all: { model.toggleAll(p.productId) })
                    }
                }
            }
            TextField("control.manual.note", text: $model.note, axis: .vertical)
                .lineLimit(1...3)
                .padding(Space.s3)
                .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.md))
        }
    }

    @ViewBuilder
    private func receiverPicker(_ d: ManualStandOut) -> some View {
        let own = d.receivers
        if own.count != 1 || d.receiver == nil {
            Picker("control.manual.pickReceiver", selection: Binding(
                get: { model.receiver?.workerId },
                set: { model.receiverID = $0 })) {
                Text("control.manual.pickReceiver").tag(UUID?.none)
                if own.isEmpty {
                    ForEach(model.workers) { w in Text(verbatim: w.name).tag(UUID?.some(w.id)) }
                } else {
                    ForEach(own) { r in Text(verbatim: r.name).tag(UUID?.some(r.workerId)) }
                }
            }
            .pickerStyle(.menu)
            .frame(minHeight: 48)
        } else if let r = d.receiver {
            Label { Text("control.manual.receiverLine \(r.name)") } icon: { Image(systemName: "person.fill") }
                .font(.subheadline)
                .foregroundStyle(BrandColor.inkMuted)
        }
    }

    private var bar: some View {
        HStack(spacing: Space.s3) {
            VStack(alignment: .leading, spacing: 2) {
                Text("control.manual.total \(model.total) \(unit)")
                    .font(.headline)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                if let why = model.blocker {
                    Text(whyText(why)).font(.caption).foregroundStyle(BrandColor.inkMuted)
                }
            }
            Spacer(minLength: Space.s2)
            if model.closedOnly && !model.locks.isEmpty {
                Button {
                    Task {
                        if await model.reopen(reason: String(localized: "control.manual.reopenReason")) {
                            confirm = model.canSend
                        }
                    }
                } label: {
                    Label("control.manual.reopenAndSend", systemImage: "lock.open")
                        .frame(minHeight: 48)
                }
                .buttonStyle(.glassProminent)
                .disabled(!model.canReopenAndSend)
            } else {
                Button { confirm = true } label: {
                    HStack(spacing: Space.s2) {
                        if model.busy { ProgressView() }
                        Text("control.manual.submit \(model.total) \(unit)").lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(minHeight: 48)
                    .padding(.horizontal, Space.s2)
                }
                .buttonStyle(.glassProminent)
                .disabled(!model.canSend)
            }
        }
        .padding(.horizontal, Space.s4)
        .padding(.vertical, Space.s3)
        .glassEffect(.regular, in: .rect(cornerRadius: Radius.lg))
        .padding(.horizontal, Space.s4)
        .padding(.bottom, Space.s2)
    }

    private func whyText(_ b: ManualTransferLogic.Blocker) -> LocalizedStringKey {
        switch b {
        case .pickFrom: "control.manual.why.pickFrom"
        case .pickTo: "control.manual.why.pickTo"
        case .same: "control.manual.why.same"
        case .fromClosed: "control.manual.why.fromClosed"
        case .toClosed: "control.manual.why.toClosed"
        case .noReceiver: "control.manual.why.noReceiver"
        case .noQty: "control.manual.why.noQty"
        case .over: "control.manual.why.over"
        }
    }
}

/// One stand to pick: its name, what it holds now, who receives there and a closed day.
struct ManualStandRow: View {
    let stand: ManualStandOut
    let unit: String
    let selected: Bool
    let closed: Bool
    let receiver: ManualReceiverOut?
    let showReceiver: Bool
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            HStack(spacing: Space.s3) {
                Image(systemName: "storefront")
                    .font(.title3)
                    .frame(width: 44, height: 44)
                    .background(BrandColor.meadowSoft, in: .rect(cornerRadius: Radius.md))
                    .foregroundStyle(BrandColor.meadowStrong)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: stand.name).font(.headline).foregroundStyle(BrandColor.ink)
                    if stand.left > 0 {
                        Text("control.manual.standLeft \(stand.left) \(unit)")
                            .font(.subheadline).monospacedDigit().foregroundStyle(BrandColor.inkMuted)
                    } else {
                        Text("control.manual.standEmpty").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
                    }
                    if showReceiver {
                        if let receiver {
                            Text("control.manual.receiverLine \(receiver.name)")
                                .font(.caption).foregroundStyle(BrandColor.inkMuted)
                        } else {
                            Text("control.manual.noReceiver").font(.caption).foregroundStyle(BrandColor.inkMuted)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if closed {
                    ToneBadge(text: Text("control.manual.standClosed"), tone: .warning)
                }
                if selected {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(BrandColor.meadowStrong)
                }
            }
            .padding(Space.s3)
            .frame(minHeight: 72)
            .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
            .overlay(RoundedRectangle(cornerRadius: Radius.lg)
                .strokeBorder(selected ? BrandColor.meadow : BrandColor.line, lineWidth: selected ? 2 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A product to move: photo, what the sending stand holds, − qty + and "הכל", and both stands'
/// before → after for it.
struct ManualProductTile: View {
    let product: ManualProductOut
    let quantity: Int
    let held: Int
    let fromName: String
    let toName: String
    let toBefore: Int
    let set: (Int) -> Void
    let all: () -> Void

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack(alignment: .top, spacing: Space.s2) {
                ProductThumb(name: product.name(locale: locale), path: product.photoUrl, size: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: product.name(locale: locale))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(BrandColor.ink)
                        .lineLimit(2)
                    Text("control.manual.heldHere \(held)")
                        .font(.caption).monospacedDigit().foregroundStyle(BrandColor.inkMuted)
                }
                Spacer(minLength: 0)
            }
            ManualBeforeAfter(stand: fromName, before: held, after: held - quantity, up: false)
            ManualBeforeAfter(stand: toName, before: toBefore, after: toBefore + quantity, up: true)
            HStack(spacing: Space.s2) {
                Button { set(quantity - 1) } label: {
                    Image(systemName: "minus").frame(width: 48, height: 48)
                }
                .buttonStyle(.glass)
                .disabled(quantity <= 0)
                .accessibilityLabel(Text("control.manual.less"))
                Text(String(quantity))
                    .font(.system(.title2, design: .rounded).weight(.semibold))
                    .monospacedDigit()
                    .frame(maxWidth: .infinity)
                    .contentTransition(.numericText())
                Button { set(quantity + 1) } label: {
                    Image(systemName: "plus").frame(width: 48, height: 48)
                }
                .buttonStyle(.glass)
                .disabled(quantity >= held)
                .accessibilityLabel(Text("control.manual.more"))
            }
            Button(action: all) {
                Text("control.manual.all").frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.glass)
        }
        .padding(Space.s3)
        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: Radius.lg)
            .strokeBorder(quantity > 0 ? BrandColor.meadow : BrandColor.line, lineWidth: quantity > 0 ? 2 : 1))
        .accessibilityElement(children: .contain)
        .accessibilityValue(Text(String(quantity)))
    }
}

/// "חדרה 30 → 25": one stand's number for a product before and after the move.
struct ManualBeforeAfter: View {
    let stand: String
    let before: Int
    let after: Int
    let up: Bool

    var body: some View {
        HStack(spacing: Space.s1) {
            Text(verbatim: stand).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: String(before)).foregroundStyle(BrandColor.inkMuted)
            if before != after {
                Image(systemName: "arrow.forward").font(.caption2)
                    .flipsForRightToLeftLayoutDirection(true)
                    .accessibilityHidden(true)
                Text(verbatim: String(after)).bold()
                    .foregroundStyle(up ? BrandColor.meadowStrong : BrandColor.ink)
            }
        }
        .font(.caption)
        .monospacedDigit()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("control.manual.beforeAfterA11y \(stand) \(before) \(after)"))
    }
}

/// The move done (or undone): the server's sentence, each product before → after, who received,
/// "העברה נוספת" and, while nothing of it sold, "ביטול".
struct ManualTransferResult: View {
    let result: ManualTransferOut
    let unit: String
    let busy: Bool
    let undo: () -> Void
    let another: () -> Void

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        VStack(spacing: Space.s3) {
            Image(systemName: result.undone ? "arrow.uturn.backward.circle.fill" : "checkmark.circle.fill")
                .font(.system(size: 56))
                .foregroundStyle(result.undone ? BrandColor.inkMuted : BrandColor.meadowStrong)
            if result.undone {
                Text("control.manual.undone \(result.fromName)").font(.title3.weight(.bold))
            } else {
                Text("control.manual.successTitle").font(.title3.weight(.bold))
                Text(verbatim: result.sentence(locale: locale)).font(.body)
            }
            VStack(spacing: Space.s2) {
                ForEach(result.lines) { l in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: "\(l.quantity) \(l.name(locale: locale))").font(.subheadline.weight(.semibold))
                        ManualBeforeAfter(stand: result.fromName, before: l.fromBefore, after: l.fromAfter, up: false)
                        ManualBeforeAfter(stand: result.toName, before: l.toBefore, after: l.toAfter, up: true)
                    }
                    .padding(Space.s2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.md))
                }
            }
            Text("control.manual.total \(result.total) \(unit)").font(.headline).monospacedDigit()
            if let r = result.receiver, !result.undone {
                Text("control.manual.receiverLine \(r.name)").font(.footnote).foregroundStyle(BrandColor.inkMuted)
            }
            Button(action: another) {
                Label("control.manual.another", systemImage: "arrow.left.arrow.right")
                    .frame(maxWidth: .infinity, minHeight: 56)
            }
            .buttonStyle(.glassProminent)
            if !result.undone && result.canUndo {
                Button(action: undo) {
                    Label("control.manual.undo", systemImage: "arrow.uturn.backward")
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.glass)
                .disabled(busy)
                Text("control.manual.successUndoHint").font(.footnote).foregroundStyle(BrandColor.inkMuted)
            }
        }
        .multilineTextAlignment(.center)
        .padding(Space.s4)
        .frame(maxWidth: .infinity)
    }
}

/// Keeps the screen's model for its life (the destination is rebuilt while the home polls).
struct ManualTransferScreen: View {
    @State private var model: ManualTransferModel

    init(model: ManualTransferModel) { _model = State(initialValue: model) }

    var body: some View { ManualTransferView(model: model) }
}

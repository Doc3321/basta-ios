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
        SitePage(title: Text("control.manual.title"), subtitle: "control.manual.subtitle") {
            if let problem = model.problem {
                ProblemBanner(error: problem)
            }
            if let result = model.result {
                ManualTransferResult(result: result, unit: unit, busy: model.busy,
                                     undo: { Task { await model.undo() } },
                                     another: { model.another() })
            } else if model.setup == nil {
                if model.problem == nil { ProgressView().frame(maxWidth: .infinity, minHeight: 120) }
            } else if model.stands.count < 2 {
                EmptyState(title: "control.manual.noStands", message: nil, symbol: "storefront")
            } else {
                stepHeader
                switch model.step {
                case .from: fromStep
                case .to: toStep
                case .what: whatStep
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if model.result == nil && model.stands.count > 1 { bar }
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

    /// `.mt-step__head`: the step's number in a circle, its question, and the way back.
    private var stepHeader: some View {
        HStack(alignment: .top, spacing: Space.s3) {
            Text(verbatim: String(model.step.rawValue))
                .font(.sansBold(16)).foregroundStyle(BrandColor.onMeadow)
                .frame(width: 36, height: 36)
                .background(BrandColor.meadow, in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("control.manual.stepOf \(model.step.rawValue)")
                    .font(.sansSemibold(13, relativeTo: .footnote)).foregroundStyle(BrandColor.meadowStrong)
                Text(stepTitle).font(.sansBold(16, relativeTo: .headline)).foregroundStyle(BrandColor.ink)
                Text(stepHint).font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if model.step != .from {
                TransferPill(title: "control.manual.back") { model.back() }
            }
        }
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
                    WrapRow(spacing: Space.s2) {
                        Text(verbatim: s.name)
                        Image(systemName: "arrow.forward").accessibilityHidden(true)
                        Text(verbatim: d.name)
                    }
                    .font(.sansBold(17, relativeTo: .headline)).foregroundStyle(BrandColor.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    TransferPill(title: "control.manual.change") { model.step = .from }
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
                EmptyState(title: "control.manual.nothingHere", message: nil, symbol: "camera.macro")
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 164), spacing: Space.s3, alignment: .top)], spacing: Space.s3) {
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
            VStack(alignment: .leading, spacing: Space.s1) {
                Text("control.manual.note").font(.sansSemibold(14, relativeTo: .footnote)).foregroundStyle(BrandColor.ink)
                    .accessibilityHidden(true)
                TextField(text: Binding(get: { model.note }, set: { model.note = String($0.prefix(300)) }),
                          prompt: Text("control.manual.notePlaceholder"), axis: .vertical) { Text("control.manual.note") }
                    .lineLimit(2...4)
                    .padding(.vertical, Space.s2)
                    .fieldStyle()
            }
        }
    }

    @ViewBuilder
    private func receiverPicker(_ d: ManualStandOut) -> some View {
        let own = d.receivers
        if own.count != 1 || d.receiver == nil {
            SiteSelect(
                label: "control.manual.pickReceiver", placeholder: "control.manual.pickReceiver",
                value: Binding(get: { model.receiver?.workerId }, set: { model.receiverID = $0 }),
                options: own.isEmpty ? model.workers.map { ($0.id, $0.name) } : own.map { ($0.workerId, $0.name) })
        } else if let r = d.receiver {
            Label { Text("control.manual.receiverLine \(r.name)") } icon: { BrandIcon("person.fill") }
                .font(.subheadline)
                .foregroundStyle(BrandColor.inkMuted)
        }
    }

    /// `.mt-bar`: the total and what is missing beside the button, on every step.
    private var bar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.s3) {
                barInfo
                Spacer(minLength: Space.s2)
                barButton
            }
            VStack(alignment: .leading, spacing: Space.s2) {
                barInfo
                barButton
            }
        }
        .padding(.horizontal, Space.s4)
        .padding(.vertical, Space.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
        .shadow(color: .black.opacity(0.1), radius: 12, y: 4)
        .padding(.horizontal, Space.s4)
        .padding(.bottom, Space.s2)
    }

    private var barInfo: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("control.manual.total \(model.total) \(unit)")
                .font(.sansSemibold(18, relativeTo: .headline)).foregroundStyle(BrandColor.ink)
                .monospacedDigit()
                .contentTransition(.numericText())
            if let why = model.blocker, !model.busy {
                Text(whyText(why)).font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
            }
        }
    }

    @ViewBuilder
    private var barButton: some View {
        if model.closedOnly && !model.locks.isEmpty {
            Button {
                Task {
                    if await model.reopen(reason: String(localized: "control.manual.reopenReason")) {
                        confirm = model.canSend
                    }
                }
            } label: {
                Label("control.manual.reopenAndSend", icon: "lock.open").lineLimit(1).fixedSize().frame(minHeight: 52)
            }
            .buttonStyle(.brandPrimary)
            .disabled(!model.canReopenAndSend)
        } else {
            Button { confirm = true } label: {
                HStack(spacing: Space.s2) {
                    if model.busy { ProgressView() } else { BrandIcon("arrow.left.arrow.right") }
                    Text("control.manual.submit \(model.total) \(unit)").lineLimit(1).fixedSize()
                }
                .frame(minHeight: 52)
            }
            .buttonStyle(.brandPrimary)
            .disabled(!model.canSend)
        }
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

/// `.mt-step__back`: a small outlined pill.
private struct TransferPill: View {
    let title: LocalizedStringKey
    let run: () -> Void

    var body: some View {
        Button(action: run) {
            Text(title).font(.sansSemibold(14, relativeTo: .footnote)).foregroundStyle(BrandColor.ink)
                .padding(.horizontal, Space.s3)
                .frame(minHeight: 48)
                .background(BrandColor.surface, in: .capsule)
                .overlay(Capsule().strokeBorder(BrandColor.lineStrong, lineWidth: 1))
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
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
                BrandIcon("storefront")
                    .font(.title3)
                    .frame(width: 44, height: 44)
                    .background(BrandColor.meadowSoft, in: .rect(cornerRadius: Radius.md))
                    .foregroundStyle(BrandColor.meadowStrong)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: stand.name).font(.sansBold(17, relativeTo: .headline)).foregroundStyle(BrandColor.ink)
                    if stand.left > 0 {
                        Text("control.manual.standLeft \(stand.left) \(unit)")
                            .font(.sans(16)).monospacedDigit().foregroundStyle(BrandColor.inkMuted)
                    } else {
                        Text("control.manual.standEmpty").font(.sans(16)).foregroundStyle(BrandColor.inkMuted)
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
                    BrandIcon("checkmark.circle.fill").foregroundStyle(BrandColor.meadowStrong)
                }
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, Space.s4)
            .padding(.vertical, Space.s3)
            .frame(minHeight: 72)
            .background(selected ? BrandColor.meadowSoft.opacity(0.45) : .clear, in: .rect(cornerRadius: Radius.lg))
            .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
            .overlay(RoundedRectangle(cornerRadius: Radius.lg)
                .strokeBorder(selected ? BrandColor.meadow : BrandColor.line, lineWidth: 2))
            .contentShape(.rect)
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
        VStack(alignment: .leading, spacing: 0) {
            BrandColor.meadowSoft
                .aspectRatio(4 / 3, contentMode: .fit)
                .overlay {
                    if let photo = product.photoUrl {
                        SignedThumb(path: photo, size: 200, circle: false)
                    } else {
                        BrandIcon("camera.macro").font(.system(size: 32)).foregroundStyle(BrandColor.meadowStrong)
                    }
                }
                .clipped()
                .accessibilityHidden(true)
                .overlay(alignment: .bottomLeading) {
                    Text("control.manual.heldHere \(held)")
                        .font(.sansBold(13, relativeTo: .footnote)).monospacedDigit().foregroundStyle(BrandColor.ink)
                        .padding(.horizontal, 10).padding(.vertical, 2)
                        .background(BrandColor.surfaceRaised, in: .capsule)
                        .shadow(color: .black.opacity(0.1), radius: 3, y: 1)
                        .padding(Space.s2)
                }
            VStack(alignment: .leading, spacing: Space.s1) {
                Text(verbatim: product.name(locale: locale)).font(.sansBold(16)).foregroundStyle(BrandColor.ink)
                ManualBeforeAfter(stand: fromName, before: held, after: held - quantity, up: false)
                ManualBeforeAfter(stand: toName, before: toBefore, after: toBefore + quantity, up: true)
            }
            .padding(EdgeInsets(top: 10, leading: 12, bottom: 4, trailing: 12))
            VStack(spacing: Space.s2) {
                HStack(spacing: Space.s2) {
                    round("minus", "control.manual.less", filled: false, disabled: quantity <= 0) { set(quantity - 1) }
                    Text(verbatim: String(quantity))
                        .font(.sansBold(21, relativeTo: .title2)).foregroundStyle(BrandColor.ink)
                        .monospacedDigit()
                        .frame(maxWidth: .infinity)
                        .contentTransition(.numericText())
                    round("plus", "control.manual.more", filled: true, disabled: quantity >= held) { set(quantity + 1) }
                }
                Button(action: all) {
                    let on = quantity > 0 && quantity == held
                    Text("control.manual.all").font(.sansBold(16)).foregroundStyle(BrandColor.meadowStrong)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(on ? BrandColor.meadowSoft : .clear, in: .capsule)
                        .overlay(Capsule().strokeBorder(BrandColor.meadow, style: StrokeStyle(lineWidth: 1, dash: on ? [] : [4, 3])))
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
            }
            .padding(EdgeInsets(top: 8, leading: 12, bottom: 12, trailing: 12))
        }
        .background(BrandColor.surfaceRaised)
        .clipShape(.rect(cornerRadius: Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: Radius.lg)
            .strokeBorder(quantity > 0 ? BrandColor.meadow : BrandColor.line, lineWidth: 2))
        .accessibilityElement(children: .contain)
        .accessibilityValue(Text(String(quantity)))
    }

    /// `.mt-btn`: a round − or +.
    private func round(_ icon: String, _ label: LocalizedStringKey, filled: Bool, disabled: Bool, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            BrandIcon(icon).font(.sans(20)).foregroundStyle(filled ? BrandColor.onMeadow : BrandColor.ink)
                .frame(width: 48, height: 48)
                .background(filled ? BrandColor.meadow : BrandColor.surface, in: .circle)
                .overlay(Circle().strokeBorder(filled ? BrandColor.meadow : BrandColor.lineStrong, lineWidth: 1))
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
        .accessibilityLabel(Text(label))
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
                    .accessibilityHidden(true)
                Text(verbatim: String(after)).bold()
                    .foregroundStyle(up ? BrandColor.meadowStrong : BrandColor.ink)
            }
        }
        .font(.sans(13, relativeTo: .footnote))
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
                Label("control.manual.another", icon: "arrow.left.arrow.right")
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.brandPrimary)
            if !result.undone && result.canUndo {
                Button(action: undo) {
                    Label("control.manual.undo", icon: "arrow.uturn.backward")
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.brandSecondary)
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

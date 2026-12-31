import EponaKit
import SwiftUI

/// "החלפת עובד בדוכן": hand the stand to the next worker (what's left and the cash, in three
/// steps), wait for them, or take it over (accept the counts, or record your own: a dispute).
/// On an employee's phone the sign-in confirms each side; on the shared till each side types
/// their PIN, and the incoming worker then sells on this till.
struct HandoverFlowView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fmt) private var fmt
    @Bindable var model: HandoverModel
    /// The till this runs on (till mode): the incoming worker takes it over after a PIN accept.
    var pos: PosModel?
    @State private var step = 1
    @State private var cancelPin = ""
    @State private var askCancelPin: HandoverOut?

    var body: some View {
        SitePage(title: Text("handover.title"), subtitle: "handover.subtitle") {
            if let problem = model.problem {
                ProblemBanner(error: problem, retry: model.prefill == nil ? { Task { await model.load() } } : nil)
            }
            SiteSections {
            if let outcome = model.outcome {
                outcomeSection(outcome)
            } else if !model.loaded {
                ProgressView().frame(maxWidth: .infinity, minHeight: 160)
            } else if let mine = model.mine {
                waiting(mine)
            } else if let incoming = model.incoming {
                accept(incoming)
            } else {
                handOver
            }
            }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("action.close", systemImage: "xmark") { dismiss() } }
        }
        .disabled(model.busy)
        .task { await model.load() }
        .task { await model.watch() }
        .alert("handover.cancelPinTitle", isPresented: Binding(get: { askCancelPin != nil }, set: { if !$0 { askCancelPin = nil } }), presenting: askCancelPin) { h in
            SecureField("handover.pin", text: $cancelPin).keyboardType(.numberPad)
            Button("handover.cancel", role: .destructive) {
                Task {
                    await model.cancel(h, pin: cancelPin)
                    cancelPin = ""
                }
            }
            Button("action.cancel", role: .cancel) { cancelPin = "" }
        }
    }

    // MARK: outcome

    @ViewBuilder
    private func outcomeSection(_ outcome: HandoverModel.Outcome) -> some View {
        Section {
            switch outcome {
            case .started:
                Label("handover.started", icon: "clock").foregroundStyle(BrandColor.success)
            case .startQueued, .acceptQueued:
                Label("handover.queued", icon: "icloud.and.arrow.up").foregroundStyle(BrandColor.warning)
            case .accepted(let out):
                VStack(alignment: .leading, spacing: Space.s2) {
                    Label(out.status == .disputed ? LocalizedStringKey("handover.disputedDone") : LocalizedStringKey("handover.acceptedDone"),
                          systemImage: out.status == .disputed ? "exclamationmark.bubble" : "checkmark.seal.fill")
                        .font(.headline)
                        .foregroundStyle(out.status == .disputed ? BrandColor.warning : BrandColor.success)
                    if out.status == .disputed {
                        Text("handover.disputedBody").font(.subheadline)
                    } else {
                        Text("handover.acceptedBody \(fmt.money(out.cashAcceptedAgorot ?? out.cashCountedAgorot))").font(.subheadline)
                    }
                }
            case .cancelled:
                Label("handover.cancelled", icon: "arrow.uturn.backward").foregroundStyle(BrandColor.inkMuted)
            }
            Button("handover.done") {
                if case .cancelled = outcome {
                    model.clearOutcome()
                    step = 1
                } else {
                    dismiss()
                }
            }
            .buttonStyle(.brandPrimary)
        }
    }

    // MARK: waiting for the next worker

    private func waiting(_ h: HandoverOut) -> some View {
        Section {
            Label("handover.waiting \(h.toName ?? String(localized: "handover.nextWorker"))", icon: "clock")
                .font(.headline)
            Text("handover.waitingBody \(h.countedUnits) \(fmt.money(h.cashCountedAgorot))")
                .font(.subheadline)
                .foregroundStyle(BrandColor.inkMuted)
            Button("handover.cancel") {
                if model.mode == .till {
                    askCancelPin = h
                } else {
                    Task { await model.cancel(h) }
                }
            }
            .buttonStyle(.brandSecondary)
        }
    }

    // MARK: the incoming worker

    @ViewBuilder
    private func accept(_ h: HandoverOut) -> some View {
        let differs = model.differs(h)
        Section {
            HStack {
                Label("handover.incoming \(h.fromName)", icon: "person.crop.circle")
                    .font(.display(18, relativeTo: .headline))
                Spacer()
                Text(fmt.clock(h.startedAt)).font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
            }
            .foregroundStyle(BrandColor.ink)
            .toneWash(.warning)
            Text("handover.checkCounts").font(.sans(16)).foregroundStyle(BrandColor.ink)
        }
        Section {
            ForEach(h.lines) { line in
                HandoverCountRow(
                    name: line.name(locale: AppLocale.current.rawValue), base: line.counted,
                    value: Binding(get: { HandoverMath.incoming(line, model.incomingCounts) },
                                   set: { model.incomingCounts[line.productId] = max(0, $0) }))
                .siteBox()
            }
        }
        Section {
            SiteField(label: "handover.cashReceived", text: Binding(
                get: { model.incomingCashText.isEmpty ? HandoverMath.cashInput(h.cashCountedAgorot) : model.incomingCashText },
                set: { model.incomingCashText = $0 }), decimal: true)
        } footer: {
            Text("handover.cashCountedBy \(h.fromName) \(fmt.money(h.cashCountedAgorot))")
        }
        if differs {
            Section {
                VStack(alignment: .leading, spacing: Space.s1) {
                    Text("handover.disputeNote").font(.sansSemibold(14, relativeTo: .footnote)).foregroundStyle(BrandColor.ink)
                        .accessibilityHidden(true)
                    TextField(text: $model.incomingNote, axis: .vertical) { Text("handover.disputeNote") }.lineLimit(2...4).fieldStyle()
                }
            } footer: {
                Text("handover.disputeHint")
            }
        }
        Section {
            if model.acceptNeedsPin(h) {
                SiteSelect(label: "handover.whoTakes", placeholder: "handover.choose", value: $model.incomingWorker,
                           options: model.workers.filter { $0.id != h.fromWorkerId }.map { ($0.id, $0.name) }, none: "handover.choose")
                pinField("handover.pin", $model.incomingPin)
            } else {
                Text("handover.confirmBySession").font(.footnote).foregroundStyle(BrandColor.inkMuted)
            }
            Button {
                Task { await acceptTapped(h) }
            } label: {
                Label(differs ? LocalizedStringKey("handover.acceptDisputed") : LocalizedStringKey("handover.accept"),
                      systemImage: differs ? "exclamationmark.bubble" : "banknote")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.brandPrimary)
            .disabled(model.acceptNeedsPin(h) && (model.incomingWorker == nil || model.incomingPin.count < 4))
        }
    }

    private func acceptTapped(_ h: HandoverOut) async {
        guard await model.accept(h) else { return }
        // A PIN accept on the shared till: the incoming worker now sells here.
        if let pos, case .accepted(let out)? = model.outcome, let adopted = model.adoptedWorker(out) {
            await pos.adoptWorker(adopted.worker, token: adopted.token, expiresIn: adopted.expiresIn)
        }
    }

    // MARK: the outgoing worker, three steps

    @ViewBuilder
    private var handOver: some View {
        Section {
            HStack(spacing: Space.s2) {
                ForEach(1...3, id: \.self) { n in
                    Capsule().fill(step >= n ? BrandColor.meadow : BrandColor.line).frame(height: 6)
                }
            }
            .accessibilityElement()
            .accessibilityLabel(Text("handover.stepOf \(step)"))
            .sitePlain()
            if model.mode == .till && step == 1 {
                SiteSelect(label: "handover.whoLeaves", placeholder: "handover.choose", value: $model.outgoingWorker,
                           options: model.workers.map { ($0.id, $0.name) }, none: "handover.choose")
                .onChange(of: model.outgoingWorker) { _, _ in Task { await model.loadPrefill() } }
            }
        }
        if let p = model.prefill {
            switch step {
            case 1: stepCounts(p)
            case 2: stepCash(p)
            default: stepConfirm(p)
            }
        } else if model.problem == nil, model.mode == .station || model.outgoingWorker != nil {
            ProgressView().frame(maxWidth: .infinity, minHeight: 120)
        }
    }

    @ViewBuilder
    private func stepCounts(_ p: HandoverPrefillOut) -> some View {
        Section {
            if p.lines.isEmpty {
                Text("handover.noStock").foregroundStyle(BrandColor.inkMuted)
            }
            ForEach(p.lines) { line in
                HandoverCountRow(
                    name: line.name(locale: AppLocale.current.rawValue), base: max(line.expected, 0),
                    value: Binding(get: { HandoverMath.outgoing(line, model.counts) },
                                   set: { model.counts[line.productId] = max(0, $0) }))
                .siteBox()
            }
        } header: {
            Text("handover.step1")
        } footer: {
            Text("handover.step1Hint")
        }
        Section {
            Button("handover.next") { step = 2 }.buttonStyle(.brandPrimary).sitePlain()
        }
    }

    @ViewBuilder
    private func stepCash(_ p: HandoverPrefillOut) -> some View {
        Section {
            SiteField(label: "handover.cash", text: $model.cashText, decimal: true)
            if let cash = model.cashAgorot, cash != p.cashExpectedAgorot {
                Text("handover.cashGap \(fmt.signedMoney(cash - p.cashExpectedAgorot))").font(.footnote).foregroundStyle(BrandColor.inkMuted)
            }
        } header: {
            Text("handover.step2")
        } footer: {
            Text("handover.cashHint \(fmt.money(p.cashExpectedAgorot))")
        }
        Section {
            HStack {
                Button("handover.back") { step = 1 }.buttonStyle(.brandSecondary)
                Spacer()
                Button("handover.next") { step = 3 }.buttonStyle(.brandPrimary).disabled(model.cashAgorot == nil)
            }
            .sitePlain()
        }
    }

    @ViewBuilder
    private func stepConfirm(_ p: HandoverPrefillOut) -> some View {
        Section {
            HStack(alignment: .top, spacing: Space.s2) {
                fact("handover.leaving", p.workerName)
                fact("handover.cashShort", fmt.money(model.cashAgorot ?? 0))
            }
            .fixedSize(horizontal: false, vertical: true)
            if model.shortTotal > 0 {
                ToneBadge(text: Text("handover.shortTotal \(model.shortTotal)"), tone: .warning)
            }
                SiteSelect(label: "handover.toWho", placeholder: "handover.anyone", value: $model.toWorker,
                           options: model.workers.filter { $0.id != p.workerId }.map { ($0.id, $0.name) }, none: "handover.anyone")
                VStack(alignment: .leading, spacing: Space.s1) {
                    Text("handover.note").font(.sansSemibold(14, relativeTo: .footnote)).foregroundStyle(BrandColor.ink)
                        .accessibilityHidden(true)
                    TextField(text: $model.note, axis: .vertical) { Text("handover.note") }.lineLimit(2...3).fieldStyle()
                }
            if model.mode == .till {
                pinField("handover.pinOf \(p.workerName)", $model.pin)
            } else {
                Text("handover.confirmBySession").font(.footnote).foregroundStyle(BrandColor.inkMuted)
            }
        } header: {
            Text("handover.step3")
        }
        Section {
            HStack {
                Button("handover.back") { step = 2 }.buttonStyle(.brandSecondary)
                Spacer()
                Button {
                    Task {
                        if await model.start() { step = 1 }
                    }
                } label: {
                    Label("handover.confirmOut", icon: "arrow.left.arrow.right")
                }
                .buttonStyle(.brandPrimary)
                .disabled(model.mode == .till && model.pin.count < 4)
            }
            .sitePlain()
        }
    }

    /// `.ho-sum`: what passes on, in a sunken box.
    private func fact(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
            Text(verbatim: value).font(.display(18, relativeTo: .headline)).monospacedDigit().foregroundStyle(BrandColor.ink)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(BrandColor.surfaceSunken, in: .rect(cornerRadius: Radius.md))
        .accessibilityElement(children: .combine)
    }

    private func pinField(_ label: LocalizedStringKey, _ text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            Text(label).font(.sansSemibold(14, relativeTo: .footnote)).foregroundStyle(BrandColor.ink)
                .accessibilityHidden(true)
            SecureField(text: text) { Text(label) }
                .keyboardType(.numberPad).ltrInput(.leading).textContentType(.oneTimeCode).fieldStyle()
        }
    }
}

/// `.ho-line`: one product's count between − and +, and the gap against what it's compared with.
struct HandoverCountRow: View {
    let name: String
    let base: Int
    @Binding var value: Int

    var body: some View {
        let gap = base - value
        HStack(spacing: Space.s2) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: name).font(.sansSemibold(16)).foregroundStyle(BrandColor.ink)
                Group {
                    if gap > 0 {
                        Text("handover.expectedShort \(base) \(gap)").foregroundStyle(BrandColor.danger)
                    } else if gap < 0 {
                        Text("handover.expectedOver \(base) \(-gap)").foregroundStyle(BrandColor.info)
                    } else {
                        Text("handover.expectedN \(base)").foregroundStyle(BrandColor.inkMuted)
                    }
                }
                .font(.sans(13, relativeTo: .footnote)).monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: Space.s1) {
                SiteStepButton(icon: "minus", label: "restock.less") { value = max(0, value - 1) }.disabled(value <= 0)
                TextField(value: Binding(get: { value }, set: { value = min(max(0, $0), 10_000) }), format: .number.grouping(.never)) {
                    Text(verbatim: name)
                }
                .keyboardType(.numberPad)
                .multilineTextAlignment(.center)
                .font(.sansSemibold(18)).monospacedDigit().foregroundStyle(BrandColor.ink)
                .frame(width: 60, height: 48)
                .background(BrandColor.surface, in: .rect(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(BrandColor.lineStrong, lineWidth: 1))
                SiteStepButton(icon: "plus", label: "restock.more") { value = min(10_000, value + 1) }.disabled(value >= 10_000)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: name))
    }
}

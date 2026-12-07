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
        Form {
            Section {
                Text("handover.subtitle").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
            }
            if let problem = model.problem {
                ProblemBanner(error: problem).listRowBackground(Color.clear)
            }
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
        .navigationTitle(Text("handover.title"))
        .navigationBarTitleDisplayMode(.inline)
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
                Label("handover.started", systemImage: "clock").foregroundStyle(BrandColor.success)
            case .startQueued, .acceptQueued:
                Label("handover.queued", systemImage: "icloud.and.arrow.up").foregroundStyle(BrandColor.warning)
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
                Label("handover.cancelled", systemImage: "arrow.uturn.backward").foregroundStyle(BrandColor.inkMuted)
            }
            Button("handover.done") {
                if case .cancelled = outcome {
                    model.clearOutcome()
                    step = 1
                } else {
                    dismiss()
                }
            }
            .buttonStyle(.glassProminent)
        }
    }

    // MARK: waiting for the next worker

    private func waiting(_ h: HandoverOut) -> some View {
        Section {
            Label("handover.waiting \(h.toName ?? String(localized: "handover.nextWorker"))", systemImage: "clock")
                .font(.headline)
            Text("handover.waitingBody \(h.countedUnits) \(fmt.money(h.cashCountedAgorot))")
                .font(.subheadline)
                .foregroundStyle(BrandColor.inkMuted)
            Button("handover.cancel", role: .destructive) {
                if model.mode == .till {
                    askCancelPin = h
                } else {
                    Task { await model.cancel(h) }
                }
            }
        }
    }

    // MARK: the incoming worker

    @ViewBuilder
    private func accept(_ h: HandoverOut) -> some View {
        let differs = model.differs(h)
        Section {
            HStack {
                Label("handover.incoming \(h.fromName)", systemImage: "person.crop.circle")
                    .font(.headline)
                Spacer()
                Text(fmt.clock(h.startedAt)).font(.caption).foregroundStyle(BrandColor.inkMuted)
            }
            Text("handover.checkCounts").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
        }
        Section {
            ForEach(h.lines) { line in
                HandoverCountRow(
                    name: line.name(locale: AppLocale.current.rawValue), base: line.counted,
                    value: Binding(get: { HandoverMath.incoming(line, model.incomingCounts) },
                                   set: { model.incomingCounts[line.productId] = max(0, $0) }))
            }
        }
        Section {
            TextField("handover.cashReceived", text: Binding(
                get: { model.incomingCashText.isEmpty ? HandoverMath.cashInput(h.cashCountedAgorot) : model.incomingCashText },
                set: { model.incomingCashText = $0 }))
                .keyboardType(.decimalPad)
                .environment(\.layoutDirection, .leftToRight)
        } footer: {
            Text("handover.cashCountedBy \(h.fromName) \(fmt.money(h.cashCountedAgorot))")
        }
        if differs {
            Section {
                TextField("handover.disputeNote", text: $model.incomingNote, axis: .vertical).lineLimit(2...4)
            } footer: {
                Text("handover.disputeHint")
            }
        }
        Section {
            if model.acceptNeedsPin(h) {
                Picker("handover.whoTakes", selection: $model.incomingWorker) {
                    Text("handover.choose").tag(UUID?.none)
                    ForEach(model.workers.filter { $0.id != h.fromWorkerId }) { w in
                        Text(w.name).tag(UUID?.some(w.id))
                    }
                }
                SecureField("handover.pin", text: $model.incomingPin)
                    .keyboardType(.numberPad)
                    .textContentType(.oneTimeCode)
            } else {
                Text("handover.confirmBySession").font(.footnote).foregroundStyle(BrandColor.inkMuted)
            }
            Button {
                Task { await acceptTapped(h) }
            } label: {
                Label(differs ? LocalizedStringKey("handover.acceptDisputed") : LocalizedStringKey("handover.accept"),
                      systemImage: differs ? "exclamationmark.bubble" : "banknote")
                    .frame(maxWidth: .infinity, minHeight: 56)
            }
            .buttonStyle(.glassProminent)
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
                    Capsule().fill(step >= n ? BrandColor.meadow : BrandColor.line).frame(height: 4)
                }
            }
            .accessibilityElement()
            .accessibilityLabel(Text("handover.stepOf \(step)"))
            if model.mode == .till && step == 1 {
                Picker("handover.whoLeaves", selection: $model.outgoingWorker) {
                    Text("handover.choose").tag(UUID?.none)
                    ForEach(model.workers) { w in Text(w.name).tag(UUID?.some(w.id)) }
                }
                .onChange(of: model.outgoingWorker) { _, _ in Task { await model.loadPrefill() } }
            }
        }
        if let p = model.prefill {
            switch step {
            case 1: stepCounts(p)
            case 2: stepCash(p)
            default: stepConfirm(p)
            }
        } else if model.mode == .station || model.outgoingWorker != nil {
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
            }
        } header: {
            Text("handover.step1")
        } footer: {
            Text("handover.step1Hint")
        }
        Section {
            // The step's one main button, in the same place on every step.
            Button { step = 2 } label: { Text("handover.next").primaryActionLabel() }
                .buttonStyle(.glassProminent)
        }
    }

    @ViewBuilder
    private func stepCash(_ p: HandoverPrefillOut) -> some View {
        Section {
            TextField("handover.cash", text: $model.cashText)
                .keyboardType(.decimalPad)
                .environment(\.layoutDirection, .leftToRight)
            if let cash = model.cashAgorot, cash != p.cashExpectedAgorot {
                Text("handover.cashGap \(fmt.signedMoney(cash - p.cashExpectedAgorot))").font(.footnote).foregroundStyle(BrandColor.inkMuted)
            }
        } header: {
            Text("handover.step2")
        } footer: {
            Text("handover.cashHint \(fmt.money(p.cashExpectedAgorot))")
        }
        Section {
            Button { step = 3 } label: { Text("handover.next").primaryActionLabel() }
                .buttonStyle(.glassProminent)
                .disabled(model.cashAgorot == nil)
            Button { step = 1 } label: { Text("handover.back").secondaryActionLabel() }
                .buttonStyle(.glass)
        }
    }

    @ViewBuilder
    private func stepConfirm(_ p: HandoverPrefillOut) -> some View {
        Section {
            LabeledContent("handover.leaving") { Text(p.workerName) }
            LabeledContent("handover.cashShort") { Text(fmt.money(model.cashAgorot ?? 0)).monospacedDigit() }
            if model.shortTotal > 0 {
                ToneBadge(text: Text("handover.shortTotal \(model.shortTotal)"), tone: .warning)
            }
            Picker("handover.toWho", selection: $model.toWorker) {
                Text("handover.anyone").tag(UUID?.none)
                ForEach(model.workers.filter { $0.id != p.workerId }) { w in Text(w.name).tag(UUID?.some(w.id)) }
            }
            TextField("handover.note", text: $model.note, axis: .vertical).lineLimit(1...3)
            if model.mode == .till {
                SecureField("handover.pinOf \(p.workerName)", text: $model.pin)
                    .keyboardType(.numberPad)
                    .textContentType(.oneTimeCode)
            } else {
                Text("handover.confirmBySession").font(.footnote).foregroundStyle(BrandColor.inkMuted)
            }
        } header: {
            Text("handover.step3")
        }
        Section {
            Button {
                Task {
                    if await model.start() { step = 1 }
                }
            } label: {
                Label("handover.confirmOut", systemImage: "arrow.left.arrow.right").primaryActionLabel()
            }
            .buttonStyle(.glassProminent)
            .disabled(model.mode == .till && model.pin.count < 4)
            Button { step = 2 } label: { Text("handover.back").secondaryActionLabel() }
                .buttonStyle(.glass)
        }
    }
}

/// One product's count with − / + and the gap against what it's compared with.
struct HandoverCountRow: View {
    let name: String
    let base: Int
    @Binding var value: Int

    var body: some View {
        let gap = base - value
        Stepper(value: $value, in: 0...10_000) {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(name).font(.body.weight(.semibold))
                    Spacer()
                    Text(String(value)).font(.title3.weight(.bold)).monospacedDigit()
                }
                Group {
                    if gap > 0 {
                        Text("handover.expectedShort \(base) \(gap)").foregroundStyle(BrandColor.danger)
                    } else if gap < 0 {
                        Text("handover.expectedOver \(base) \(-gap)").foregroundStyle(BrandColor.warning)
                    } else {
                        Text("handover.expectedN \(base)").foregroundStyle(BrandColor.inkMuted)
                    }
                }
                .font(.caption)
            }
        }
    }
}

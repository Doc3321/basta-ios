import EponaKit
import SwiftUI

/// "העברות בין דוכנים" (the web's `/ops/transfers`, where the transfer-suggestion push and bell
/// row open): the suggestions as transfer alert cards ("בוצע", or "פתח" for the full sheet with
/// "אשר העברה" / "התעלם"), the transfers on
/// their way with "אישור שהגיע" (the owner or a manager confirms the stock arrived; it moves at
/// once, like the receiving stand's employee tapping "הגיע – קיבלתי") and "ביטול", and the ones
/// that arrived today.
struct StandTransfersView: View {
    @Environment(AppModel.self) private var app
    @Bindable var model: ControlCenterModel
    @State private var open: StandTransferSuggestionOut?
    /// Suggestions marked done here, kept on screen with their result until closed.
    @State private var kept: [StandTransferSuggestionOut] = []

    private var locale: String { AppLocale.current.rawValue }
    private var canAct: Bool { app.session.capabilities.supply }

    var body: some View {
        List {
            if let problem = model.problem {
                ProblemBanner(error: problem).listRowBackground(Color.clear)
            }
            if let notice = model.notice {
                NoticeBanner(text: ControlCopy.notice(notice))
                    .listRowBackground(Color.clear)
                    .task(id: notice) {
                        try? await Task.sleep(for: .seconds(4))
                        model.notice = nil
                    }
            }
            if canAct {
                // "העברת זרים": move bunches between stands now (both stands update at once).
                NavigationLink(value: ControlRoute.manualTransfer(from: nil, to: nil)) {
                    Label("control.manual.open", systemImage: "arrow.left.arrow.right")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                }
                .listRowBackground(BrandColor.meadowSoft)
            }
            Section {
                let suggestions = model.control?.suggestions ?? []
                // Cards being marked done stay (with their result) after the reload drops them.
                let shown = suggestions + kept.filter { k in !suggestions.contains { $0.id == k.id } }
                if model.control == nil {
                    ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
                } else if shown.isEmpty {
                    Text("control.standTransfers.noSuggestions").foregroundStyle(BrandColor.inkMuted)
                }
                ForEach(shown) { s in
                    // The transfer alert card: "בוצע" right here, "פתח" for the full sheet
                    // (quantities, send for the receiving stand to confirm, ignore).
                    TransferAlertCard(
                        suggestion: s, model: model, canAct: canAct,
                        onOpen: { open = s },
                        onSend: { if !kept.contains(s) { kept.append(s) } },
                        onDone: { Task { await model.loadTransfers() } },
                        onClose: kept.contains(s) ? { kept.removeAll { $0 == s } } : nil)
                    .listRowInsets(EdgeInsets(top: Space.s2, leading: 0, bottom: Space.s2, trailing: 0))
                    .listRowBackground(Color.clear)
                }
            } header: {
                ChipSectionHeader(title: "control.standTransfers.suggested", symbol: "lightbulb",
                                  color: AccentHue.lilac.color)
            }
            Section {
                let pending = model.pendingTransfers
                if pending.isEmpty {
                    Text("control.standTransfers.noneWaiting").foregroundStyle(BrandColor.inkMuted)
                }
                ForEach(pending) { t in
                    OnTheWayTransferCard(transfer: t, canAct: canAct, busy: model.busy) {
                        Task { await model.complete(t) }
                    } cancel: {
                        Task { await model.cancel(t) }
                    }
                    .listRowInsets(EdgeInsets(top: Space.s1, leading: 0, bottom: Space.s1, trailing: 0))
                    .listRowBackground(Color.clear)
                }
            } header: {
                ChipSectionHeader(title: "control.standTransfers.onTheWay", symbol: "shippingbox",
                                  color: AccentHue.lilac.color)
            } footer: {
                Text("control.standTransfers.arrivedHint")
            }
            Section {
                let done = model.arrivedTransfers
                if done.isEmpty {
                    Text("control.standTransfers.noneDone").foregroundStyle(BrandColor.inkMuted)
                }
                ForEach(done) { t in
                    ArrivedTransferRow(transfer: t, canUndo: canAct && t.batch != nil && t.status == .accepted,
                                       busy: model.busy) {
                        Task { await model.undoManual(t) }
                    }
                }
                // "היסטוריית העברות": every transfer of today, undo one tapped by mistake.
                NavigationLink(value: ControlRoute.transferHistory) {
                    Label("control.transferHistory.open", systemImage: "clock.arrow.circlepath")
                        .frame(minHeight: 44)
                }
            } header: {
                Text("control.standTransfers.doneToday")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Backdrop())
        .navigationTitle(Text("control.transfersTitle"))
        .refreshable {
            await model.load()
            await model.loadTransfers()
        }
        .task {
            // Polled like the web page (every 20 s) while the screen is open.
            while !Task.isCancelled {
                await model.load()
                await model.loadTransfers()
                try? await Task.sleep(for: .seconds(20))
            }
        }
        .onChange(of: model.notice) { _, _ in Task { await model.loadTransfers() } }
        .sheet(item: $open) { s in TransferSuggestionSheet(model: model, suggestion: s) }
    }
}

/// A transfer on its way: what moves from where to where, when it was approved, and for
/// `supply:manage` "אישור שהגיע" and "ביטול".
struct OnTheWayTransferCard: View {
    @Environment(\.fmt) private var fmt
    let transfer: StandTransferOut
    let canAct: Bool
    let busy: Bool
    let complete: () -> Void
    let cancel: () -> Void

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        Card {
            HStack(alignment: .top, spacing: Space.s3) {
                ProductThumb(name: transfer.product(locale: locale), path: transfer.photoUrl, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text("control.pendingLine \(transfer.quantity) \(transfer.product(locale: locale)) \(Place.name(.from, transfer.fromName, locale: locale)) \(Place.name(.to, transfer.toName, locale: locale))")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(BrandColor.ink)
                    Text("control.standTransfers.since \(fmt.clock(transfer.createdAt))")
                        .font(.caption)
                        .foregroundStyle(BrandColor.inkMuted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if canAct {
                HStack(spacing: Space.s2) {
                    Button(action: complete) {
                        Label("control.standTransfers.arrived", systemImage: "checkmark.circle")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.glassProminent)
                    Button(role: .destructive, action: cancel) {
                        Text("control.transfer.cancel").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.glass)
                }
                .disabled(busy)
            }
        }
    }
}

/// "הגיעו היום": one accepted transfer and when it arrived; a manual one is tagged and, while
/// nothing of it sold, can be undone ("ביטול ההעברה").
struct ArrivedTransferRow: View {
    @Environment(\.fmt) private var fmt
    let transfer: StandTransferOut
    var canUndo = false
    var busy = false
    var undo: () -> Void = {}

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        HStack(spacing: Space.s3) {
            ProductThumb(name: transfer.product(locale: locale), path: transfer.photoUrl, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text("control.pendingLine \(transfer.quantity) \(transfer.product(locale: locale)) \(Place.name(.from, transfer.fromName, locale: locale)) \(Place.name(.to, transfer.toName, locale: locale))")
                    .font(.subheadline)
                    .foregroundStyle(transfer.status == .undone ? BrandColor.inkMuted : BrandColor.ink)
                    .strikethrough(transfer.status == .undone)
                if transfer.source == "manual" {
                    ToneBadge(text: Text(transfer.status == .undone ? "control.manual.undoneTag" : "control.manual.manualTag"),
                              tone: .neutral)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if canUndo {
                Button(action: undo) {
                    Label("control.manual.undoRow", systemImage: "arrow.uturn.backward")
                        .labelStyle(.iconOnly)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.glass)
                .disabled(busy)
            }
            if let at = transfer.decidedAt {
                Text(verbatim: fmt.clock(at))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(BrandColor.inkMuted)
            }
        }
        .frame(minHeight: 44)
    }
}

/// One product of a bundled transfer: its photo and name, − qty + (1 to what the sender can
/// spare), and each stand's ETA before → after (the server's, for its suggested quantity).
struct TransferLineRow: View {
    let line: TransferLineOut
    let to: String
    let from: String
    @Binding var quantity: Int

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            HStack(spacing: Space.s3) {
                ProductThumb(name: line.name(locale: locale), path: line.photoUrl, size: 44)
                Stepper(value: $quantity, in: 1...max(1, line.maxQuantity)) {
                    LabeledContent {
                        Text(String(quantity)).monospacedDigit().bold()
                    } label: {
                        Text(line.name(locale: locale)).font(.body.weight(.semibold))
                    }
                }
            }
            if quantity == line.quantity {
                (Text("control.transfer.receiverNow \(to)") + Text(verbatim: " ") + eta(line.receiverEtaMin)
                    + Text(verbatim: " → ") + eta(line.receiverEtaAfterMin))
                    .font(.caption)
                    .foregroundStyle(BrandColor.inkMuted)
                (Text("control.transfer.sourceAfter \(from)") + Text(verbatim: " ") + eta(line.sourceEtaAfterMin))
                    .font(.caption)
                    .foregroundStyle(BrandColor.inkMuted)
            }
            Text("control.transfer.maxHint \(line.maxQuantity)")
                .font(.caption2)
                .foregroundStyle(BrandColor.inkMuted)
        }
    }

    private func eta(_ minutes: Int?) -> Text {
        guard let minutes, minutes > 0 else { return Text("control.transfer.lasts") }
        switch RunsOut.of(minutes: minutes) {
        case .minutes(let m): return Text("control.pace.minutes \(m)")
        case .hours(let h): return Text("control.pace.hours \(h)")
        }
    }
}

/// "המלצת חיזוק": the sentence, how many (the server's number, adjustable within what the
/// sending stand has), "אשר העברה" or "התעלם".
struct TransferSuggestionSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let model: ControlCenterModel
    let suggestion: StandTransferSuggestionOut
    @State private var quantity = 0
    @State private var clientUUID = ClientUUID.make("stx")
    /// Per product of a bundled suggestion: how many, and its client uuid (kept for retries).
    @State private var quantities: [UUID: Int] = [:]
    @State private var lineUUIDs: [UUID: String] = [:]

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(alignment: .top, spacing: Space.s3) {
                        ProductThumb(name: suggestion.product(locale: locale), path: suggestion.photoUrl, size: 72)
                        VStack(alignment: .leading, spacing: Space.s1) {
                            SmartTransferTags(suggestion: suggestion)
                            Text(suggestion.sentence(locale: locale))
                                .font(.body)
                                .foregroundStyle(BrandColor.ink)
                        }
                    }
                    if let sold = suggestion.sourceSold, let left = suggestion.sourceLeft {
                        Label {
                            Text("control.transfer.source \(suggestion.fromName) \(sold) \(left)")
                        } icon: {
                            Image(systemName: "storefront")
                        }
                        .font(.footnote)
                        .foregroundStyle(BrandColor.inkMuted)
                    }
                    if let km = suggestion.km {
                        Label {
                            Text("control.transfer.km \(Bidi.ltr(NumberText.decimal(km, maxFraction: 1)))")
                        } icon: {
                            Image(systemName: "car")
                        }
                        .font(.footnote)
                        .foregroundStyle(BrandColor.inkMuted)
                    }
                }
                if let lines = suggestion.lines, !lines.isEmpty {
                    Section {
                        ForEach(lines) { l in
                            TransferLineRow(
                                line: l, to: suggestion.toName, from: suggestion.fromName,
                                quantity: Binding(
                                    get: { quantities[l.productId] ?? l.quantity },
                                    set: { quantities[l.productId] = TransferQuantity.clamp($0, max: l.maxQuantity) }))
                        }
                    } header: {
                        Text("control.transfer.lines")
                    } footer: {
                        Text("control.transfer.how \(Place.name(.from, suggestion.fromName, locale: locale)) \(Place.name(.to, suggestion.toName, locale: locale))")
                    }
                } else {
                    Section {
                        Stepper(value: $quantity, in: 1...max(1, suggestion.fromLeft)) {
                            LabeledContent("control.transfer.quantity") {
                                Text(String(quantity)).monospacedDigit().bold()
                            }
                        }
                    } footer: {
                        Text("control.transfer.how \(Place.name(.from, suggestion.fromName, locale: locale)) \(Place.name(.to, suggestion.toName, locale: locale))")
                    }
                }
                if let problem = model.problem {
                    Section { ProblemBanner(error: problem) }
                }
                if app.session.capabilities.supply {
                    Section {
                        // "בוצע – כבר הועבר": the stock already moved, both stands update at once.
                        Button {
                            Task { await approve(done: true) }
                        } label: {
                            Label("control.transfer.done", systemImage: "checkmark.circle")
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.glassProminent)
                        .disabled(model.busy)
                        .listRowBackground(Color.clear)
                        Button {
                            Task { await approve(done: false) }
                        } label: {
                            Label("control.transfer.confirm", systemImage: "arrow.left.arrow.right")
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.glass)
                        .disabled(model.busy)
                        .listRowBackground(Color.clear)
                        Button {
                            Task {
                                if await model.ignore(suggestion) { dismiss() }
                            }
                        } label: {
                            Text("control.transfer.ignore").frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.glass)
                        .disabled(model.busy)
                        .listRowBackground(Color.clear)
                    } footer: {
                        Text("control.transfer.doneHint")
                    }
                }
            }
            .navigationTitle(Text("control.transfer.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("action.close", systemImage: "xmark") { dismiss() } }
            }
            .onAppear {
                if quantity == 0 { quantity = max(1, suggestion.quantity) }
                for l in suggestion.lines ?? [] where lineUUIDs[l.productId] == nil {
                    lineUUIDs[l.productId] = ClientUUID.make("stx")
                    quantities[l.productId] = l.quantity
                }
                model.problem = nil
            }
        }
        .presentationDetents([.medium, .large])
    }

    /// "אשר העברה" (`done` false: the receiving stand confirms on arrival) or "בוצע" (`done`).
    private func approve(done: Bool) async {
        if await model.approve(
            suggestion, quantity: quantity, clientUUID: clientUUID,
            quantities: quantities, clientUUIDs: lineUUIDs, done: done) {
            app.rating.goodMoment(.transferApproved)
            dismiss()
        } else if done {
            lineUUIDs.merge(model.renewedUUIDs) { _, new in new }
            if (suggestion.lines ?? []).isEmpty, let new = model.renewedUUIDs[suggestion.productId] { clientUUID = new }
        }
    }
}

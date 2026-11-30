import EponaKit
import SwiftUI

/// "ניהול מלאי" for one stand, from מלאי, the stands list or a stand's page: its own model,
/// kept for the screen's life.
struct StandSupplyScreen: View {
    @Environment(AppModel.self) private var app
    let branchID: UUID

    var body: some View {
        StandSupplyHost(api: app.api, branchID: branchID)
    }
}

private struct StandSupplyHost: View {
    @State private var model: StandSupplyModel
    /// Sends a transfer suggestion's "אשר העברה" (`TransferSuggestionSheet`).
    @State private var control: ControlCenterModel

    init(api: APIClient, branchID: UUID) {
        _model = State(initialValue: StandSupplyModel(api: api, branchID: branchID))
        _control = State(initialValue: ControlCenterModel(api: api))
    }

    var body: some View { StandSupplyView(model: model, control: control) }
}

/// ניהול מלאי לדוכן (the web's `StandSupply.tsx`): the stand's numbers, every product (left of
/// supplied, status, when it runs out, the day's parts, "+"), who holds what, transfer
/// suggestions, transfers in and out, open supply requests and today's movements. Actions go
/// through the existing endpoints: "+ הוסף מלאי" (`AddStockSheet`), the day opening, a transfer
/// to another stand, waste / a return on a worker's station, approving requests.
struct StandSupplyView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Bindable var model: StandSupplyModel
    let control: ControlCenterModel
    @State private var sheet: SupplySheet?
    @State private var openDay: OpenDayTarget?
    @State private var partial: SupplyRequestOut?
    @State private var partialQuantity = 1

    private var locale: String { AppLocale.current.rawValue }

    struct OpenDayTarget: Hashable, Identifiable {
        let worker: UUID?
        var id: String { worker?.uuidString ?? "stand" }
    }

    enum SupplySheet: Identifiable {
        case pick
        case add(StandSupplyWorkerOut)
        case adjust(StockAdjustKind, UUID?)
        case move(UUID?)
        case suggestion(StandTransferSuggestionOut)
        case correct(StandSupplyStationOut)
        /// "שיוך עובד": the business's other active workers.
        case assignWorker

        var id: String {
            switch self {
            case .pick: "pick"
            case .add(let w): "add:\(w.workerId)"
            case .adjust(let k, let p): "adjust:\(k.rawValue):\(p?.uuidString ?? "")"
            case .move(let p): "move:\(p?.uuidString ?? "")"
            case .suggestion(let s): "sug:\(s.productId):\(s.fromBranchId):\(s.toBranchId)"
            case .correct(let s): "fix:\(s.stationId)"
            case .assignWorker: "assign"
            }
        }
    }

    var body: some View {
        List {
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }
                    .listRowBackground(Color.clear)
            }
            if let notice = model.notice {
                NoticeBanner(text: Self.notice(notice))
                    .listRowBackground(Color.clear)
            }
            if let d = model.supply {
                let unit = d.thresholds.unit(locale: locale)
                header(d, unit: unit)
                if d.canManage && d.isToday { actions(d) }
                products(d, unit: unit)
                holders(d, unit: unit)
                if app.session.capabilities.manageOps { standWorkers() }
                if !d.suggestions.isEmpty { suggestions(d) }
                transfers(d)
                requests(d)
                movements(d)
            } else if model.problem == nil {
                ProgressView().frame(maxWidth: .infinity, minHeight: 240)
                    .listRowBackground(Color.clear)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Backdrop())
        .navigationTitle(Text(model.supply?.name ?? String(localized: "control.standSupply.title")))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.load() }
        .task { await model.live() }
        .task {
            if app.session.capabilities.manageOps { await model.loadWorkers() }
        }
        .task(id: model.notice) {
            guard model.notice != nil else { return }
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { model.notice = nil }
        }
        .navigationDestination(item: $openDay) { t in
            OpenDayScreen(model: StockIssueModel(api: app.api, worker: t.worker, branch: model.branchID))
        }
        .sheet(item: $sheet, onDismiss: { Task { await model.load() } }) { s in
            switch s {
            case .pick:
                PickWorkerSheet(model: model) { picked in
                    sheet = nil
                    if picked.hasStation {
                        Task {
                            try? await Task.sleep(for: .milliseconds(350))
                            sheet = .add(picked)
                        }
                    } else {
                        openDay = OpenDayTarget(worker: picked.workerId)
                    }
                }
            case .add(let w):
                AddStockSheet(model: StockIssueModel(api: app.api, addingFor: w.workerId, branch: model.branchID)) {
                    Task { await model.load() }
                }
            case .adjust(let kind, let product):
                StockAdjustSheet(model: model, kind: kind, product: product)
            case .move(let product):
                StandMoveSheet(model: model, product: product)
            case .suggestion(let s):
                TransferSuggestionSheet(model: control, suggestion: s)
            case .correct(let s):
                CorrectStockSheet(model: model, station: s)
            case .assignWorker:
                AssignWorkerSheet(model: model)
            }
        }
        .sheet(item: $partial) { r in
            NavigationStack {
                Form {
                    Stepper(value: $partialQuantity, in: 1...max(1, r.quantity - 1)) {
                        LabeledContent("ops.partialOf \(r.quantity)") {
                            Text(String(partialQuantity)).monospacedDigit().bold()
                        }
                    }
                }
                .navigationTitle(Text("ops.partial"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("action.close", systemImage: "xmark") { partial = nil }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("ops.approve", systemImage: "checkmark") {
                            Task { if await model.decide(r, quantity: partialQuantity) { partial = nil } }
                        }
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }

    static func notice(_ n: StandSupplyModel.Notice) -> LocalizedStringResource {
        switch n {
        case .wasteSaved: "control.standSupply.notice.wasteSaved"
        case .returnedSaved: "control.standSupply.notice.returnedSaved"
        case .transferSent: "control.standSupply.notice.transferSent"
        case .transferCancelled: "control.standSupply.notice.transferCancelled"
        case .decided: "control.standSupply.notice.decided"
        case .transferArrived(let to): "control.standSupply.notice.transferArrived \(to)"
        case .corrected(let name): "control.standSupply.notice.corrected \(name)"
        case .workerAdded(let name): "control.standWorkers.added \(name)"
        case .workerRemoved(let name): "control.standWorkers.removed \(name)"
        }
    }

    // MARK: header

    @ViewBuilder
    private func header(_ d: StandSupplyOut, unit: String) -> some View {
        Section {
            VStack(alignment: .leading, spacing: Space.s2) {
                HStack(spacing: Space.s2) {
                    StatusLabel(status: d.status)
                    if d.isToday {
                        ToneBadge(text: Text(d.openNow ? LocalizedStringKey("control.standSupply.openNow")
                                                        : LocalizedStringKey("control.standSupply.closedNow")),
                                  tone: d.openNow ? .success : .neutral)
                    } else {
                        ToneBadge(text: Text(verbatim: fmt.longDay(d.day)), tone: .neutral)
                    }
                    Spacer(minLength: Space.s2)
                    StockFraction(left: d.left, supplied: d.supplied, unit: unit)
                        .font(.headline)
                }
                if d.closed {
                    Label("control.standSupply.dayClosed", systemImage: "clock")
                        .font(.footnote)
                        .foregroundStyle(BrandColor.inkMuted)
                }
                Grid(horizontalSpacing: Space.s2, verticalSpacing: Space.s2) {
                    GridRow {
                        TillCell(title: "control.standSupply.expected", value: fmt.money(ControlMoney.whole(d.expectedAgorot)))
                        TillCell(title: "control.standSupply.actual", value: fmt.money(ControlMoney.whole(d.actualAgorot)))
                    }
                    GridRow {
                        TillCell(title: "control.standSupply.remaining",
                                 value: fmt.money(ControlMoney.whole(d.remainingValueAgorot)))
                        TillCell(title: "control.standSupply.left", value: Bidi.ltr(String(d.left)))
                    }
                }
                Text("control.standSupply.totals \(d.allocated) \(unit) \(d.sold) \(d.waste) \(d.returned)")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(BrandColor.inkMuted)
                if d.heldAgorot > 0 {
                    Text("control.standSupply.held \(fmt.money(ControlMoney.whole(d.heldAgorot)))")
                        .font(.footnote)
                        .foregroundStyle(BrandColor.inkMuted)
                }
            }
            .padding(.vertical, Space.s1)
        }
    }

    // MARK: actions

    @ViewBuilder
    private func actions(_ d: StandSupplyOut) -> some View {
        Section {
            Button {
                if d.workers.count == 1, let w = d.workers.first, w.hasStation {
                    sheet = .add(w)
                } else {
                    sheet = .pick
                }
            } label: {
                StockActionRow(title: "control.standSupply.addStock", detail: "control.standSupply.addDetail",
                               symbol: "plus.square.on.square", color: AccentHue.teal.color)
            }
            .buttonStyle(.plain)
            Button { openDay = OpenDayTarget(worker: nil) } label: {
                StockActionRow(title: "control.openDay", detail: "control.standSupply.openDayDetail",
                               symbol: "sunrise", color: AccentHue.meadow.color)
            }
            .buttonStyle(.plain)
            NavigationLink(value: ControlRoute.manualTransfer(from: d.branchId, to: nil)) {
                StockActionRow(title: "control.manual.openNow", detail: "control.manual.openDetail",
                               symbol: "arrow.triangle.swap", color: AccentHue.meadow.color)
            }
            .buttonStyle(.plain)
            Button { sheet = .move(nil) } label: {
                StockActionRow(title: "control.standSupply.move", detail: "control.standSupply.moveDetail",
                               symbol: "arrow.left.arrow.right", color: AccentHue.sky.color)
            }
            .buttonStyle(.plain)
            Button { sheet = .adjust(.waste, nil) } label: {
                StockActionRow(title: "control.standSupply.waste", detail: "control.standSupply.wasteDetail",
                               symbol: "trash", color: AccentHue.plum.color)
            }
            .buttonStyle(.plain)
            Button { sheet = .adjust(.returned, nil) } label: {
                StockActionRow(title: "control.standSupply.returned", detail: "control.standSupply.returnedDetail",
                               symbol: "arrow.uturn.backward", color: AccentHue.sky.color)
            }
            .buttonStyle(.plain)
        } header: {
            ChipSectionHeader(title: "control.stock.actions", symbol: "bolt", color: AccentHue.meadow.color)
        }
    }

    // MARK: products

    @ViewBuilder
    private func products(_ d: StandSupplyOut, unit: String) -> some View {
        Section {
            if d.products.isEmpty {
                Text("control.standSupply.productsEmpty").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
            }
            ForEach(d.products) { p in
                HStack(spacing: Space.s3) {
                    ProductThumb(name: p.name(locale: locale), path: p.photoUrl, size: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.name(locale: locale)).font(.body.weight(.semibold)).foregroundStyle(BrandColor.ink)
                            .lineLimit(1)
                        StockFraction(left: p.left, supplied: p.supplied, unit: unit)
                            .font(.footnote)
                            .foregroundStyle(BrandColor.ink)
                        EtaLabel(minutes: p.etaMin, at: p.etaAt, confidence: p.etaConfidence)
                            .font(.caption)
                        if !p.parts.isEmpty {
                            Text(verbatim: p.parts.map { part in
                                String(localized: "control.standSupply.part \(String(localized: ControlCopy.historyKind(part.kind))) \(part.quantity)")
                            }.joined(separator: " · "))
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(BrandColor.inkMuted)
                        }
                    }
                    Spacer(minLength: Space.s2)
                    StatusDot(status: p.status)
                    if d.canManage && d.isToday, let w = model.defaultWorker, w.hasStation {
                        Button { sheet = .add(w) } label: {
                            Image(systemName: "plus")
                                .font(.body.weight(.bold))
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.circle)
                        .accessibilityLabel(Text("control.standSupply.quickAdd \(p.name(locale: locale))"))
                    }
                }
                .frame(minHeight: 64)
                .swipeActions(edge: .trailing) {
                    if d.canManage && d.isToday && p.left > 0 {
                        Button { sheet = .adjust(.waste, p.productId) } label: {
                            Label("control.standSupply.waste", systemImage: "trash")
                        }
                        .tint(BrandColor.danger)
                        Button { sheet = .move(p.productId) } label: {
                            Label("control.standSupply.move", systemImage: "arrow.left.arrow.right")
                        }
                        .tint(BrandColor.meadow)
                    }
                }
            }
        } header: {
            ChipSectionHeader(title: "control.standSupply.products", symbol: "tag", color: AccentHue.teal.color)
        } footer: {
            Text("control.standSupply.thresholdsInfo \(d.thresholds.greenPct) \(d.thresholds.redPct)")
        }
    }

    // MARK: who holds what

    @ViewBuilder
    private func holders(_ d: StandSupplyOut, unit: String) -> some View {
        Section {
            if d.stations.isEmpty {
                Text("control.standSupply.holdersEmpty").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
            }
            ForEach(d.stations) { s in
                NavigationLink {
                    EmployeeDetailScreen(model: EmployeeDetailModel(api: app.api, workerID: s.workerId))
                } label: {
                    VStack(alignment: .leading, spacing: Space.s1) {
                        HStack(spacing: Space.s3) {
                            WorkerFace(name: s.workerName, photo: s.photoUrl, size: 40, id: s.workerId)
                            VStack(alignment: .leading, spacing: 2) {
                                WorkerTag(name: s.workerName, number: s.workerNumber)
                                Text(stationState(s)).font(.caption).foregroundStyle(BrandColor.inkMuted)
                            }
                            Spacer(minLength: Space.s2)
                            StockFraction(left: s.left, supplied: s.allocated, unit: unit).font(.footnote)
                        }
                        if !s.holdings.isEmpty {
                            Text(verbatim: s.holdings.map { h in
                                String(localized: "control.standSupply.holding \(h.name(locale: locale)) \(h.left)")
                            }.joined(separator: " · "))
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(BrandColor.inkMuted)
                        }
                    }
                    .opacity(s.handed ? 0.7 : 1)
                }
                .swipeActions(edge: .trailing) {
                    if d.canManage && d.isToday && !s.holdings.isEmpty {
                        Button { sheet = .correct(s) } label: {
                            Label("control.standSupply.correct.open", systemImage: "pencil.line")
                        }
                        .tint(BrandColor.meadow)
                    }
                }
                // "תיקון כמות": how many of each product this worker really holds.
                if d.canManage && d.isToday && !s.holdings.isEmpty {
                    Button { sheet = .correct(s) } label: {
                        Label("control.standSupply.correct.open", systemImage: "pencil.line")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(BrandColor.meadow)
                    .accessibilityLabel(Text("control.standSupply.correct.title \(s.workerName)"))
                }
            }
        } header: {
            ChipSectionHeader(title: "control.standSupply.holders", symbol: "person.2", color: AccentHue.sky.color)
        }
    }

    // MARK: workers at this stand

    /// "עובדים בדוכן" (`ops:manage`, the web's `StandWorkers.tsx`): who is assigned here,
    /// "הסרה מהדוכן", and "שיוך עובד" (their other stands stay).
    @ViewBuilder
    private func standWorkers() -> some View {
        let here = model.standWorkers
        Section {
            if here.isEmpty {
                Text("control.standWorkers.none").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
            }
            ForEach(here) { w in
                HStack(spacing: Space.s3) {
                    WorkerFace(name: w.name, photo: nil, size: 40, id: w.id)
                    WorkerTag(name: w.name, number: w.number)
                    Spacer(minLength: Space.s2)
                    Button {
                        Task { await model.assign(w, on: false) }
                    } label: {
                        if model.assigning == w.id {
                            ProgressView()
                        } else {
                            Label("control.standWorkers.remove", systemImage: "person.badge.minus")
                                .font(.footnote.weight(.semibold))
                        }
                    }
                    .buttonStyle(.glass)
                    .frame(minHeight: 44)
                    .disabled(model.assigning != nil)
                }
                .frame(minHeight: 52)
            }
        } header: {
            ChipSectionHeader(
                title: here.isEmpty ? LocalizedStringKey("control.standWorkers.titleEmpty") : "control.standWorkers.title \(here.count)",
                symbol: "person.3", color: AccentHue.meadow.color
            ) {
                Button { sheet = .assignWorker } label: {
                    Label("control.standWorkers.add", systemImage: "person.badge.plus")
                }
                .font(.footnote.weight(.semibold))
                .textCase(nil)
            }
        }
    }

    private func stationState(_ s: StandSupplyStationOut) -> String {
        let state: LocalizedStringResource =
            s.handed ? "control.standSupply.handed"
            : s.closed ? "control.standSupply.stationClosed"
            : s.onShift ? "control.standSupply.onShift" : "control.standSupply.offShift"
        let receipt: String
        if let at = s.receivedConfirmedAt {
            receipt = String(localized: "control.standSupply.confirmed \(fmt.clock(at))")
        } else if s.openedAt != nil {
            receipt = String(localized: "control.standSupply.notConfirmed")
        } else {
            receipt = String(localized: "control.standSupply.notOpened")
        }
        return "\(String(localized: state)) · \(receipt)"
    }

    // MARK: suggestions, transfers, requests

    @ViewBuilder
    private func suggestions(_ d: StandSupplyOut) -> some View {
        Section {
            ForEach(d.suggestions) { s in
                Button { sheet = .suggestion(s) } label: {
                    HStack(alignment: .top, spacing: Space.s3) {
                        AccentChip(symbol: "lightbulb", color: AccentHue.plum.color, size: 36)
                        VStack(alignment: .leading, spacing: Space.s1) {
                            SmartTransferTags(suggestion: s)
                            Text(s.sentence(locale: locale)).font(.subheadline).foregroundStyle(BrandColor.ink)
                        }
                    }
                    .frame(minHeight: 48)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        } header: {
            ChipSectionHeader(title: "control.standSupply.suggestions", symbol: "lightbulb", color: AccentHue.plum.color)
        }
    }

    @ViewBuilder
    private func transfers(_ d: StandSupplyOut) -> some View {
        Section {
            if d.transfers.isEmpty {
                Text("control.standSupply.transfersEmpty").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
            }
            if !d.incoming.isEmpty {
                Text("control.standSupply.incoming").font(.footnote.weight(.semibold)).foregroundStyle(BrandColor.inkMuted)
                ForEach(d.incoming) { t in transferRow(t, d: d, incoming: true) }
            }
            if !d.outgoing.isEmpty {
                Text("control.standSupply.outgoing").font(.footnote.weight(.semibold)).foregroundStyle(BrandColor.inkMuted)
                ForEach(d.outgoing) { t in transferRow(t, d: d) }
            }
        } header: {
            ChipSectionHeader(title: "control.standSupply.transfers", symbol: "arrow.left.arrow.right",
                              color: AccentHue.plum.color)
        }
    }

    /// One transfer; one coming into this stand and still pending gets "אישור שהגיע" for the
    /// manager (the stock moves at once, like the receiving employee's confirmation).
    private func transferRow(_ t: StandTransferOut, d: StandSupplyOut, incoming: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            transferLine(t)
            if incoming && d.canManage && t.status == .pending {
                Button {
                    Task { await model.complete(t) }
                } label: {
                    Label("control.standTransfers.arrived", systemImage: "checkmark.circle")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.glassProminent)
                .disabled(model.busy)
            }
        }
        .swipeActions(edge: .trailing) {
            if d.canManage && t.status == .pending {
                Button(role: .destructive) { Task { await model.cancel(t) } } label: {
                    Label("control.transfer.cancel", systemImage: "xmark")
                }
            }
        }
    }

    private func transferLine(_ t: StandTransferOut) -> some View {
        HStack(spacing: Space.s3) {
            ProductThumb(name: t.productHe, path: t.photoUrl, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: "\(Bidi.ltr(String(t.quantity))) \(locale == "en" && !t.productEn.isEmpty ? t.productEn : t.productHe)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(BrandColor.ink)
                Text(verbatim: "\(t.fromName) → \(t.toName)")
                    .font(.caption)
                    .foregroundStyle(BrandColor.inkMuted)
            }
            Spacer(minLength: Space.s2)
            ToneBadge(text: Text(ControlCopy.transferStatus(t.status)), tone: ControlCopy.transferTone(t.status))
        }
        .frame(minHeight: 48)
    }

    @ViewBuilder
    private func requests(_ d: StandSupplyOut) -> some View {
        Section {
            if d.requests.isEmpty {
                Text("control.standSupply.requestsEmpty").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
            }
            ForEach(d.requests) { r in
                VStack(alignment: .leading, spacing: Space.s2) {
                    Text("control.standSupply.request \(r.quantity) \(r.productName)")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                    Text(verbatim: "\(r.workerName) · \(fmt.clock(r.createdAt))")
                        .font(.caption)
                        .foregroundStyle(BrandColor.inkMuted)
                    if let note = r.note, !note.isEmpty { Text(note).font(.footnote) }
                    if d.canManage && d.isToday && r.status == "pending" {
                        HStack(spacing: Space.s2) {
                            Button("ops.approve") { Task { await model.decide(r, quantity: r.quantity) } }
                                .buttonStyle(.glassProminent)
                            if r.quantity > 1 {
                                Button("ops.partial") {
                                    partialQuantity = max(1, r.quantity / 2)
                                    partial = r
                                }
                                .buttonStyle(.glass)
                            }
                            Button("ops.decline", role: .destructive) { Task { await model.decide(r, quantity: 0) } }
                                .buttonStyle(.glass)
                        }
                        .controlSize(.small)
                        .disabled(model.busy)
                    }
                }
                .padding(.vertical, Space.s1)
            }
        } header: {
            ChipSectionHeader(title: "control.standSupply.requests", symbol: "shippingbox", color: AccentHue.meadow.color)
        }
    }

    // MARK: today's movements

    @ViewBuilder
    private func movements(_ d: StandSupplyOut) -> some View {
        Section {
            if d.movements.isEmpty {
                Text("control.standSupply.movementsEmpty").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
            }
            ForEach(d.movements) { m in
                HStack(alignment: .top, spacing: Space.s3) {
                    let n = m.signedQuantity
                    Text(verbatim: Bidi.ltr(n > 0 ? "+\(n)" : "\(n)"))
                        .font(.headline)
                        .monospacedDigit()
                        .frame(minWidth: 44, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: "\(String(localized: ControlCopy.historyKind(m.kind))) · \(m.product(locale: locale))")
                            .font(.subheadline.weight(.semibold))
                        Group {
                            if let by = m.by, by != m.workerName {
                                Text("control.standSupply.movementBy \(m.workerName) \(by) \(fmt.clock(m.at))")
                            } else {
                                Text("control.standSupply.movementWhen \(m.workerName) \(fmt.clock(m.at))")
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(BrandColor.inkMuted)
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
            }
        } header: {
            ChipSectionHeader(title: "control.standSupply.movements", symbol: "clock.arrow.circlepath",
                              color: AccentHue.plum.color)
        }
    }
}

/// "+ הוסף מלאי" for whom: the stand's workers, on shift first; one without a station today
/// opens the day instead.
private struct PickWorkerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let model: StandSupplyModel
    let pick: (StandSupplyWorkerOut) -> Void

    var body: some View {
        NavigationStack {
            List {
                let workers = model.supply?.workers ?? []
                if workers.isEmpty {
                    Text("control.standSupply.noWorkers").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
                }
                ForEach(workers) { w in
                    Button { pick(w) } label: {
                        HStack(spacing: Space.s3) {
                            WorkerFace(name: w.name, photo: w.photoUrl, size: 40, id: w.workerId)
                            VStack(alignment: .leading, spacing: 2) {
                                WorkerTag(name: w.name, number: w.number)
                                Text(w.hasStation
                                     ? (w.onShift ? LocalizedStringKey("control.standSupply.onShift")
                                                  : LocalizedStringKey("control.standSupply.offShift"))
                                     : LocalizedStringKey("control.standSupply.opensDay"))
                                    .font(.caption)
                                    .foregroundStyle(BrandColor.inkMuted)
                            }
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: 52)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            .navigationTitle(Text("control.standSupply.pickTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("action.close", systemImage: "xmark") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// "שיוך עובד לדוכן": the business's other active workers; a tap assigns them here (their
/// other stands stay).
private struct AssignWorkerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let model: StandSupplyModel

    var body: some View {
        NavigationStack {
            List {
                if let problem = model.problem {
                    ProblemBanner(error: problem).listRowBackground(Color.clear)
                }
                let others = model.otherWorkers
                if others.isEmpty {
                    Text("control.standWorkers.nobodyElse").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
                }
                ForEach(others) { w in
                    Button {
                        Task { if await model.assign(w, on: true) { dismiss() } }
                    } label: {
                        HStack(spacing: Space.s3) {
                            WorkerFace(name: w.name, photo: nil, size: 40, id: w.id)
                            VStack(alignment: .leading, spacing: 2) {
                                WorkerTag(name: w.name, number: w.number)
                                Text(w.branchIds.isEmpty ? LocalizedStringKey("control.standWorkers.noStand")
                                                         : LocalizedStringKey("control.standWorkers.elsewhere"))
                                    .font(.caption)
                                    .foregroundStyle(BrandColor.inkMuted)
                            }
                            Spacer(minLength: 0)
                            if model.assigning == w.id { ProgressView() }
                        }
                        .frame(minHeight: 52)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .disabled(model.assigning != nil)
                }
            }
            .navigationTitle(Text("control.standWorkers.pickTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("action.close", systemImage: "xmark") { dismiss() } }
            }
            .task { await model.loadWorkers() }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Waste or a return recorded on the station that holds the product.
private struct StockAdjustSheet: View {
    @Environment(\.dismiss) private var dismiss
    let model: StandSupplyModel
    let kind: StockAdjustKind
    @State private var product: UUID?
    @State private var worker: UUID?
    @State private var quantity = 1
    @State private var reason = "damaged"

    private var locale: String { AppLocale.current.rawValue }

    init(model: StandSupplyModel, kind: StockAdjustKind, product: UUID?) {
        self.model = model
        self.kind = kind
        _product = State(initialValue: product)
    }

    private var products: [StandSupplyProductOut] { (model.supply?.products ?? []).filter { $0.left > 0 } }
    private var holders: [StandSupplyStationOut] { product.map { model.holders(of: $0) } ?? [] }
    private var chosenWorker: UUID? { worker ?? holders.first?.workerId }
    private var maxQuantity: Int {
        guard let p = product, let w = chosenWorker else { return 1 }
        return StandSupplyLogic.maxOut(model.left(of: p, worker: w))
    }

    var body: some View {
        NavigationStack {
            Form {
                if products.isEmpty {
                    Text("control.standSupply.noStock").foregroundStyle(BrandColor.inkMuted)
                } else {
                    Picker("control.standSupply.product", selection: $product) {
                        Text("control.standSupply.pickProduct").tag(UUID?.none)
                        ForEach(products) { p in Text(p.name(locale: locale)).tag(UUID?.some(p.productId)) }
                    }
                    if product != nil {
                        if holders.isEmpty {
                            Text("control.standSupply.noHolder").foregroundStyle(BrandColor.inkMuted)
                        } else {
                            Picker("control.standSupply.worker", selection: $worker) {
                                ForEach(holders) { s in Text(s.workerName).tag(UUID?.some(s.workerId)) }
                            }
                        }
                        Stepper(value: $quantity, in: 1...maxQuantity) {
                            LabeledContent("control.standSupply.quantity") {
                                Text(String(quantity)).monospacedDigit().bold()
                            }
                        }
                    }
                    if kind == .waste {
                        Picker("control.standSupply.reason", selection: $reason) {
                            Text("waste.wilted").tag("wilted")
                            Text("waste.broken").tag("broken")
                            Text("waste.damaged").tag("damaged")
                            Text("waste.stolen").tag("stolen")
                            Text("waste.other").tag("other")
                        }
                    }
                }
                if let problem = model.problem { ProblemBanner(error: problem) }
            }
            .navigationTitle(Text(kind == .waste ? LocalizedStringKey("control.standSupply.wasteTitle")
                                                  : LocalizedStringKey("control.standSupply.returnedTitle")))
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: product) { worker = nil; quantity = 1 }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("action.close", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.save", systemImage: "checkmark") {
                        guard let p = product, let w = chosenWorker else { return }
                        Task {
                            if await model.adjust(kind, product: p, worker: w, quantity: min(quantity, maxQuantity),
                                                  reason: kind == .waste ? reason : nil) {
                                dismiss()
                            }
                        }
                    }
                    .disabled(product == nil || chosenWorker == nil || model.busy)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// "העברה לדוכן אחר": a product, a stand and how many; pending until that stand confirms.
private struct StandMoveSheet: View {
    @Environment(\.dismiss) private var dismiss
    let model: StandSupplyModel
    @State private var product: UUID?
    @State private var to: UUID?
    @State private var quantity = 1

    private var locale: String { AppLocale.current.rawValue }

    init(model: StandSupplyModel, product: UUID?) {
        self.model = model
        _product = State(initialValue: product ?? model.supply?.products.first { $0.left > 0 }?.productId)
    }

    private var products: [StandSupplyProductOut] { (model.supply?.products ?? []).filter { $0.left > 0 } }
    private var left: Int { products.first { $0.productId == product }?.left ?? 0 }

    var body: some View {
        NavigationStack {
            Form {
                if products.isEmpty {
                    Text("control.standSupply.noStock").foregroundStyle(BrandColor.inkMuted)
                } else {
                    Picker("control.standSupply.product", selection: $product) {
                        ForEach(products) { p in Text(p.name(locale: locale)).tag(UUID?.some(p.productId)) }
                    }
                    Picker("control.standSupply.moveTo", selection: $to) {
                        Text("control.standSupply.pickStand").tag(UUID?.none)
                        ForEach(model.otherStands) { b in Text(b.name).tag(UUID?.some(b.id)) }
                    }
                    Stepper(value: $quantity, in: 1...StandSupplyLogic.maxOut(left)) {
                        LabeledContent("control.standSupply.quantity") {
                            Text(String(quantity)).monospacedDigit().bold()
                        }
                    }
                    Section {
                        Text("control.standSupply.leftHint \(left)").monospacedDigit()
                    } footer: {
                        Text("control.standSupply.moveHint")
                    }
                }
                if let problem = model.problem { ProblemBanner(error: problem) }
            }
            .navigationTitle(Text("control.standSupply.move"))
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: product) { quantity = 1 }
            .task { await model.loadBranches() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("action.close", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("control.standSupply.send", systemImage: "arrow.left.arrow.right") {
                        guard let p = product, let t = to else { return }
                        Task {
                            if await model.move(product: p, to: t, quantity: min(quantity, StandSupplyLogic.maxOut(left))) {
                                dismiss()
                            }
                        }
                    }
                    .disabled(product == nil || to == nil || model.busy)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// "תיקון כמות" (the web's `CorrectStockSheet`): how many of each product the worker really
/// holds, a stepper per product starting at what the stand screen shows; only changed lines are
/// sent and the server writes the difference to the stock log with the note.
private struct CorrectStockSheet: View {
    @Environment(\.dismiss) private var dismiss
    let model: StandSupplyModel
    let station: StandSupplyStationOut
    @State private var counts: [UUID: Int] = [:]
    @State private var note = ""

    private var locale: String { AppLocale.current.rawValue }
    private var changed: Int { StandSupplyLogic.correctionLines(station.holdings, counts: counts).count }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(station.holdings) { h in
                        let name = h.name(locale: locale)
                        let value = counts[h.productId] ?? h.left
                        Stepper(value: Binding(get: { counts[h.productId] ?? h.left },
                                               set: { counts[h.productId] = max(0, $0) }),
                                in: 0...100_000) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(verbatim: name).foregroundStyle(BrandColor.ink)
                                    Spacer(minLength: Space.s2)
                                    Text(verbatim: Bidi.ltr(String(value))).monospacedDigit().bold()
                                }
                                if value != h.left {
                                    Text("control.standSupply.correct.was \(h.left)")
                                        .font(.caption)
                                        .monospacedDigit()
                                        .foregroundStyle(BrandColor.inkMuted)
                                }
                            }
                        }
                        .frame(minHeight: 48)
                        .accessibilityLabel(Text("control.standSupply.correct.qtyFor \(name)"))
                        .accessibilityValue(Text(verbatim: String(value)))
                    }
                } footer: {
                    Text("control.standSupply.correct.hint")
                }
                Section {
                    TextField("control.standSupply.correct.note", text: $note,
                              prompt: Text("control.standSupply.correct.notePlaceholder"), axis: .vertical)
                        .lineLimit(1...3)
                        .onChange(of: note) { if note.count > 300 { note = String(note.prefix(300)) } }
                } header: {
                    Text("control.standSupply.correct.note")
                }
                if let problem = model.problem { ProblemBanner(error: problem) }
                Section {
                    Button {
                        Task { if await model.correct(station, counts: counts, note: note) { dismiss() } }
                    } label: {
                        HStack {
                            if model.busy { ProgressView() }
                            if changed == 0 {
                                Text("control.standSupply.correct.noChanges")
                            } else {
                                Text("control.standSupply.correct.save \(changed)")
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(changed == 0 || model.busy)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }
            .navigationTitle(Text("control.standSupply.correct.title \(station.workerName)"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("action.close", systemImage: "xmark") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

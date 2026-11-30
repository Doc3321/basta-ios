import EponaKit
import SwiftUI

/// The managers' stall screens: the live employee board (every 15 s), the supply request queue,
/// the close review, the payment proof queue and today's totals by method. Each section shows
/// only what the person's permissions open; the API scopes branch managers to their stands.
struct OpsHubView: View {
    @Environment(AppModel.self) private var app
    @Bindable var model: OpsModel
    let handovers: HandoverTimelineModel
    let competitions: CompetitionsModel
    /// Pushed inside another stack (More in the stand layout): no stack of its own.
    var embedded = false
    @State private var section: Section = .board
    @State private var picked = false

    enum Section: String, CaseIterable, Identifiable {
        case control, board, employees, supply, standTransfers, closes, handovers, competitions, rankings, proofs, totals
        var id: String { rawValue }
    }

    private var sections: [Section] {
        let caps = app.session.capabilities
        var out: [Section] = []
        // Managers without the chain's Today (branch managers): the control center opens here.
        if caps.ops && !caps.chain { out += [.control] }
        if caps.ops { out += [.board, .employees] }
        if caps.supply { out += [.supply] }
        if caps.ops || caps.supply { out += [.standTransfers] }
        if caps.ops || caps.closeBranch { out += [.closes] }
        if caps.ops { out += [.handovers, .competitions, .rankings] }
        if caps.reviewProofs { out += [.proofs] }
        if caps.payments { out += [.totals] }
        return out
    }

    var body: some View {
        if embedded {
            hub
        } else {
            NavigationStack { hub }
        }
    }

    private var hub: some View {
        Group {
            VStack(spacing: 0) {
                if sections.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        GlassEffectContainer(spacing: Space.s2) {
                            HStack(spacing: Space.s2) {
                                ForEach(sections) { s in chip(s) }
                            }
                            .padding(.horizontal, Space.s4)
                            .padding(.vertical, Space.s2)
                        }
                    }
                }
                Group {
                    switch section {
                    case .control:
                        if let scope = app.scope {
                            ScrollView {
                                ControlCenterContent(model: scope.control, scope: scope)
                                    .padding(.horizontal, Space.s4)
                                    .padding(.bottom, Space.s8)
                            }
                            .refreshable { await scope.control.load() }
                            .task { await scope.control.live() }
                        }
                    case .employees:
                        if let scope = app.scope { EmployeesView(model: scope.employees) }
                    case .standTransfers:
                        if let scope = app.scope { StandTransfersView(model: scope.control) }
                    case .board: LiveBoardView(model: model)
                    case .supply: SupplyQueueView(model: model)
                    case .closes: ClosesReviewView(model: model)
                    case .handovers: HandoverTimelineView(model: handovers)
                    case .competitions: CompetitionsView(model: competitions)
                    case .rankings: RankingsView(model: model)
                    case .proofs: ProofQueueView(model: model)
                    case .totals: LiveTotalsView(model: model)
                    }
                }
                .frame(maxHeight: .infinity)
            }
            .background(Backdrop())
            .navigationTitle(Text("ops.title"))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { BusinessSwitcherButton() }
                ToolbarItem(placement: .topBarTrailing) { BellButton() }
                if app.session.capabilities.manageShop {
                    ToolbarItem(placement: .topBarTrailing) {
                        NavigationLink(value: HubEntry.stands) {
                            Label("hub.stands", systemImage: "storefront")
                        }
                    }
                }
            }
            .navigationDestination(for: ControlRoute.self) { route in
                if let scope = app.scope { ControlDestination(route: route, scope: scope) }
            }
            .navigationDestination(for: HubEntry.self) { entry in
                if let scope = app.scope { HubDestination(entry: entry, scope: scope) }
            }
            .onAppear {
                if !picked, sections.first == .control { section = .control }
                picked = true
                if !sections.contains(section), let first = sections.first { section = first }
            }
        }
    }

    private func chip(_ s: Section) -> some View {
        let on = section == s
        return Button { section = s } label: {
            HStack(spacing: Space.s1) {
                Text(OpsCopy.title(s))
                if s == .supply, let n = model.board?.header.pendingRequests, n > 0 { badge(n) }
                if s == .proofs, let n = model.proofSummary?.toReview, n > 0 { badge(n) }
                if s == .handovers, !handovers.disputes.isEmpty { badge(handovers.disputes.count) }
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, Space.s4)
            .padding(.vertical, Space.s2)
        }
        .buttonStyle(.plain)
        .glassEffect(on ? .regular.tint(BrandColor.meadow.opacity(0.35)).interactive() : .regular.interactive(), in: .capsule)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func badge(_ n: Int) -> some View {
        Text(String(n))
            .font(.caption2.weight(.bold))
            .monospacedDigit()
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(BrandColor.danger, in: .capsule)
            .foregroundStyle(.white)
    }
}

enum OpsCopy {
    static func title(_ s: OpsHubView.Section) -> LocalizedStringResource {
        switch s {
        case .control: "control.title"
        case .employees: "control.employees.title"
        case .standTransfers: "control.transfersTitle"
        case .board: "ops.board"
        case .supply: "ops.supply"
        case .closes: "ops.closes"
        case .handovers: "handover.manager.title"
        case .competitions: "competitions.title"
        case .rankings: "ops.rankings"
        case .proofs: "ops.proofs"
        case .totals: "ops.totals"
        }
    }

    static func method(_ key: String) -> LocalizedStringResource {
        switch key {
        case "cash": "pay.cash"
        case "bit": "pay.bit"
        case "paybox": "pay.paybox"
        case "card": "pay.card"
        case "apple_pay": "pay.applePay"
        case "google_pay": "pay.googlePay"
        default: "pay.other"
        }
    }

    static func reason(_ code: String) -> LocalizedStringResource {
        switch code {
        case "amount_mismatch": "reason.amountMismatch"
        case "amount_partial": "reason.amountPartial"
        case "provider_mismatch": "reason.providerMismatch"
        case "time_mismatch", "capture_late", "time_outside_window", "capture_time_far", "paid_far_from_photo": "reason.time"
        case "duplicate_image", "near_duplicate", "duplicate_reference": "reason.duplicate"
        case "gps_outside": "reason.gpsOutside"
        case "gps_missing": "reason.gpsMissing"
        case "gallery_photo": "reason.gallery"
        case "photo_missing": "reason.photoMissing"
        case "not_confirmation", "not_a_confirmation": "reason.notConfirmation"
        case "credits_exhausted", "ai_unavailable": "reason.unchecked"
        default: "reason.other"
        }
    }
}

// MARK: live board

/// Rows per employee: per-product counts, methods, discounts, missing (once counted).
struct LiveBoardView: View {
    @Environment(\.fmt) private var fmt
    let model: OpsModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s3) {
                if let problem = model.problem { ProblemBanner(error: problem) }
                if let board = model.board {
                    header(board.header)
                    HStack {
                        LiveDot()
                        Text("ops.updated \(fmt.clock(board.generatedAt))").font(.caption).foregroundStyle(BrandColor.inkMuted)
                    }
                    if board.rows.isEmpty {
                        EmptyState(title: "ops.noOneTitle", message: "ops.noOneBody", symbol: "person.2")
                    }
                    ForEach(board.rows) { row in BoardRowCard(row: row) }
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                }
            }
            .padding(Space.s4)
        }
        .refreshable { await model.loadBoard() }
        .task { await model.watchBoard() }
    }

    private func header(_ h: BoardHeader) -> some View {
        VStack(spacing: Space.s3) {
            HStack(spacing: Space.s3) {
                MetricTile(title: "ops.total", value: fmt.money(h.totalAgorot), symbol: "banknote")
                MetricTile(title: "ops.onShift", value: String(h.onShift), symbol: "person.2")
            }
            HStack(spacing: Space.s3) {
                MetricTile(title: "ops.cashInField", value: fmt.money(h.cashInFieldAgorot), symbol: "tray.full")
                MetricTile(title: "ops.missing", value: String(h.missingUnits), positive: h.missingUnits == 0, symbol: "exclamationmark.triangle")
            }
            MethodStrip(byMethod: h.byMethod)
        }
    }
}

struct MethodStrip: View {
    @Environment(\.fmt) private var fmt
    let byMethod: [String: Int]

    var body: some View {
        let rows = byMethod.filter { $0.value != 0 }.sorted { $0.value > $1.value }
        if !rows.isEmpty {
            HStack(spacing: Space.s2) {
                ForEach(rows, id: \.key) { key, value in
                    VStack(spacing: 0) {
                        Text(OpsCopy.method(key)).font(.caption2.weight(.semibold)).foregroundStyle(BrandColor.inkMuted)
                        Text(fmt.compact(value)).font(.subheadline.weight(.semibold)).monospacedDigit()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Space.s2)
                    .background(BrandColor.surfaceSunken, in: .rect(cornerRadius: Radius.md))
                }
            }
        }
    }
}

struct BoardRowCard: View {
    @Environment(\.fmt) private var fmt
    let row: BoardRow
    @State private var expanded = false
    /// The station drawer (WP3): supplied / sold / left and the ledger.
    @State private var detailOpen = false

    var body: some View {
        Card(padding: Space.s3) {
            Button {
                expanded.toggle()
            } label: {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.workerName).font(.headline).foregroundStyle(BrandColor.ink)
                        Text(row.branchName).font(.caption).foregroundStyle(BrandColor.inkMuted)
                        if let since = row.onShiftSince {
                            Text("ops.since \(fmt.clock(since))").font(.caption2).foregroundStyle(BrandColor.inkMuted)
                        }
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(fmt.money(row.salesAgorot)).font(.headline).monospacedDigit().foregroundStyle(BrandColor.ink)
                        Text("ops.salesCount \(row.salesCount)").font(.caption).foregroundStyle(BrandColor.inkMuted)
                    }
                }
            }
            .buttonStyle(.plain)
            HStack(spacing: Space.s2) {
                pill(Text("ops.left \(row.leftExpected) \(row.supplied)"), tint: BrandColor.surfaceSunken)
                if row.discountsCount > 0 {
                    pill(Text("ops.discounts \(row.discountsCount) \(fmt.money(row.discountsAgorot))"), tint: BrandColor.hay)
                }
                if let missing = row.missing {
                    pill(missing > 0 ? Text("close.missingTotal \(missing)") : Text("ops.noneMissing"),
                         tint: missing > 0 ? BrandColor.danger.opacity(0.2) : BrandColor.success.opacity(0.2))
                }
                if row.status == "closed" || row.status == "approved" {
                    Image(systemName: "lock.fill").font(.caption).foregroundStyle(BrandColor.inkMuted)
                }
            }
            if expanded {
                MethodStrip(byMethod: row.byMethod)
                ForEach(row.products, id: \.name) { p in
                    HStack {
                        Text(p.name)
                        Spacer()
                        Text(String(p.quantity)).monospacedDigit().bold()
                    }
                    .font(.subheadline)
                }
                LabeledContent("ops.cashExpected") { Text(fmt.money(row.cashExpectedAgorot, always: true)).monospacedDigit() }
                    .font(.subheadline)
                if let last = row.lastSaleAt {
                    Text("ops.lastSale \(fmt.clock(last))").font(.caption).foregroundStyle(BrandColor.inkMuted)
                }
                Button { detailOpen = true } label: {
                    Label("ops.station.open", systemImage: "list.bullet.rectangle").frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.glass)
            }
        }
        .animation(.snappy, value: expanded)
        .sheet(isPresented: $detailOpen) { StationDetailSheet(row: row) }
    }

    private func pill(_ text: Text, tint: Color) -> some View {
        text.font(.caption.weight(.semibold))
            .padding(.horizontal, Space.s2)
            .padding(.vertical, 3)
            .background(tint, in: .capsule)
    }
}

// MARK: supply queue

/// Approve all, part, or decline; the employee is pushed the answer.
struct SupplyQueueView: View {
    let model: OpsModel
    @State private var partial: SupplyRequestOut?
    @State private var quantity = 0

    var body: some View {
        List {
            if let problem = model.problem { ProblemBanner(error: problem) }
            if model.supply.isEmpty {
                EmptyState(title: "ops.supplyEmpty", message: "ops.supplyEmptyBody", symbol: "shippingbox")
                    .listRowBackground(Color.clear)
            }
            ForEach(model.supply) { r in
                VStack(alignment: .leading, spacing: Space.s2) {
                    HStack {
                        Text(verbatim: "\(r.productName) · \(Bidi.ltr("\(r.quantity)"))").font(.headline)
                        Spacer()
                        Text(r.branchName).font(.caption).foregroundStyle(BrandColor.inkMuted)
                    }
                    Text(r.workerName).font(.subheadline).foregroundStyle(BrandColor.inkMuted)
                    if let note = r.note, !note.isEmpty { Text(note).font(.footnote) }
                    HStack(spacing: Space.s2) {
                        Button("ops.approve") { Task { await model.decide(r, quantity: r.quantity) } }
                            .buttonStyle(.glassProminent)
                        Button("ops.partial") {
                            quantity = max(1, r.quantity / 2)
                            partial = r
                        }
                        .buttonStyle(.glass)
                        Button("ops.decline", role: .destructive) { Task { await model.decide(r, quantity: 0) } }
                            .buttonStyle(.glass)
                    }
                    .controlSize(.small)
                    .disabled(model.busy)
                }
                .padding(.vertical, Space.s1)
            }
        }
        .scrollContentBackground(.hidden)
        .refreshable { await model.loadSupply() }
        .task { await model.loadSupply() }
        .sheet(item: $partial) { r in
            NavigationStack {
                Form {
                    Stepper(value: $quantity, in: 1...max(1, r.quantity - 1)) {
                        LabeledContent("ops.partialOf \(r.quantity)") { Text(String(quantity)).monospacedDigit().bold() }
                    }
                }
                .navigationTitle(Text("ops.partial"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("action.close", systemImage: "xmark") { partial = nil } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("ops.approve", systemImage: "checkmark") {
                            Task {
                                if await model.decide(r, quantity: quantity) { partial = nil }
                            }
                        }
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }
}

// MARK: closes

/// Station closes of the day (gaps and missing units), the branch close (409 while stations
/// are open, then "close anyway") and its approval.
struct ClosesReviewView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    let model: OpsModel
    @State private var forceBranch: UUID?
    @State private var reopening: CloseOut?
    @State private var reopenReason = ""

    var body: some View {
        List {
            if let problem = model.problem, !model.stationsOpen { ProblemBanner(error: problem) }
            let byBranch = Dictionary(grouping: model.stationCloses, by: \.branchId)
            if model.closes.isEmpty {
                EmptyState(title: "ops.closesEmpty", message: "ops.closesEmptyBody", symbol: "moon.stars")
                    .listRowBackground(Color.clear)
            }
            ForEach(Array(byBranch.keys), id: \.self) { branch in
                let stations = byBranch[branch] ?? []
                Section {
                    ForEach(stations) { c in CloseRow(close: c, approve: approve(c)).swipeActions { reopenAction(c) } }
                    if let closed = model.branchCloses.first(where: { $0.branchId == branch }) {
                        CloseRow(close: closed, approve: approve(closed)).swipeActions { reopenAction(closed) }
                    } else if app.session.capabilities.closeBranch {
                        Button("ops.closeBranch", systemImage: "building.2") {
                            Task {
                                if await model.closeBranch(branch) == nil, model.stationsOpen { forceBranch = branch }
                            }
                        }
                    }
                } header: {
                    Text(stations.first?.branchName ?? "")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .refreshable { await model.loadCloses() }
        .task { await model.loadCloses() }
        .confirmationDialog("ops.stationsOpen", isPresented: Binding(get: { forceBranch != nil }, set: { if !$0 { forceBranch = nil } }), titleVisibility: .visible) {
            Button("ops.closeAnyway", role: .destructive) {
                if let branch = forceBranch { Task { await model.closeBranch(branch, force: true) } }
                forceBranch = nil
            }
        } message: {
            Text("ops.stationsOpenBody")
        }
        .alert("ops.reopenTitle", isPresented: Binding(get: { reopening != nil }, set: { if !$0 { reopening = nil } }), presenting: reopening) { c in
            TextField("ops.reopenReason", text: $reopenReason)
            Button("ops.reopen", role: .destructive) {
                Task {
                    await model.reopen(c, reason: reopenReason)
                    reopenReason = ""
                }
            }
            Button("action.cancel", role: .cancel) { reopenReason = "" }
        } message: { _ in
            Text("ops.reopenBody")
        }
    }

    /// Reopening a closed day (`ops:manage`, audited): the stand can sell again.
    @ViewBuilder
    private func reopenAction(_ c: CloseOut) -> some View {
        if app.session.capabilities.manageOps && c.status != "reopened" {
            Button("ops.reopen", systemImage: "lock.open") { reopening = c }
                .tint(BrandColor.warning)
        }
    }

    private func approve(_ c: CloseOut) -> (() -> Void)? {
        guard app.session.capabilities.closeBranch, c.approvedAt == nil, c.status != "reopened" else { return nil }
        return { Task { await model.approve(c) } }
    }
}

struct CloseRow: View {
    @Environment(\.fmt) private var fmt
    let close: CloseOut
    let approve: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack {
                (close.scope == "branch" ? Text("ops.branchTotal") : Text(verbatim: close.workerName ?? ""))
                    .font(.headline)
                Spacer()
                if close.approvedAt != nil {
                    Label("ops.approved", systemImage: "checkmark.seal.fill").font(.caption).foregroundStyle(BrandColor.success)
                }
            }
            HStack(spacing: Space.s3) {
                if close.missingUnits > 0 {
                    Text("close.missingTotal \(close.missingUnits)").font(.subheadline.weight(.bold)).foregroundStyle(BrandColor.danger)
                }
                ForEach(CloseMath.ordered(close.gaps), id: \.0) { m, gap in
                    HStack(spacing: 2) {
                        Text(CloseCopy.name(m))
                        GapText(agorot: gap)
                    }
                    .font(.caption)
                }
                if close.missingUnits == 0 && CloseMath.ordered(close.gaps).isEmpty {
                    Label("ops.allMatches", systemImage: "checkmark.circle").font(.caption).foregroundStyle(BrandColor.success)
                }
            }
            LabeledContent("close.net") { Text(fmt.money(close.netAgorot, always: true)).monospacedDigit() }.font(.subheadline)
            if let approve {
                Button("ops.approveClose", systemImage: "checkmark.seal", action: approve)
                    .buttonStyle(.glassProminent)
                    .controlSize(.small)
            }
        }
        .padding(.vertical, Space.s1)
    }
}

// MARK: payment proof queue

struct ProofQueueView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    let model: OpsModel
    @State private var open: ProofOut?
    @State private var confirmBulk: String?
    @State private var bulkResult: Int?

    var body: some View {
        List {
            if let problem = model.problem { ProblemBanner(error: problem) }
            if let s = model.proofSummary {
                HStack(spacing: Space.s3) {
                    MetricTile(title: "ops.flagged", value: String(s.flagged), positive: s.flagged == 0, symbol: "exclamationmark.triangle")
                    MetricTile(title: "ops.needsReview", value: String(s.needsReview), symbol: "eye")
                    MetricTile(title: "ops.awaitingPhoto", value: String(s.awaitingPhoto), symbol: "camera")
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            if let s = model.proofSummary, s.toReview > 0 {
                Section {
                    Text("proof.bulk.body").font(.footnote).foregroundStyle(BrandColor.inkMuted)
                    Button {
                        Task { bulkResult = await model.recheckProofs() }
                    } label: {
                        Label("proof.bulk.recheck", systemImage: "arrow.clockwise")
                    }
                    .disabled(model.busy)
                    if s.needsReview > 0 {
                        Button { confirmBulk = "needs_review" } label: {
                            Label("proof.bulk.approveReview \(s.needsReview)", systemImage: "checkmark.circle")
                        }
                        .disabled(model.busy)
                    }
                    if s.flagged > 0 {
                        Button { confirmBulk = "flagged" } label: {
                            Label("proof.bulk.approveFlagged \(s.flagged)", systemImage: "exclamationmark.triangle")
                        }
                        .disabled(model.busy)
                    }
                    if let n = bulkResult { Text("proof.bulk.done \(n)").font(.footnote) }
                } header: {
                    Text("proof.bulk.title \(s.toReview)").textCase(nil)
                }
            }
            if model.reviewQueue.isEmpty {
                EmptyState(title: "ops.proofsEmpty", message: "ops.proofsEmptyBody", symbol: "checkmark.seal")
                    .listRowBackground(Color.clear)
            }
            ForEach(model.reviewQueue) { p in
                Button { open = p } label: {
                    HStack {
                        ProofBadgeView(badge: ProofBadge(p.status))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: "\(p.workerName ?? "—") · \(p.branchName ?? "")").font(.subheadline.weight(.semibold))
                            if let dup = p.duplicateOf {
                                DuplicateHeadline(duplicate: dup).font(.caption.weight(.semibold))
                            } else {
                                Text(p.reasons.filter { $0.severity != .info }.map { String(localized: OpsCopy.reason($0.code)) }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(BrandColor.inkMuted).lineLimit(2)
                            }
                        }
                        Spacer()
                        VStack(alignment: .trailing) {
                            if let amount = p.amountAgorot { Text(fmt.money(amount, always: true)).monospacedDigit() }
                            if let method = p.method { PaymentMark(method: method, compact: true) }
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            // "הגדרות תשלום": the photo rules and the Bit/PayBox numbers (`payments:manage`).
            if app.session.capabilities.isOwner || app.session.capabilities.permissions.contains("payments:manage") {
                Section {
                    NavigationLink {
                        ProofSettingsScreen()
                    } label: {
                        IconLabel(title: HubCopy.title(.proofSettings), symbol: HubCopy.symbol(.proofSettings))
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .refreshable { await model.loadProofs() }
        .task { await model.loadProofs() }
        .sheet(item: $open) { p in ProofReviewSheet(model: model, proofID: p.id) }
        .confirmationDialog(
            confirmBulk == "flagged" ? "proof.bulk.confirmFlaggedTitle" : "proof.bulk.confirmTitle",
            isPresented: Binding(get: { confirmBulk != nil }, set: { if !$0 { confirmBulk = nil } }),
            titleVisibility: .visible
        ) {
            Button("proof.bulk.confirm") {
                let status = confirmBulk ?? "needs_review"
                Task { bulkResult = await model.approveAllProofs(status: status, note: nil) }
            }
            Button("proof.bulk.cancel", role: .cancel) {}
        } message: {
            Text(confirmBulk == "flagged" ? "proof.bulk.confirmFlaggedBody" : "proof.bulk.confirmBody")
        }
    }
}

/// One proof: the photo (signed link, only once clean), what the model read, the sale's lines,
/// the reasons, then approve or reject with a note.
struct ProofReviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fmt) private var fmt
    let model: OpsModel
    /// The proof (from the queue, or a control center action that only carries its id).
    let proofID: UUID
    @State private var detail: ProofDetailOut?
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                if let d = detail {
                    Section {
                        if let path = d.photoUrl {
                            SignedPhoto(path: path)
                        } else {
                            Label(d.photoStatus == .processing ? LocalizedStringKey("ops.photoChecking") : LocalizedStringKey("ops.noPhoto"), systemImage: "photo")
                                .foregroundStyle(BrandColor.inkMuted)
                        }
                    }
                    if let dup = d.duplicateOf {
                        Section {
                            DuplicateCompare(current: d, earlier: dup)
                        } header: {
                            DuplicateHeadline(duplicate: dup).textCase(nil)
                        } footer: {
                            if !dup.inScope { Text("proof.dup.otherStand") }
                        }
                    }
                    let checklist = ProofChecklist.rows(d)
                    if !checklist.isEmpty {
                        Section {
                            ForEach(checklist, id: \.key) { row in ProofChecklistRow(row: row, detail: d) }
                        } header: {
                            Text("proof.list.title")
                        } footer: {
                            if d.method == "cash" { Text("proof.list.cashNote") }
                        }
                    }
                    Section("ops.sale") {
                        if let method = d.method {
                            LabeledContent("proof.method") { PaymentMark(method: method, compact: true) }
                        }
                        ForEach(d.lines, id: \.name) { line in
                            LabeledContent(line.name) { Text(fmt.money(line.unitPriceAgorot * line.quantity, always: true)).monospacedDigit() }
                        }
                        if let amount = d.amountAgorot { LabeledContent("ops.saleTotal") { Text(fmt.money(amount, always: true)).bold().monospacedDigit() } }
                        if let sold = d.soldAt { LabeledContent("ops.soldAt") { Text(fmt.clock(sold)) } }
                    }
                    if let x = d.extraction {
                        Section("ops.read") {
                            if let a = x.amountAgorot { LabeledContent("ops.readAmount") { Text(fmt.money(a, always: true)).monospacedDigit() } }
                            if let p = x.provider {
                                LabeledContent("ops.readProvider") {
                                    if PayMethodKind(api: p) != nil { PaymentMark(method: p, compact: true) } else { Text(p) }
                                }
                            }
                            if let r = x.reference { LabeledContent("ops.readReference") { Text(r).environment(\.layoutDirection, .leftToRight) } }
                        }
                    }
                    Section("ops.reasons") {
                        ForEach(d.reasons, id: \.code) { r in
                            Label {
                                Text(OpsCopy.reason(r.code))
                            } icon: {
                                Image(systemName: r.severity == .flag ? "exclamationmark.triangle.fill" : r.severity == .review ? "eye" : "info.circle")
                                    .foregroundStyle(r.severity == .flag ? BrandColor.danger : BrandColor.inkMuted)
                            }
                        }
                        if let distance = d.distanceM, let radius = d.gpsRadiusM {
                            Text("ops.distance \(Int(distance)) \(radius)").font(.caption).foregroundStyle(BrandColor.inkMuted)
                        }
                    }
                    Section {
                        TextField("ops.reviewNote", text: $note, axis: .vertical)
                        HStack(spacing: Space.s3) {
                            Button {
                                review(.approved)
                            } label: {
                                Label("ops.approveProof", systemImage: "checkmark").frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.glassProminent)
                            Button(role: .destructive) {
                                review(.rejected)
                            } label: {
                                Label("ops.rejectProof", systemImage: "xmark").frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.glass)
                        }
                        .disabled(model.busy)
                        .listRowBackground(Color.clear)
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                }
            }
            .navigationTitle(Text("ops.proof"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("action.close", systemImage: "xmark") { dismiss() } }
            }
            .task { detail = await model.detail(proofID) }
        }
    }

    private func review(_ decision: ProofReview) {
        Task {
            if await model.review(proofID, decision: decision, note: note) { dismiss() }
        }
    }
}

/// "כפילות: אותה קבלה כבר שימשה למכירה ב־…" (by the duplicate's kind).
struct DuplicateHeadline: View {
    @Environment(\.fmt) private var fmt
    let duplicate: DuplicateOfOut

    var body: some View {
        let when = duplicate.when.map { fmt.dateTime($0) } ?? "—"
        Group {
            switch duplicate.reason {
            case "near_duplicate": Text("proof.dup.near \(when)")
            case "duplicate_reference": Text("proof.dup.reference \(when)")
            default: Text("proof.dup.image \(when)")
            }
        }
        .foregroundStyle(BrandColor.danger)
    }
}

/// This sale's photo beside the earlier one it repeats (thumbnail, amount and method, time,
/// stand, worker). Outside the manager's stands only the time and amount come back.
struct DuplicateCompare: View {
    @Environment(\.fmt) private var fmt
    let current: ProofDetailOut
    let earlier: DuplicateOfOut

    var body: some View {
        HStack(alignment: .top, spacing: Space.s3) {
            side(title: "proof.dup.thisSale", photo: current.photoUrl, method: current.method,
                 amount: current.amountAgorot, at: current.soldAt ?? current.createdAt,
                 branch: current.branchName, worker: current.workerName)
            side(title: "proof.dup.earlier", photo: earlier.photoUrl, method: earlier.method,
                 amount: earlier.amountAgorot, at: earlier.when,
                 branch: earlier.branchName, worker: earlier.workerName)
        }
        .padding(.vertical, Space.s1)
    }

    private func side(
        title: LocalizedStringKey, photo: String?, method: String?, amount: Int?, at: Date?,
        branch: String?, worker: String?
    ) -> some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            Text(title).font(.caption.weight(.bold)).foregroundStyle(BrandColor.ink)
            Group {
                if let photo {
                    SignedPhoto(path: photo)
                } else {
                    RoundedRectangle(cornerRadius: Radius.md).fill(BrandColor.surfaceSunken)
                        .overlay(Text("proof.dup.noPhoto").font(.caption).foregroundStyle(BrandColor.inkMuted))
                }
            }
            .frame(height: 180)
            .clipShape(.rect(cornerRadius: Radius.md))
            HStack(spacing: Space.s1) {
                Text(amount.map { fmt.money($0, always: true) } ?? "—").font(.subheadline.weight(.semibold)).monospacedDigit()
                if let method { PaymentMark(method: method, compact: true) }
            }
            if let at { Text(fmt.dateTime(at)).font(.caption).foregroundStyle(BrandColor.inkMuted) }
            if let branch { Text(branch).font(.caption).foregroundStyle(BrandColor.inkMuted).lineLimit(1) }
            if let worker { Text(worker).font(.caption).foregroundStyle(BrandColor.inkMuted).lineLimit(1) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// One ✓/✗ row: the field, its state, what the photo says and what the sale says.
struct ProofChecklistRow: View {
    @Environment(\.fmt) private var fmt
    let row: ChecklistRow
    let detail: ProofDetailOut

    var body: some View {
        HStack(alignment: .top, spacing: Space.s3) {
            Image(systemName: symbol).foregroundStyle(color).font(.body.weight(.semibold)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Space.s1) {
                    Text(title).font(.subheadline.weight(.semibold))
                    Text(verbatim: "·").foregroundStyle(BrandColor.inkMuted)
                    Text(stateText).font(.subheadline).foregroundStyle(row.state == .fail ? BrandColor.danger : BrandColor.inkMuted)
                }
                if row.state != .skip, let pair = values {
                    Text("proof.list.vs \(pair.0) \(pair.1)").font(.caption).foregroundStyle(BrandColor.inkMuted)
                }
            }
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        switch row.state {
        case .ok: "checkmark.circle.fill"
        case .fail: "xmark.circle.fill"
        case .review: "clock"
        case .missing, .skip: "minus.circle"
        }
    }

    private var color: Color {
        switch row.state {
        case .ok: BrandColor.success
        case .fail: BrandColor.danger
        case .review: BrandColor.warning
        case .missing, .skip: BrandColor.inkMuted
        }
    }

    private var title: LocalizedStringResource {
        switch row.key {
        case .amount: "proof.list.amount"
        case .provider: "proof.list.provider"
        case .time: "proof.list.time"
        case .reference: "proof.list.reference"
        case .capture: "proof.list.capture"
        }
    }

    private var stateText: LocalizedStringResource {
        switch row.state {
        case .ok: "proof.list.ok"
        case .fail: "proof.list.fail"
        case .review: "proof.list.review"
        case .missing: "proof.list.missing"
        case .skip: "proof.list.skip"
        }
    }

    /// (photo, sale) as display strings.
    private var values: (String, String)? {
        let x = detail.extraction
        let money: (Int?) -> String = { $0.map { fmt.money($0, always: true) } ?? "—" }
        let time: (Date?) -> String = { $0.map { fmt.dateTime($0) } ?? "—" }
        switch row.key {
        case .amount: return (money(x?.amountAgorot), money(detail.amountAgorot))
        case .provider:
            return (x?.provider.map { String(localized: OpsCopy.method($0)) } ?? "—",
                    detail.method.map { String(localized: OpsCopy.method($0)) } ?? "—")
        case .time: return (time(x?.paidAt), time(detail.soldAt))
        case .reference: return x?.reference.map { (Bidi.ltr($0), "—") }
        case .capture: return (time(detail.exifAt ?? detail.capturedAt), time(detail.soldAt))
        }
    }
}

/// A file's signed link (`/api/v1/files/<id>/content?exp=…&sig=…`, relative to the office
/// host), loaded through the app's session transport and kept in memory only.
struct SignedPhoto: View {
    @Environment(AppModel.self) private var app
    let path: String
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit().clipShape(.rect(cornerRadius: Radius.md))
            } else if failed {
                Label("photo.failed", systemImage: "photo").foregroundStyle(BrandColor.inkMuted)
            } else {
                RoundedRectangle(cornerRadius: Radius.md).fill(BrandColor.surfaceSunken)
                    .frame(minHeight: 240)
                    .overlay(ProgressView())
            }
        }
        .task(id: path) {
            guard let url = URL(string: path, relativeTo: app.environment.officeWeb)?.absoluteURL else {
                failed = true
                return
            }
            if let result = try? await app.api.raw(URLRequest(url: url)), let loaded = UIImage(data: result.0) {
                image = loaded
            } else {
                failed = true
            }
        }
    }
}

// MARK: live totals

struct LiveTotalsView: View {
    @Environment(\.fmt) private var fmt
    let model: OpsModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s3) {
                if let t = model.totals {
                    HStack(spacing: Space.s3) {
                        MetricTile(title: "ops.total", value: fmt.money(t.amountAgorot), symbol: "banknote")
                        MetricTile(title: "ops.gateway", value: fmt.money(t.gatewayAgorot), symbol: "qrcode")
                    }
                    Card {
                        ForEach(model.totalsByMethod, id: \.method) { row in
                            HStack {
                                Text(OpsCopy.method(row.method))
                                Spacer()
                                if row.gatewayAgorot > 0 {
                                    Text("ops.viaQR \(fmt.money(row.gatewayAgorot))").font(.caption).foregroundStyle(BrandColor.inkMuted)
                                }
                                Text(fmt.money(row.amountAgorot, always: true)).monospacedDigit().bold()
                            }
                        }
                    }
                    if t.flagged > 0 {
                        Label("ops.flaggedToday \(t.flagged)", systemImage: "exclamationmark.triangle.fill").foregroundStyle(BrandColor.danger)
                    }
                    if !t.workers.isEmpty {
                        Text("ops.byWorker").sectionTitle()
                        ForEach(t.workers, id: \.id) { w in
                            Card(padding: Space.s3) {
                                HStack {
                                    Text(w.name ?? "—").font(.subheadline.weight(.semibold))
                                    Spacer()
                                    Text(fmt.money(w.amountAgorot)).monospacedDigit()
                                }
                                MethodStrip(byMethod: w.byMethod)
                            }
                        }
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                }
            }
            .padding(Space.s4)
        }
        .refreshable { await model.loadTotals() }
        .task {
            while !Task.isCancelled {
                await model.loadTotals()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }
}

import EponaKit
import SwiftUI

/// "אישורי תשלום" (the site's `/payments/proofs`): what waits, the bulk decision, today's money by
/// method, and the receipts by filter and stand.
struct ProofQueueView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    let model: OpsModel
    @State private var open: ProofOut?
    @State private var confirmBulk: Bulk?
    @State private var done: Done?

    private enum Bulk: String { case needsReview = "needs_review", flagged }
    private enum Done { case rechecked(Int), approved(Int) }

    var body: some View {
        SitePage(title: Text("proofs.title"), subtitle: "proofs.subtitle") {
            if let n = model.proofSummary?.toReview, n > 0 {
                ToneBadge(text: Text("proofs.badge \(n)"), tone: .danger)
            }
            WrapRow(spacing: Space.s2) {
                NavigationLink { ProofPhotosScreen() } label: { Text("photoReview.title") }
                    .buttonStyle(.brandPrimary)
                if app.session.capabilities.isOwner || app.session.capabilities.permissions.contains("payments:manage") {
                    NavigationLink { ProofSettingsScreen() } label: { Text("proofs.settings") }
                        .buttonStyle(.brandSecondary)
                }
            }
            .controlSize(.small)
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.loadProofs() } }
            }
            bulk
            LiveTotalsCard(model: model)
            ScrollView(.horizontal) {
                SiteSegments(label: "proofs.title", value: Binding(
                    get: { model.proofFilter },
                    set: { f in Task { await model.showProofs(f, branch: model.proofBranch) } }), options: [
                        (.queue, "proofs.filters.queue"), (.flagged, "proofs.filters.flagged"),
                        (.needsReview, "proofs.filters.needs_review"), (.awaitingPhoto, "proofs.filters.awaiting_photo"),
                        (.reviewed, "proofs.filters.reviewed"), (.all, "proofs.filters.all"),
                    ])
                    .fixedSize()
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            let stands = app.scope?.chain.branches ?? []
            if stands.count > 1 {
                SiteSelect(label: "orders.filter.stand", placeholder: "orders.filter.allStands", value: Binding(
                    get: { model.proofBranch },
                    set: { b in
                        Task {
                            async let list: Void = model.showProofs(model.proofFilter, branch: b)
                            async let money: Void = model.loadTotals()
                            _ = await (list, money)
                        }
                    }), options: stands.map { ($0.id, $0.name) }, none: "orders.filter.allStands")
            }
            if !model.proofsLoaded {
                if model.problem == nil { ProgressView().frame(maxWidth: .infinity, minHeight: 160) }
            } else if model.reviewQueue.isEmpty {
                EmptyState(title: "proofs.empty", message: "proofs.emptyBody", symbol: "checkmark.shield")
            } else {
                LazyVStack(spacing: Space.s3) {
                    ForEach(model.reviewQueue) { p in
                        Button { open = p } label: { ProofCard(proof: p) }.buttonStyle(.plain)
                    }
                }
            }
        }
        .refreshable { await model.loadProofs() }
        .task {
            await model.loadProofs()
            if app.scope?.chain.today == nil { await app.scope?.chain.load() }
        }
        .sheet(item: $open) { p in ProofReviewSheet(model: model, proofID: p.id) }
        .confirmationDialog(
            confirmBulk == .flagged ? "proof.bulk.confirmFlaggedTitle" : "proof.bulk.confirmTitle",
            isPresented: Binding(get: { confirmBulk != nil }, set: { if !$0 { confirmBulk = nil } }),
            titleVisibility: .visible,
            presenting: confirmBulk
        ) { scope in
            Button("proof.bulk.confirm") {
                Task { done = await model.approveAllProofs(status: scope.rawValue, note: nil).map(Done.approved) }
            }
            Button("proof.bulk.cancel", role: .cancel) {}
        } message: { scope in
            Text(scope == .flagged ? "proof.bulk.confirmFlaggedBody" : "proof.bulk.confirmBody")
        }
    }

    /// `.pp-bulk`.
    @ViewBuilder
    private var bulk: some View {
        if let s = model.proofSummary, s.toReview > 0 {
            VStack(alignment: .leading, spacing: Space.s3) {
                Text("proofs.bulkTitle \(s.toReview)").font(.display(18, relativeTo: .headline)).foregroundStyle(BrandColor.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("proof.bulk.body").font(.sans(16)).foregroundStyle(BrandColor.inkMuted)
                WrapRow(spacing: Space.s2) {
                    Button { Task { done = await model.recheckProofs().map(Done.rechecked) } } label: {
                        Label("proof.bulk.recheck", icon: "arrow.clockwise")
                    }
                    .buttonStyle(.brandSecondary)
                    if s.needsReview > 0 {
                        Button { confirmBulk = .needsReview } label: {
                            Label("proof.bulk.approveReview \(s.needsReview)", icon: "checkmark.circle")
                        }
                        .buttonStyle(.brandPrimary)
                    }
                    if s.flagged > 0 {
                        Button("proof.bulk.approveFlagged \(s.flagged)") { confirmBulk = .flagged }
                            .buttonStyle(.brandGhost)
                    }
                }
                .disabled(model.busy)
                if model.busy { ProgressView() }
            }
            .brandSection()
        }
        switch done {
        case .rechecked(let n): NoticeBannerText(text: Text("proofs.recheckDone \(n)"))
        case .approved(let n): NoticeBannerText(text: Text("proofs.bulkDone \(n)"))
        case nil: EmptyView()
        }
    }
}

/// One receipt as the site's phone table shows it: its state, then a line per fact.
private struct ProofCard: View {
    @Environment(\.fmt) private var fmt
    let proof: ProofOut

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            status
            line("proofs.reasons") { reason }
            line("proofs.amount") { Text(verbatim: proof.amountAgorot.map { fmt.money($0) } ?? "—").monospacedDigit() }
            line("proofs.method") {
                if let method = proof.method { PaymentMark(method: method, compact: true) } else { Text(verbatim: "—") }
            }
            line("proofs.branch") { Text(verbatim: proof.branchName ?? "—") }
            line("proofs.worker") { Text(verbatim: proof.workerName ?? "—") }
            line("proofs.time") { Text(verbatim: fmt.dateTime(proof.soldAt ?? proof.createdAt)) }
        }
        .brandSection()
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private var status: some View {
        switch (proof.review, proof.status) {
        case (.approved, _): ToneBadge(text: Text("proofs.status.approved"), tone: .success)
        case (.rejected, _): ToneBadge(text: Text("proofs.status.rejected"), tone: .danger)
        case (_, .verified): ToneBadge(text: Text("proofs.status.autoVerified"), tone: .success)
        case (_, .flagged): ToneBadge(text: Text("proofs.status.flagged"), tone: .danger)
        case (_, .needsReview): ToneBadge(text: Text("proofs.status.needs_review"), tone: .warning)
        case (_, .awaitingPhoto): ToneBadge(text: Text("proofs.status.awaiting_photo"), tone: .neutral)
        default: ToneBadge(text: Text("proofs.status.processing"), tone: .neutral)
        }
    }

    @ViewBuilder
    private var reason: some View {
        if let dup = proof.duplicateOf {
            DuplicateHeadline(duplicate: dup)
        } else if let first = proof.reasons.first(where: { $0.severity != .info }) {
            Text(OpsCopy.reason(first.code))
        } else {
            Text(verbatim: "—")
        }
    }

    private func line<Value: View>(_ label: LocalizedStringKey, @ViewBuilder value: () -> Value) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s3) {
            Text(label).font(.sans(14, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
            Spacer(minLength: 0)
            value().font(.sans(15, relativeTo: .subheadline)).foregroundStyle(BrandColor.ink).multilineTextAlignment(.trailing)
        }
    }
}

/// "קופה היום לפי אמצעי תשלום" (the site's `LiveTotalsCard`), refreshed every 30 seconds.
struct LiveTotalsCard: View {
    @Environment(\.fmt) private var fmt
    let model: OpsModel

    var body: some View {
        SiteCard(title: "takings.title", subtitle: "takings.live") {
            if let t = model.totals {
                if t.count == 0 {
                    Text("takings.empty").font(.sans(16)).foregroundStyle(BrandColor.inkMuted)
                } else {
                    totals(t)
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 160)
            }
        }
        .task {
            while !Task.isCancelled {
                await model.loadTotals()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    @ViewBuilder
    private func totals(_ t: LiveTotalsOut) -> some View {
        WrapRow(spacing: Space.s4) {
            VStack(alignment: .leading, spacing: 0) {
                caption("takings.total")
                Text(verbatim: fmt.money(t.amountAgorot)).font(.display(32, relativeTo: .largeTitle)).monospacedDigit()
                    .foregroundStyle(BrandColor.ink).lineLimit(1).minimumScaleFactor(0.6)
                caption("takings.count \(t.count)")
            }
            VStack(alignment: .leading, spacing: 0) {
                caption("takings.gateway")
                Text(verbatim: fmt.money(t.gatewayAgorot)).font(.display(22, relativeTo: .title2)).monospacedDigit()
                    .foregroundStyle(BrandColor.meadow)
            }
            if t.flagged > 0 { ToneBadge(text: Text("takings.flagged \(t.flagged)"), tone: .danger) }
        }
        VStack(spacing: Space.s2) {
            ForEach(Array(t.methods.enumerated()), id: \.offset) { _, m in
                HStack(spacing: Space.s3) {
                    HStack(spacing: Space.s1) {
                        PaymentMark(method: m.method, style: .icon, decorative: true)
                        Text(OpsCopy.method(m.method)).font(.sans(15, relativeTo: .subheadline)).foregroundStyle(BrandColor.ink)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    bar(share: t.amountAgorot > 0 ? Double(m.amountAgorot) / Double(t.amountAgorot) : 0,
                        color: m.channel == "gateway" ? BrandColor.meadow : BrandColor.inkMuted)
                    Text(verbatim: fmt.money(m.amountAgorot)).font(.sans(15, relativeTo: .subheadline)).monospacedDigit()
                        .foregroundStyle(BrandColor.ink)
                        .fixedSize()
                }
                .accessibilityElement(children: .combine)
            }
        }
        group("takings.byBranch", t.branches, fallback: Text(verbatim: "—"))
        group("takings.byWorker", t.workers, fallback: Text("takings.noWorker"))
    }

    private func caption(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
    }

    private func bar(share: Double, color: Color) -> some View {
        GeometryReader { box in
            Capsule().fill(BrandColor.surfaceSunken)
                .overlay(alignment: .leading) {
                    Capsule().fill(color).frame(width: box.size.width * min(max(share, 0), 1))
                }
        }
        .frame(height: 10)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func group(_ title: LocalizedStringKey, _ rows: [GroupTotalOut], fallback: Text) -> some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: Space.s1) {
                Text(title).font(.sansSemibold(14, relativeTo: .footnote)).foregroundStyle(BrandColor.ink)
                    .accessibilityAddTraits(.isHeader)
                ForEach(Array(rows.prefix(8).enumerated()), id: \.offset) { _, g in
                    HStack(spacing: Space.s3) {
                        g.name.map { Text(verbatim: $0) } ?? fallback
                        Spacer(minLength: 0)
                        Text(verbatim: fmt.money(g.amountAgorot)).monospacedDigit()
                    }
                    .font(.sans(15, relativeTo: .subheadline)).foregroundStyle(BrandColor.ink)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

struct ProofPhotosScreen: View {
    @Environment(AppModel.self) private var app
    @State private var model: ProofPhotosModel?

    var body: some View {
        Group {
            if let model { ProofPhotosView(model: model) } else { ProgressView() }
        }
        .onAppear { if model == nil { model = ProofPhotosModel(api: app.api) } }
    }
}

/// "בדיקת צילומי ביט" (the site's `/payments/proofs/review`).
private struct ProofPhotosView: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: ProofPhotosModel

    var body: some View {
        SitePage(title: Text("photoReview.title"), subtitle: "photoReview.subtitle") {
            HStack(alignment: .top, spacing: Space.s3) {
                SiteDay(label: "photoReview.day", day: Binding(get: { model.day }, set: { d in Task { await model.show(day: d) } }))
                SiteSelect(label: "photoReview.worker", placeholder: "photoReview.allWorkers", value: $model.worker,
                           options: model.workers, none: "photoReview.allWorkers")
            }
            Toggle("photoReview.onlyOpen", isOn: $model.onlyOpen).font(.sans(16)).tint(BrandColor.meadow)
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load(); await model.loadDetail() } }
            }
            if model.all == nil {
                if model.problem == nil { ProgressView().frame(maxWidth: .infinity, minHeight: 320) }
            } else if let p = model.proof {
                card(p)
            } else {
                EmptyState(title: "photoReview.empty", message: "photoReview.emptyHint", symbol: "photo")
            }
        }
        .refreshable { await model.load() }
        .task { await model.load() }
        .task(id: model.proof?.id) { await model.loadDetail() }
    }

    private func card(_ p: ProofOut) -> some View {
        let detail = model.detail?.id == p.id ? model.detail : nil
        let read = detail?.extraction
        let short = read?.amountAgorot.map { $0 < (p.amountAgorot ?? 0) } ?? false
        let faults = p.reasons.filter { $0.severity != .info }
        return VStack(alignment: .leading, spacing: Space.s3) {
            HStack {
                step("photoReview.prev", "chevron.backward", by: -1).disabled(model.index == 0)
                Spacer()
                Text("photoReview.count \(model.index + 1) \(model.shown.count)")
                    .font(.sansSemibold(14, relativeTo: .footnote)).monospacedDigit().foregroundStyle(BrandColor.ink)
                Spacer()
                step("photoReview.next", "chevron.forward", by: 1).disabled(model.index >= model.shown.count - 1)
            }
            WrapRow(spacing: Space.s2) {
                PaymentMark(method: p.method, compact: true)
                Text(verbatim: p.workerName ?? "—").font(.sansSemibold(14, relativeTo: .footnote)).foregroundStyle(BrandColor.ink)
                Text(verbatim: "\(p.branchName ?? "") · \(p.soldAt.map { fmt.clock($0) } ?? "—")")
                    .font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
                verdict(ProofPhotosModel.verdict(p))
            }
            if let path = detail?.photoUrl {
                SignedPhoto(path: path).frame(maxWidth: .infinity)
            } else {
                RoundedRectangle(cornerRadius: Radius.lg).fill(BrandColor.surfaceSunken).frame(height: 360)
                    .overlay { if detail == nil { ProgressView() } else { Text("ops.photoChecking").foregroundStyle(BrandColor.inkMuted) } }
            }
            Grid(alignment: .topLeading, horizontalSpacing: Space.s3, verticalSpacing: Space.s3) {
                GridRow {
                    fact("photoReview.onSale", p.amountAgorot.map { fmt.money($0) } ?? "—")
                    fact("photoReview.onReceipt", read?.amountAgorot.map { fmt.money($0) } ?? "—", bad: short)
                }
                GridRow {
                    fact("photoReview.sentTo", read?.recipientPhone.map { PhoneText.format($0) } ?? read?.recipientName ?? "—")
                    fact("photoReview.paidAt", read?.paidAt.map { fmt.clock($0) } ?? "—")
                }
            }
            if !faults.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("photoReview.problem").font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
                    Text(verbatim: faults.map { String(localized: OpsCopy.reason($0.code)) }.joined(separator: " · "))
                        .font(.sansBold(16)).foregroundStyle(BrandColor.danger)
                }
            }
            HStack(spacing: Space.s2) {
                Button { Task { await model.decide(.rejected, on: p, note: String(localized: "photoReview.noteNotOk")) } } label: {
                    Label("photoReview.notOk", icon: "xmark.circle").frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.brandSecondary)
                .disabled(model.busy || p.review == .rejected)
                Button { Task { await model.decide(.approved, on: p, note: String(localized: "photoReview.noteOk")) } } label: {
                    Label("photoReview.ok", icon: "checkmark.circle").frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.brandPrimary)
                .disabled(model.busy || p.review == .approved || p.status == .processing)
            }
        }
        .brandSection()
    }

    private func step(_ label: LocalizedStringKey, _ icon: String, by step: Int) -> some View {
        Button { model.move(step) } label: { Image(systemName: icon).frame(width: 44, height: 44).contentShape(.rect) }
            .buttonStyle(.plain)
            .foregroundStyle(BrandColor.meadow)
            .accessibilityLabel(Text(label))
    }

    private func fact(_ label: LocalizedStringKey, _ value: String, bad: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
            Text(verbatim: value).font(.sansBold(18, relativeTo: .headline)).monospacedDigit()
                .foregroundStyle(bad ? BrandColor.danger : BrandColor.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func verdict(_ v: ProofPhotosModel.Verdict) -> ToneBadge {
        switch v {
        case .ok: ToneBadge(text: Text("photoReview.verdict.ok"), tone: .success)
        case .notOk: ToneBadge(text: Text("photoReview.verdict.notOk"), tone: .danger)
        case .auto: ToneBadge(text: Text("photoReview.verdict.auto"), tone: .info)
        case .fault: ToneBadge(text: Text("photoReview.verdict.fault"), tone: .danger)
        case .waiting: ToneBadge(text: Text("photoReview.verdict.waiting"), tone: .neutral)
        }
    }
}

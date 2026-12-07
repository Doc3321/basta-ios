import EponaKit
import SwiftUI

/// Keeps the screen's model for its life (the presenting screen re-renders while it polls).
struct StockReportsScreen: View {
    @Environment(AppModel.self) private var app

    var body: some View { StockReportsHost(api: app.api) }
}

private struct StockReportsHost: View {
    @State private var model: StockReportsModel

    init(api: APIClient) { _model = State(initialValue: StockReportsModel(api: api)) }

    var body: some View { StockReportsView(model: model) }
}

/// "דיווחי מלאי" (the web's `/ops/stock-reports`, `supply:manage`): what employees reported as
/// damaged, returned or short. Their stock changes only when a manager approves here
/// ("אישור – להוריד מהמלאי"); "לא מאשר" keeps it theirs. Read again every 30 s while open.
struct StockReportsView: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: StockReportsModel

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s4) {
                Text("stock.reports.subtitle")
                    .font(.subheadline)
                    .foregroundStyle(BrandColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                Picker("stock.reports.filter", selection: $model.status) {
                    ForEach(StallReviewStatus.filters, id: \.self) { s in
                        Text(StockReportCopy.status(s)).tag(s)
                    }
                }
                .pickerStyle(.segmented)
                if let decided = model.decided {
                    NoticeBanner(text: decided ? LocalizedStringResource("stock.reports.approved") : LocalizedStringResource("stock.reports.rejected"))
                        .task(id: decided) {
                            try? await Task.sleep(for: NoticeTiming.dwell)
                            model.decided = nil
                        }
                }
                if let problem = model.problem {
                    ProblemBanner(error: problem) { Task { await model.load() } }
                }
                if let reports = model.reports {
                    if reports.isEmpty {
                        empty
                    }
                    ForEach(reports) { r in
                        StockReportRow(model: model, report: r, locale: locale)
                    }
                } else if model.problem == nil {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 160)
                }
            }
            .padding(.horizontal, Space.s4)
            .padding(.bottom, Space.s12)
        }
        .background(Backdrop())
        .navigationTitle(Text("stock.reports.title"))
        .refreshable { await model.load() }
        .task(id: model.status) {
            while !Task.isCancelled {
                await model.load()
                try? await Task.sleep(for: .seconds(30))
            }
        }
        .sensoryFeedback(.success, trigger: model.decided == true)
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Label(model.status == .pending ? LocalizedStringKey("stock.reports.nonePending") : LocalizedStringKey("stock.reports.none"),
                  systemImage: "checklist.checked")
                .font(.headline)
                .foregroundStyle(BrandColor.ink)
            if model.status == .pending {
                Text("stock.reports.emptyBody")
                    .font(.subheadline)
                    .foregroundStyle(BrandColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Space.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
    }
}

/// One report: the product's photo, "פגום: 3 ורדים", who · stand · time, the reason, the
/// employee's note and photo, then (waiting) a note and approve / reject.
private struct StockReportRow: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: StockReportsModel
    let report: StockReportOut
    let locale: String

    var body: some View {
        let r = report
        let name = r.product(locale: locale)
        Card {
            HStack(alignment: .top, spacing: Space.s3) {
                ProductThumb(name: name, path: r.productPhotoUrl, size: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(StockReportCopy.title(r.kind, quantity: r.quantity, name: name))
                        .font(.body.weight(.semibold))
                        .foregroundStyle(BrandColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("stock.reports.by \(r.workerName) \(r.branchName) \(fmt.clock(r.createdAt))")
                        .font(.caption)
                        .foregroundStyle(BrandColor.inkMuted)
                }
                Spacer(minLength: 0)
                if r.status != .pending {
                    ToneBadge(text: Text(StockReportCopy.status(r.status)), tone: r.status == .approved ? .success : .neutral)
                }
            }
            .accessibilityElement(children: .combine)
            if let reason = r.reason, !reason.isEmpty {
                Text("stock.reports.reason \(String(localized: StockReportCopy.reason(reason)))")
                    .font(.subheadline)
                    .foregroundStyle(BrandColor.ink)
            }
            if let note = r.note, !note.isEmpty {
                Text(verbatim: "“\(note)”").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
            }
            if let photo = r.photoUrl {
                SignedPhoto(path: photo)
                    .frame(maxHeight: 240)
                    .accessibilityLabel(Text("stock.reports.photo"))
            }
            if let note = r.decisionNote, !note.isEmpty {
                Text(verbatim: note).font(.caption).foregroundStyle(BrandColor.inkMuted)
            }
            if r.status == .pending {
                TextField("stock.reports.noteLabel", text: Binding(
                    get: { model.notes[r.id] ?? "" },
                    set: { model.notes[r.id] = String($0.prefix(300)) }), axis: .vertical)
                    .lineLimit(1...3)
                    .padding(Space.s3)
                    .background(BrandColor.surfaceSunken, in: .rect(cornerRadius: Radius.md))
                HStack(spacing: Space.s2) {
                    Button {
                        Task { await model.decide(r, approve: true) }
                    } label: {
                        HStack(spacing: Space.s1) {
                            if model.deciding == r.id { ProgressView() }
                            Label("stock.reports.approve", systemImage: "checkmark")
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(BrandColor.meadow)
                    Button {
                        Task { await model.decide(r, approve: false) }
                    } label: {
                        Label("stock.reports.reject", systemImage: "xmark")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.glass)
                }
                .disabled(model.deciding != nil)
                Text("stock.reports.hint").font(.caption).foregroundStyle(BrandColor.inkMuted)
            }
            if let problem = model.rowProblems[r.id] {
                ProblemBanner(error: problem)
            }
        }
    }
}

/// "דיווחי מלאי" with the number waiting (the Stock tab's quick actions; read every minute while
/// shown, like the web's stock hub).
struct StockReportsActionRow: View {
    @Environment(AppModel.self) private var app
    @State private var model: StockReportsModel?

    var body: some View {
        StockActionRow(title: "stock.reports.title", detail: "stock.reports.detail", symbol: "checklist",
                       color: AccentHue.teal.color, badge: model?.pendingCount ?? 0)
            .task {
                if model == nil { model = StockReportsModel(api: app.api) }
                while !Task.isCancelled {
                    await model?.loadPendingCount()
                    try? await Task.sleep(for: .seconds(60))
                }
            }
    }
}

/// "דיווחי מלאי" as a More row, with the number waiting.
struct StockReportsMoreLabel: View {
    @Environment(AppModel.self) private var app
    @State private var model: StockReportsModel?

    var body: some View {
        HStack {
            Label("stock.reports.title", systemImage: "checklist")
            Spacer()
            if let n = model?.pendingCount, n > 0 {
                Text(String(n))
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(BrandColor.gallop, in: .capsule)
                    .foregroundStyle(BrandColor.onGallop)
                    .accessibilityLabel(Text("stock.reports.waiting \(n)"))
            }
        }
        .task {
            if model == nil { model = StockReportsModel(api: app.api) }
            await model?.loadPendingCount()
        }
    }
}

/// The fixed words of the stock reports (one literal key per value, so the catalog check sees
/// every one).
enum StockReportCopy {
    static func status(_ s: StallReviewStatus) -> LocalizedStringResource {
        switch s {
        case .pending, .unknown: "stock.reports.status.pending"
        case .approved: "stock.reports.status.approved"
        case .rejected: "stock.reports.status.rejected"
        }
    }

    static func title(_ kind: StockReportKind, quantity: Int, name: String) -> LocalizedStringResource {
        switch kind {
        case .waste, .unknown: "stock.reports.kind.waste \(quantity) \(name)"
        case .returned: "stock.reports.kind.returned \(quantity) \(name)"
        case .short: "stock.reports.kind.short \(quantity) \(name)"
        }
    }

    static func reason(_ reason: String) -> LocalizedStringResource {
        switch reason {
        case "wilted": "stock.reports.reasons.wilted"
        case "broken": "stock.reports.reasons.broken"
        case "damaged": "stock.reports.reasons.damaged"
        case "stolen": "stock.reports.reasons.stolen"
        case "short_delivery": "stock.reports.reasons.short_delivery"
        default: "stock.reports.reasons.other"
        }
    }
}

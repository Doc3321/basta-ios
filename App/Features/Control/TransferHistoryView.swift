import EponaKit
import SwiftUI

/// "היסטוריית העברות" (the web's `/ops/transfers/history`): every transfer of today, newest
/// first, what moved from where to where and who approved it. A transfer tapped by mistake is
/// undone with "בטל העברה" and the stock goes back exactly where it came from, while the receiving
/// stand still holds it (`POST /v1/stall-ops/transfers/{id}/undo`).
struct TransferHistoryView: View {
    @Environment(AppModel.self) private var app

    var body: some View { TransferHistoryHost(api: app.api) }
}

private struct TransferHistoryHost: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @State private var model: TransferHistoryModel
    @State private var confirming: TransferHistoryOut?
    @State private var undoneNotice = false

    init(api: APIClient) { _model = State(initialValue: TransferHistoryModel(api: api)) }

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        SitePage(title: Text("control.transferHistory.title"), subtitle: "control.transferHistory.subtitle") {
            if let problem = model.undoProblem ?? model.problem {
                ProblemBanner(error: problem)
            }
            if undoneNotice {
                NoticeBanner(text: "control.transferHistory.undoneToast")
                    .task {
                        try? await Task.sleep(for: .seconds(4))
                        undoneNotice = false
                    }
            }
            if let list = model.list {
                let rows = list.transfers ?? []
                if rows.isEmpty {
                    EmptyState(title: "control.transferHistory.empty", message: nil, symbol: "arrow.left.arrow.right")
                } else {
                    Text("control.transferHistory.summary \(rows.count) \(list.movedUnits ?? 0)")
                        .font(.sans(13, relativeTo: .footnote)).monospacedDigit().foregroundStyle(BrandColor.inkMuted)
                    VStack(spacing: Space.s2) {
                        ForEach(rows) { row in
                            TransferHistoryRow(row: row, busy: model.busy) { confirming = row }
                        }
                    }
                }
            } else if model.problem == nil {
                ProgressView().frame(maxWidth: .infinity, minHeight: 120)
            }
        }
        .refreshable { await model.load() }
        .task {
            while !Task.isCancelled {
                await model.load()
                try? await Task.sleep(for: .seconds(30))
            }
        }
        .confirmationDialog(
            Text("control.transferHistory.confirmTitle"),
            isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
            titleVisibility: .visible
        ) {
            Button("control.transferHistory.confirmUndo", role: .destructive) {
                if let row = confirming { Task { await undo(row) } }
                confirming = nil
            }
            Button("control.transferHistory.keep", role: .cancel) { confirming = nil }
        } message: {
            if let t = confirming?.transfer {
                Text("control.transferHistory.confirmBody \(t.quantity) \(t.product(locale: locale)) \(Place.name(.from, t.toName, locale: locale)) \(Place.name(.to, t.fromName, locale: locale))")
            }
        }
    }

    private func undo(_ row: TransferHistoryOut) async {
        undoneNotice = false
        guard await model.undo(row) else { return }
        undoneNotice = true
        await app.scope?.control.load()
    }
}

/// One transfer of the day: the move, its status and source, when and who, and "בטל העברה" or
/// why it can't be undone any more.
struct TransferHistoryRow: View {
    @Environment(\.fmt) private var fmt
    let row: TransferHistoryOut
    let busy: Bool
    let undo: () -> Void

    private var locale: String { AppLocale.current.rawValue }
    private var t: StandTransferOut { row.transfer }
    private var undone: Bool { t.status == .undone }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack(alignment: .top, spacing: Space.s3) {
                ProductThumb(name: t.product(locale: locale), path: t.photoUrl, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text("control.pendingLine \(t.quantity) \(t.product(locale: locale)) \(Place.name(.from, t.fromName, locale: locale)) \(Place.name(.to, t.toName, locale: locale))")
                        .font(.sansBold(16))
                        .foregroundStyle(undone ? BrandColor.inkMuted : BrandColor.ink)
                        .strikethrough(undone)
                    WrapRow(spacing: Space.s2) {
                        ToneBadge(text: statusText, tone: t.status == .accepted ? .success : (t.status == .pending ? .warning : .neutral))
                        Text(sourceText).font(.caption).foregroundStyle(BrandColor.inkMuted)
                        Text(verbatim: fmt.clock(t.decidedAt ?? t.createdAt))
                            .font(.caption).monospacedDigit().foregroundStyle(BrandColor.inkMuted)
                    }
                    if let by = row.decidedByName, !by.isEmpty {
                        Text("control.transferHistory.by \(by)").font(.caption).foregroundStyle(BrandColor.inkMuted)
                    }
                    if let at = row.undoneAt {
                        Text("control.transferHistory.undoneAt \(fmt.clock(at)) \(row.undoneByName ?? "")")
                            .font(.caption).foregroundStyle(BrandColor.inkMuted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if row.canUndo == true {
                Button(role: .destructive, action: undo) {
                    Label("control.transferHistory.undo", icon: "arrow.uturn.backward")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.brandSecondary)
                .disabled(busy)
            } else if t.status == .accepted, let why = blockerText {
                Text(why).font(.caption).foregroundStyle(BrandColor.inkMuted)
            }
        }
        .padding(Space.s3)
        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.md))
        .opacity(undone ? 0.75 : 1)
    }

    private var statusText: Text {
        switch t.status {
        case .accepted: Text("control.transferHistory.status.moved")
        case .undone: Text("control.transferHistory.status.undone")
        case .pending: Text("control.transferHistory.status.waiting")
        default: Text("control.transferHistory.status.cancelled")
        }
    }

    private var sourceText: LocalizedStringKey {
        switch t.source {
        case "manual": "control.transferHistory.source.manual"
        case "request": "control.transferHistory.source.request"
        case "auto": "control.transferHistory.source.auto"
        default: "control.transferHistory.source.suggestion"
        }
    }

    private var blockerText: LocalizedStringKey? {
        switch row.undoBlocker {
        case "late": "control.transferHistory.blocked.late"
        case "closed": "control.transferHistory.blocked.closed"
        case "sold": "control.transferHistory.blocked.sold"
        case "scope", "role": "control.transferHistory.blocked.scope"
        default: nil
        }
    }
}

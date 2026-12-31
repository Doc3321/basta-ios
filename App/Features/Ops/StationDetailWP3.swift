import EponaKit
import SwiftUI

/// The live board's drawer for one employee at one stand (the web's `OpsBoard.tsx::RowDetail`):
/// sales, expected cash and discounts from the row, then the station of the day
/// (`GET /v1/stall-ops/stations/{id}`): supplied / sold / left per product and the ledger, and the
/// worker's own screens (read-only) for `ops:manage`.
struct StationDetailSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let row: BoardRow
    @State private var model: StationDetailModel?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: Space.s3) {
                        MetricTile(title: "ops.sales", value: fmtMoney(row.salesAgorot), symbol: "banknote")
                        MetricTile(title: "ops.cashExpected", value: fmtMoney(row.cashExpectedAgorot), symbol: "tray.full")
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    MetricTile(title: "ops.station.discounts", value: fmtMoney(row.discountsAgorot), symbol: "tag")
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                if app.session.capabilities.isOwner || app.session.capabilities.manageOps {
                    Section {
                        NavigationLink {
                            WorkerPreviewLinkScreen(workerID: row.workerId)
                        } label: {
                            Label("ops.station.preview", icon: "eye")
                        }
                    }
                }
                if row.stationId == nil {
                    soldToday
                } else if let model {
                    stationSections(model)
                } else {
                    Section { ProgressView().frame(maxWidth: .infinity) }
                }
            }
            .siteGround()
            .navigationTitle(Text(verbatim: row.workerName + " · " + row.branchName))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.close", systemImage: "xmark") { dismiss() }
                }
            }
            .refreshable { await model?.load() }
            .task {
                guard model == nil, let id = row.stationId else { return }
                let m = StationDetailModel(api: app.api, stationID: id)
                model = m
                await m.load()
            }
        }
        .presentationDetents([.medium, .large])
    }

    @Environment(\.fmt) private var fmt

    private func fmtMoney(_ agorot: Int) -> String { fmt.money(agorot) }

    /// Without a station yet (nothing handed out today): what the board row counted.
    private var soldToday: some View {
        Section("ops.station.soldToday") {
            if row.products.isEmpty {
                Text("ops.station.noLedger").foregroundStyle(BrandColor.inkMuted)
            }
            ForEach(row.products, id: \.name) { p in
                HStack {
                    Text(verbatim: p.name)
                    Spacer()
                    Text(String(p.quantity)).monospacedDigit().bold()
                }
            }
        }
    }

    @ViewBuilder
    private func stationSections(_ m: StationDetailModel) -> some View {
        if let problem = m.problem {
            Section { ProblemBanner(error: problem) { Task { await m.load() } } }
        }
        if let d = m.detail {
            Section {
                HStack(spacing: Space.s3) {
                    MetricTile(title: "station.supplied", value: String(d.supplied), symbol: "shippingbox")
                    MetricTile(title: "station.sold", value: String(d.sold), symbol: "cart")
                    MetricTile(title: "station.left", value: String(d.left), symbol: "tray")
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            Section("ops.station.products") {
                if d.products.isEmpty {
                    Text("ops.station.noProducts").foregroundStyle(BrandColor.inkMuted)
                }
                ForEach(d.products) { p in productRow(p) }
            }
            Section("ops.station.ledger") {
                if m.ledger.isEmpty {
                    Text("ops.station.noLedger").foregroundStyle(BrandColor.inkMuted)
                }
                ForEach(m.ledger) { e in ledgerRow(e) }
            }
        } else if m.problem == nil {
            Section { ProgressView().frame(maxWidth: .infinity) }
        }
    }

    private func productRow(_ p: StationProductOut) -> some View {
        let name = fmt.locale == .en && !p.nameEn.isEmpty ? p.nameEn : p.nameHe
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: name)
                Text("ops.station.line \(p.supplied) \(p.sold)").font(.caption).foregroundStyle(BrandColor.inkMuted)
            }
            Spacer()
            Text("ops.left \(p.expected) \(p.supplied)").font(.subheadline.weight(.semibold)).monospacedDigit()
            if let missing = p.missing, missing > 0 {
                ToneBadge(text: Text("close.missingTotal \(missing)"), tone: .danger)
            }
        }
    }

    private func ledgerRow(_ e: LedgerEntryOut) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s3) {
            Text(fmt.clock(e.createdAt)).font(.caption).monospacedDigit().foregroundStyle(BrandColor.inkMuted)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Space.s1) {
                    Text(Self.kind(e.kind)).font(.subheadline.weight(.semibold))
                    Text(verbatim: "· " + e.productName).font(.subheadline)
                }
                if let reason = e.reason, !reason.isEmpty {
                    Text(verbatim: reason).font(.caption).foregroundStyle(BrandColor.inkMuted)
                }
                if let note = e.note, !note.isEmpty {
                    Text(verbatim: note).font(.caption).foregroundStyle(BrandColor.inkMuted)
                }
            }
            Spacer()
            if e.hasPhoto {
                BrandIcon("photo").font(.caption).foregroundStyle(BrandColor.inkMuted)
                    .accessibilityLabel(Text("ops.station.hasPhoto"))
            }
            Text(String(e.quantity)).monospacedDigit().bold()
        }
    }

    static func kind(_ key: String) -> LocalizedStringResource {
        switch key {
        case "issued": "ops.kind.issued"
        case "received": "ops.kind.received"
        case "transfer_in": "ops.kind.transferIn"
        case "transfer_out": "ops.kind.transferOut"
        case "returned": "ops.kind.returned"
        case "waste": "ops.kind.waste"
        case "sold": "ops.kind.sold"
        case "counted": "ops.kind.counted"
        case "handover_in": "ops.kind.handoverIn"
        case "handover_out": "ops.kind.handoverOut"
        case "handover_gap": "ops.kind.handoverGap"
        default: "ops.kind.other"
        }
    }
}

import EponaKit
import SwiftUI

// "הכי נמכרים" (the web's `OpsRankings.tsx` and `MyPerformance.tsx`): the managers' best sellers
// by product, type or category under the rankings, and the employee's own on Me.

/// Under the rankings (`ops:read`): the period and stand follow the rankings, "לפי" picks
/// product / type / category; units and revenue per row.
struct OpsBestSellersCard: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    let period: StallPeriod
    let branch: UUID?
    @State private var model: BestSellersModel?

    var body: some View {
        SiteCard(title: "ops.best.title") {
            if let model {
                SiteSegments(label: "ops.best.groupBy", value: Binding(get: { model.groupBy }, set: { model.groupBy = $0 }),
                             options: [(.product, "ops.best.group.product"), (.kind, "ops.best.group.kind"),
                                       (.category, "ops.best.group.category")])
                if let problem = model.problem {
                    ProblemBanner(error: problem) { Task { await model.load() } }
                }
                if let data = model.data {
                    if data.rows.isEmpty {
                        Text("ops.best.noSales").font(.sans(16)).foregroundStyle(BrandColor.inkMuted)
                    }
                    ForEach(Array(data.rows.enumerated()), id: \.element.id) { i, row in
                        HStack(spacing: Space.s3) {
                            RankNumber(rank: i + 1)
                            Text(verbatim: row.name).font(.sansSemibold(16)).frame(maxWidth: .infinity, alignment: .leading)
                            Text("ws.perf.units \(String(row.quantity))").monospacedDigit()
                            Text(verbatim: fmt.money(row.revenueAgorot)).monospacedDigit()
                        }
                        .font(.sans(16)).foregroundStyle(BrandColor.ink)
                        .frame(minHeight: 44)
                        .accessibilityElement(children: .combine)
                    }
                } else if model.problem == nil {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 88)
                }
            }
        }
        .task(id: "\(period.rawValue)/\((model?.groupBy ?? .product).rawValue)/\(branch?.uuidString ?? "")") {
            let m = model ?? BestSellersModel(api: app.api, scope: .business)
            if model == nil { model = m }
            m.period = period
            m.branch = branch
            await m.load()
        }
    }
}

/// "הכי נמכרים אצלי" on Me (the employee's own sales, by product).
struct MyBestSellersCard: View {
    @Environment(AppModel.self) private var app
    let period: StallPeriod
    @State private var model: BestSellersModel?

    var body: some View {
        SiteCard(title: "ws.perf.best") {
            if let model {
                if let problem = model.problem {
                    ProblemBanner(error: problem) { Task { await model.load() } }
                }
                if let data = model.data {
                    if data.rows.isEmpty {
                        Text("ws.perf.noSales").font(.sans(16)).foregroundStyle(BrandColor.inkMuted)
                    }
                    ForEach(data.rows) { row in
                        HStack {
                            Text(verbatim: row.name)
                            Spacer(minLength: Space.s2)
                            Text("ws.perf.units \(String(row.quantity))").monospacedDigit()
                        }
                        .font(.sans(16)).foregroundStyle(BrandColor.ink)
                        .frame(minHeight: 44)
                        .accessibilityElement(children: .combine)
                    }
                } else if model.problem == nil {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 60)
                }
            }
        }
        .task(id: period) {
            let m = model ?? BestSellersModel(api: app.api, scope: .mine)
            if model == nil { model = m }
            m.period = period
            await m.load()
        }
    }
}

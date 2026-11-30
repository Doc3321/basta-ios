import EponaKit
import SwiftUI

// "הכי נמכרים" (the web's `OpsRankings.tsx` and `MyPerformance.tsx`): the managers' best sellers
// by product, type or category under the rankings, and the employee's own on Me.

/// Under the rankings (`ops:read`): the period follows the rankings' picker, "לפי" picks
/// product / type / category; units and revenue per row.
struct OpsBestSellersSection: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    let period: StallPeriod
    @State private var model: BestSellersModel?

    var body: some View {
        Section {
            if let model {
                Picker("ops.best.groupBy", selection: Binding(get: { model.groupBy }, set: { model.groupBy = $0 })) {
                    ForEach(BestSellersGroup.choices, id: \.self) { g in
                        Text(Self.groupTitle(g)).tag(g)
                    }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                if let problem = model.problem {
                    ProblemBanner(error: problem) { Task { await model.load() } }
                        .listRowBackground(Color.clear)
                }
                if let data = model.data {
                    if data.rows.isEmpty {
                        Text("ops.best.noSales").foregroundStyle(BrandColor.inkMuted)
                    }
                    ForEach(Array(data.rows.enumerated()), id: \.element.id) { i, row in
                        BestSellerRowView(rank: i + 1, row: row, showRevenue: true)
                    }
                } else if model.problem == nil {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 88)
                }
            }
        } header: {
            // The load hangs on the header (always there), not on the Section's rows.
            Text("ops.best.title")
                .task(id: "\(period.rawValue)/\((model?.groupBy ?? .product).rawValue)") {
                    let m = model ?? BestSellersModel(api: app.api, scope: .business)
                    if model == nil { model = m }
                    m.period = period
                    await m.load()
                }
        }
    }

    static func groupTitle(_ g: BestSellersGroup) -> LocalizedStringResource {
        switch g {
        case .kind: "ops.best.group.kind"
        case .category: "ops.best.group.category"
        default: "ops.best.group.product"
        }
    }
}

/// "הכי נמכרים אצלי" on Me (the employee's own sales, by product).
struct MyBestSellersCard: View {
    @Environment(AppModel.self) private var app
    let period: StallPeriod
    @State private var model: BestSellersModel?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text("me.bestSellers").sectionTitle()
            if let model {
                if let problem = model.problem {
                    ProblemBanner(error: problem) { Task { await model.load() } }
                }
                if let data = model.data {
                    if data.rows.isEmpty {
                        Text("ops.best.noSales")
                            .font(.subheadline)
                            .foregroundStyle(BrandColor.inkMuted)
                    }
                    ForEach(Array(data.rows.enumerated()), id: \.element.id) { i, row in
                        BestSellerRowView(rank: i + 1, row: row, showRevenue: false)
                            .padding(Space.s3)
                            .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.md))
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

/// One best seller: its place, name, units ("12 יח׳") and, for managers, its revenue.
struct BestSellerRowView: View {
    @Environment(\.fmt) private var fmt
    let rank: Int
    let row: BestSellerRow
    let showRevenue: Bool

    var body: some View {
        HStack(spacing: Space.s3) {
            Text(verbatim: Bidi.ltr("\(rank)"))
                .font(.headline.monospacedDigit())
                .frame(width: 32)
                .foregroundStyle(rank <= 3 ? BrandColor.gallopInk : BrandColor.inkMuted)
            Text(verbatim: row.name)
                .font(.body.weight(.semibold))
                .foregroundStyle(BrandColor.ink)
                .lineLimit(2)
            Spacer(minLength: Space.s2)
            Text("ops.best.units \(row.quantity)")
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(BrandColor.inkMuted)
            if showRevenue {
                Text(verbatim: fmt.money(row.revenueAgorot))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(BrandColor.ink)
            }
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}

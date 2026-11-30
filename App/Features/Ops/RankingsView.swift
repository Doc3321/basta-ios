import EponaKit
import SwiftUI

/// Rankings across the stands for the day, week or month (`/v1/stall-ops/leaderboard`), then the
/// best sellers (`/v1/stall-ops/best-sellers`).
struct RankingsView: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: OpsModel

    var body: some View {
        List {
            Picker("me.period", selection: $model.rankingsPeriod) {
                Text("me.day").tag(StallPeriod.day)
                Text("me.week").tag(StallPeriod.week)
                Text("me.month").tag(StallPeriod.month)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            if let board = model.rankings {
                if board.rows.isEmpty { Text("ops.rankingsEmpty").foregroundStyle(BrandColor.inkMuted) }
                ForEach(board.rows) { row in
                    HStack(spacing: Space.s3) {
                        Text(Bidi.ltr("#\(row.rank)"))
                            .font(.headline.monospacedDigit())
                            .frame(width: 44)
                            .foregroundStyle(row.rank <= 3 ? BrandColor.gallopInk : BrandColor.inkMuted)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.name).font(.body.weight(.semibold))
                            if let branch = row.branchName { Text(branch).font(.caption).foregroundStyle(BrandColor.inkMuted) }
                            Text("ops.rankingsLine \(row.count) \(row.units)").font(.caption).foregroundStyle(BrandColor.inkMuted)
                        }
                        Spacer()
                        if row.streak > 1 {
                            Label(String(row.streak), systemImage: "flame.fill").font(.caption).foregroundStyle(BrandColor.gallopInk)
                        }
                        Text(fmt.money(row.salesAgorot)).monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 160)
            }
            // "הכי נמכרים" for the same period, by product, type or category.
            OpsBestSellersSection(period: model.rankingsPeriod)
        }
        .scrollContentBackground(.hidden)
        .refreshable { await model.loadRankings() }
        .task(id: model.rankingsPeriod) { await model.loadRankings() }
    }
}

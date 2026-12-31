import EponaKit
import SwiftUI

/// "טבלת מובילים" (the site's `/ops/rankings`): the stand and the period, the employees by sales
/// (`/v1/stall-ops/leaderboard`), then the best sellers (`/v1/stall-ops/best-sellers`).
struct RankingsView: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: OpsModel

    var body: some View {
        SitePage(title: Text("ops.rankings")) {
            if model.rankingsStands.count > 1 {
                SiteSelect(label: "ops.rankingsStand", placeholder: "ops.rankingsAllStands", value: $model.rankingsBranch,
                           options: model.rankingsStands.map { ($0.id, $0.name) }, none: "ops.rankingsAllStands")
            }
            OpsTabs(current: "/ops/rankings")
            SiteSegments(label: "me.period", value: $model.rankingsPeriod,
                         options: [(.day, "me.day"), (.week, "me.week"), (.month, "me.month")])
            if let board = model.rankings {
                SiteCard(title: "ops.rankingsBoard") {
                    if board.rows.isEmpty {
                        Text("ops.rankingsEmpty").font(.sans(16)).foregroundStyle(BrandColor.inkMuted)
                    }
                    ForEach(board.rows) { row in line(row) }
                }
            } else if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.loadRankings() } }
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 160)
            }
            // "הכי נמכרים" for the same stand and period, by product, type or category.
            OpsBestSellersCard(period: model.rankingsPeriod, branch: model.rankingsBranch)
        }
        .refreshable { await model.loadRankings() }
        .task(id: "\(model.rankingsPeriod.rawValue)/\(model.rankingsBranch?.uuidString ?? "")") { await model.loadRankings() }
    }

    private func line(_ row: StallLeaderRow) -> some View {
        HStack(spacing: Space.s3) {
            RankNumber(rank: row.rank)
            Text(verbatim: row.name).font(.sansSemibold(16)).frame(maxWidth: .infinity, alignment: .leading)
            if row.streak > 1 {
                Label(String(row.streak), systemImage: "flame").font(.sans(13, relativeTo: .footnote))
                    .foregroundStyle(BrandColor.inkMuted)
            }
            Text(verbatim: fmt.money(row.salesAgorot)).font(.sans(16)).monospacedDigit()
        }
        .foregroundStyle(BrandColor.ink)
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}

/// `.so-rank__no`: the place, before the name.
struct RankNumber: View {
    let rank: Int

    var body: some View {
        Text(verbatim: String(rank)).font(.sansSemibold(14, relativeTo: .footnote)).monospacedDigit()
            .foregroundStyle(BrandColor.inkMuted)
            .frame(minWidth: 28, alignment: .leading)
    }
}

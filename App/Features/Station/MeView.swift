import Charts
import EponaKit
import SwiftUI

/// The employee's own numbers: their competitions (live ranking every 20 s while shown), today
/// and this week against the target, the streak, the wallet
/// (always labelled an estimate) and the leaderboard (colleagues may show as "#3" when the
/// business keeps it anonymous).
struct MeView: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: StationModel
    /// A competition card is on screen (its live ranking refreshes only then).
    @State private var competitionsVisible = false

    var body: some View {
        NavigationStack {
            ZStack {
                Backdrop()
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.s4) {
                        if let problem = model.problem { ProblemBanner(error: problem) { Task { await model.loadMe() } } }
                        Picker("me.period", selection: $model.period) {
                            Text("me.day").tag(StallPeriod.day)
                            Text("me.week").tag(StallPeriod.week)
                            Text("me.month").tag(StallPeriod.month)
                        }
                        .pickerStyle(.segmented)
                        if !model.competitions.isEmpty {
                            VStack(alignment: .leading, spacing: Space.s4) {
                                ForEach(model.competitions) { c in CompetitionCard(data: c) }
                            }
                            .onScrollVisibilityChange(threshold: 0.1) { competitionsVisible = $0 }
                            .task(id: competitionsVisible) {
                                // The live ranking, read again every 20 s while a card is on screen.
                                guard competitionsVisible else { return }
                                while !Task.isCancelled {
                                    try? await Task.sleep(for: .seconds(20))
                                    guard !Task.isCancelled else { return }
                                    await model.loadCompetitions()
                                }
                            }
                        }
                        if let p = model.performance { performance(p) }
                        if let w = model.wallet { wallet(w) }
                        // המכירות שלי היום ("דווח על טעות"), like the web's /station/wallet.
                        MySalesLink()
                        if let board = model.leaderboard { leaderboard(board) }
                        MyBestSellersCard(period: model.period)
                    }
                    .padding(.horizontal, Space.s4)
                    .padding(.bottom, Space.s12)
                }
                .refreshable { await model.loadMe() }
            }
            .navigationTitle(Text("me.title"))
            .task(id: model.period) { await model.loadMe() }
        }
    }

    private func performance(_ p: PerformanceOut) -> some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            HStack(spacing: Space.s3) {
                MetricTile(title: "me.today", value: fmt.money(p.todayAgorot), symbol: "sun.max")
                MetricTile(title: "me.thisWeek", value: fmt.money(p.weekAgorot), symbol: "calendar")
            }
            HStack(spacing: Space.s3) {
                MetricTile(title: "me.streak", value: String(p.streak), symbol: "flame")
                if let rank = p.rankWeek {
                    MetricTile(title: "me.rank", value: Bidi.ltr("\(rank)/\(p.ofWeek)"), symbol: "trophy")
                }
            }
            if let target = p.targetAgorot, target > 0 {
                Card {
                    Text("me.target \(fmt.money(target))").font(.subheadline.weight(.semibold))
                    ProgressView(value: min(Double(p.todayAgorot) / Double(target), 1))
                        .tint(p.todayAgorot >= target ? BrandColor.success : BrandColor.meadow)
                }
            }
            if !p.days.isEmpty {
                Card {
                    Text("me.lastDays").font(.subheadline.weight(.semibold))
                    Chart(p.days, id: \.day) { d in
                        BarMark(x: .value("day", d.day.description), y: .value("sales", d.salesAgorot / 100))
                            .foregroundStyle(BrandColor.meadow)
                            .cornerRadius(4)
                    }
                    .chartXAxis(.hidden)
                    .frame(height: 120)
                    .accessibilityLabel(Text("me.lastDays"))
                }
            }
        }
    }

    private func wallet(_ w: WalletOut) -> some View {
        Card {
            HStack {
                Text("me.wallet").font(.headline)
                Spacer()
                Text("me.estimate")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, Space.s2)
                    .padding(.vertical, 2)
                    .background(BrandColor.hay, in: .capsule)
            }
            Text(fmt.money(w.totalAgorot, always: true))
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .monospacedDigit()
            LabeledContent("me.hours \(fmt.number(Double(w.minutes) / 60))") { Text(fmt.money(w.hourlyAgorot)).monospacedDigit() }
            LabeledContent("me.commission") { Text(fmt.money(w.commissionAgorot)).monospacedDigit() }
            ForEach(w.bonuses, id: \.kind) { b in
                LabeledContent {
                    Text(fmt.money(b.amountAgorot)).monospacedDigit()
                        .foregroundStyle(b.earned ? BrandColor.success : BrandColor.inkMuted)
                } label: {
                    Label(BonusCopy.name(b.kind), systemImage: b.earned ? "checkmark.seal.fill" : "seal")
                }
            }
            Text("me.estimateHint").font(.caption).foregroundStyle(BrandColor.inkMuted)
        }
    }

    private func leaderboard(_ board: StallLeaderboardOut) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text("me.leaderboard").sectionTitle()
            ForEach(board.rows) { row in
                HStack(spacing: Space.s3) {
                    Text(Bidi.ltr("#\(row.rank)"))
                        .font(.headline.monospacedDigit())
                        .frame(width: 44)
                        .foregroundStyle(row.rank <= 3 ? BrandColor.gallopInk : BrandColor.inkMuted)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.name).font(.body.weight(row.me ? .bold : .regular))
                        if let branch = row.branchName { Text(branch).font(.caption).foregroundStyle(BrandColor.inkMuted) }
                    }
                    Spacer()
                    if row.streak > 1 {
                        Label(String(row.streak), systemImage: "flame.fill").font(.caption).foregroundStyle(BrandColor.gallopInk)
                    }
                    Text(fmt.money(row.salesAgorot)).monospacedDigit()
                }
                .padding(Space.s3)
                .background(row.me ? BrandColor.meadowSoft : BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.md))
                .accessibilityElement(children: .combine)
            }
        }
    }
}

enum BonusCopy {
    static func name(_ kind: String) -> LocalizedStringResource {
        switch kind {
        case "top_week": "bonus.topWeek"
        case "over_target": "bonus.overTarget"
        case "streak": "bonus.streak"
        default: "bonus.other"
        }
    }
}

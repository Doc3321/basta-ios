import Charts
import EponaKit
import SwiftUI

/// "ביצועים" (the site's `/station/performance`): my competitions (the live ranking every 20 s
/// while shown), today, my place and my streak, the last 14 days, the leaderboard (colleagues may
/// show as "#3" when the business keeps it anonymous) and my best sellers.
struct MeView: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: StationModel
    /// The employee's tab: with their top bar. Nil when a link opened it.
    var scope: BusinessScope?
    /// A competition card is on screen (its live ranking refreshes only then).
    @State private var competitionsVisible = false
    @State private var wholeBoard = false

    var body: some View {
        if let scope {
            NavigationStack { page.stationTopBar(scope) { await model.loadMe() } }
        } else {
            page
        }
    }

    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s4) {
                if let problem = model.problem { ProblemBanner(error: problem) { Task { await model.loadMe() } } }
                if !model.competitions.isEmpty { competitions }
                Text("ws.perf.title").font(.display(28, relativeTo: .title)).foregroundStyle(BrandColor.ink)
                    .accessibilityAddTraits(.isHeader)
                if let p = model.performance {
                    performance(p)
                } else if model.problem == nil {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 120)
                }
                SiteSegments(label: "ws.wallet.period", value: $model.period,
                             options: [(.day, "ws.perf.day"), (.week, "ws.perf.week"), (.month, "ws.perf.month")])
                if let board = model.leaderboard { leaderboard(board) }
                MyBestSellersCard(period: model.period)
            }
            .padding(Space.s4)
        }
        .background(Backdrop())
        .refreshable { await model.loadMe() }
        .navigationTitle(Text("ws.perf.title"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: model.period) { await model.loadMe() }
    }

    private var competitions: some View {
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

    @ViewBuilder private func performance(_ p: PerformanceOut) -> some View {
        VStack(spacing: Space.s1) {
            Text("ws.perf.today").font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
            Text(fmt.money(p.todayAgorot)).font(.display(24, relativeTo: .title2)).monospacedDigit()
                .foregroundStyle(BrandColor.meadow)
        }
        .frame(maxWidth: .infinity)
        .brandSection()
        .accessibilityElement(children: .combine)
        HStack(alignment: .top, spacing: Space.s3) {
            badge("medal") {
                if let rank = p.rankWeek { Text("ws.perf.rank \(String(rank)) \(String(p.ofWeek))") } else { Text("ws.perf.noRank") }
            }
            badge("flame") { Text("ws.perf.streak \(p.streak)") }
        }
        .fixedSize(horizontal: false, vertical: true)
        if let target = p.targetAgorot, target > 0 {
            Text("ws.perf.target \(fmt.money(target))").font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
        }
        if !p.days.isEmpty {
            SiteCard(title: "ws.perf.last14") {
                Chart(p.days, id: \.day) { d in
                    BarMark(x: .value("day", d.day.description), y: .value("sales", Double(d.salesAgorot) / 100), width: .ratio(0.6))
                        .foregroundStyle(BrandColor.meadow)
                        .cornerRadius(3)
                }
                .chartXAxis {
                    AxisMarks(values: p.days.map(\.day.description)) { value in
                        AxisValueLabel {
                            if let raw = value.as(String.self), let day = LocalDate(raw) {
                                Text(verbatim: fmt.weekdayLetter(day))
                                    .font(.sans(12, relativeTo: .caption2))
                            }
                        }
                    }
                }
                .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) }
                .frame(height: 140)
                .accessibilityLabel(Text("ws.perf.last14"))
            }
        }
    }

    private func badge<Words: View>(_ icon: String, @ViewBuilder _ words: () -> Words) -> some View {
        VStack(spacing: Space.s2) {
            BrandIcon(icon).font(.sans(22))
            words().font(.display(18, relativeTo: .headline)).multilineTextAlignment(.center)
        }
        .foregroundStyle(BrandColor.gallopInk)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .brandSection()
        .accessibilityElement(children: .combine)
    }

    private func leaderboard(_ board: StallLeaderboardOut) -> some View {
        let rows = board.rows
        let shown = wholeBoard
            ? rows.indices.map { (index: $0, gap: false) }
            : StallBoard.around(mine: rows.firstIndex { $0.me }, count: rows.count)
        return SiteCard(title: "ws.perf.board", subtitle: board.mode == "anonymous" ? "ws.perf.anonymous" : nil) {
            VStack(spacing: Space.s1) {
                ForEach(shown, id: \.index) { entry in
                    if entry.gap {
                        Line().stroke(BrandColor.lineStrong, style: .init(lineWidth: 2, dash: [2, 3])).frame(height: 2)
                            .accessibilityHidden(true)
                    }
                    rankRow(rows[entry.index])
                }
                if rows.isEmpty {
                    Text("ws.perf.noSales").font(.sans(16)).foregroundStyle(BrandColor.inkMuted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if shown.count < rows.count {
                    Button("ws.perf.all \(String(rows.count))") { wholeBoard = true }.buttonStyle(.brandGhost)
                }
            }
        }
    }

    private func rankRow(_ row: StallLeaderRow) -> some View {
        HStack(spacing: Space.s3) {
            Text(verbatim: String(row.rank)).font(.sansBold(16)).monospacedDigit()
                .foregroundStyle(BrandColor.inkMuted).frame(width: 28)
            Text(verbatim: row.name).font(row.me ? .sansBold(16) : .sans(16)).foregroundStyle(BrandColor.ink)
                .lineLimit(1).truncationMode(.tail)
            if row.streak > 1 {
                HStack(spacing: 2) { BrandIcon("flame"); Text(verbatim: String(row.streak)).monospacedDigit() }
                    .font(.sans(13, relativeTo: .caption)).foregroundStyle(BrandColor.inkMuted)
            }
            Spacer(minLength: Space.s2)
            Text(fmt.money(row.salesAgorot)).font(.sans(16)).monospacedDigit().foregroundStyle(BrandColor.ink).lineLimit(1)
        }
        .padding(.horizontal, Space.s2)
        .frame(minHeight: 44)
        .background(row.me ? BrandColor.meadowSoft : .clear, in: .rect(cornerRadius: Radius.sm))
        .accessibilityElement(children: .combine)
    }
}

private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: .init(x: rect.minX, y: rect.midY))
            p.addLine(to: .init(x: rect.maxX, y: rect.midY))
        }
    }
}

/// "ארנק" (the site's `/station/wallet`): what I took today by method, my sales of today with
/// "דווח על טעות", and the estimate of my pay for the week or the month.
struct WalletView: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: StationModel
    let scope: BusinessScope

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s4) {
                    Text("ws.wallet.title").font(.display(28, relativeTo: .title)).foregroundStyle(BrandColor.ink)
                        .accessibilityAddTraits(.isHeader)
                    if let problem = model.problem { ProblemBanner(error: problem) { Task { await model.loadWallet() } } }
                    if let w = model.wallet {
                        takings(w)
                    } else if model.problem == nil {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                    }
                    MySalesCard()
                    if let w = model.wallet {
                        SiteSegments(label: "ws.wallet.period", value: $model.walletPeriod,
                                     options: [(.week, "ws.wallet.week"), (.month, "ws.wallet.month")])
                        estimate(w)
                    }
                }
                .padding(Space.s4)
            }
            .background(Backdrop())
            .refreshable { await model.loadWallet() }
            .navigationTitle(Text("ws.wallet.title"))
            .navigationBarTitleDisplayMode(.inline)
            .stationTopBar(scope) { await model.loadWallet() }
            .task(id: model.walletPeriod) { await model.loadWallet() }
        }
    }

    private func takings(_ w: WalletOut) -> some View {
        SiteCard(title: "ws.wallet.takings") {
            Text(fmt.money(w.takingsTodayAgorot ?? 0)).font(.display(28, relativeTo: .title)).monospacedDigit()
                .foregroundStyle(BrandColor.ink)
            let rows = w.takingsToday ?? []
            if rows.isEmpty {
                Text("ws.wallet.takingsNone").font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
            }
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    HStack(spacing: Space.s2) {
                        PaymentMark(method: row.method)
                        Text("ws.salesCount \(row.count)").font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
                        Spacer(minLength: Space.s2)
                        Text(fmt.money(row.amountAgorot)).font(.sansBold(16)).monospacedDigit().foregroundStyle(BrandColor.ink)
                    }
                    .frame(minHeight: 48)
                    .overlay(alignment: .bottom) { BrandColor.line.frame(height: 1) }
                    .accessibilityElement(children: .combine)
                }
            }
            Text("ws.wallet.takingsHint").font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
        }
    }

    @ViewBuilder private func estimate(_ w: WalletOut) -> some View {
        VStack(spacing: Space.s2) {
            ToneBadge(text: Text("ws.wallet.estimate"), tone: .warning)
            Text(fmt.money(w.totalAgorot)).font(.display(40, relativeTo: .largeTitle)).monospacedDigit()
                .foregroundStyle(BrandColor.meadow).lineLimit(1).minimumScaleFactor(0.6)
            Text(verbatim: range(w.start, w.end)).font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
        }
        .frame(maxWidth: .infinity)
        .brandSection()
        .accessibilityElement(children: .combine)
        SiteCard(title: "ws.wallet.breakdown") {
            line(Text("ws.wallet.hours \(fmt.number((Double(w.minutes) / 6).rounded() / 10))"),
                 w.hourlyRateAgorot.map { Text("ws.wallet.rate \(fmt.money($0))") } ?? Text("ws.wallet.noRate"), w.hourlyAgorot)
            line(Text("ws.wallet.commission"),
                 w.commissionBps.flatMap { $0 > 0 ? Text("ws.wallet.commissionOf \(fmt.number(Double($0) / 100)) \(fmt.money(w.salesAgorot))") : nil }
                    ?? Text("ws.wallet.noCommission"), w.commissionAgorot)
            ForEach(w.bonuses, id: \.kind) { b in
                line(Text(BonusCopy.name(b.kind)), b.earned ? Text("ws.wallet.earned") : Text("ws.wallet.notYet"), b.amountAgorot)
            }
        }
        SiteCard(title: "ws.wallet.history") {
            if w.history.isEmpty { Text("ws.wallet.noHistory").font(.sans(16)).foregroundStyle(BrandColor.inkMuted) }
            ForEach(w.history, id: \.start) { h in
                HStack {
                    Text(verbatim: range(h.start, h.end))
                    Spacer()
                    Text(fmt.money(h.totalAgorot)).monospacedDigit()
                }
                .font(.sans(16)).foregroundStyle(BrandColor.ink)
                .frame(minHeight: 44)
                .accessibilityElement(children: .combine)
            }
        }
        Text("ws.wallet.disclaimer").font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
    }

    private func line(_ title: Text, _ detail: Text, _ agorot: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s2) {
            title.foregroundStyle(BrandColor.ink)
            Spacer(minLength: Space.s2)
            detail.font(.sans(14, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
            Text(fmt.money(agorot)).monospacedDigit().foregroundStyle(BrandColor.ink).frame(minWidth: 76, alignment: .trailing)
        }
        .font(.sans(16))
        .accessibilityElement(children: .combine)
    }

    private func range(_ from: LocalDate, _ to: LocalDate) -> String {
        "\(fmt.shortDay(from)) – \(fmt.shortDay(to))"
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

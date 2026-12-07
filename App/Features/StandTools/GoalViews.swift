import EponaKit
import SwiftUI

// "My goal today" (the web's `DailyGoal.tsx`): a card on the station home, a thin strip in the
// till's header, both from the server's goal (`GET /v1/station/goal`, `GET /v1/pos/goal`),
// refreshed after every sale. The owner's daily goals (`GoalSettings.tsx`) live in Settings.

/// The headline ("עוד 4 יחידות לבונוס" / "עוד ₪120 ליעד" / "הגעת ליעד!") and "6 מתוך 10".
struct GoalText {
    let goal: DailyGoalOut
    let fmt: Fmt

    var headline: Text {
        switch GoalLine(goal) {
        case .reached: Text("goal.reached")
        case .units(let n, let bonus): bonus ? Text("goal.left.unitsBonus \(n)") : Text("goal.left.units \(n)")
        case .combos(let n, let bonus): bonus ? Text("goal.left.combosBonus \(n)") : Text("goal.left.combos \(n)")
        case .sales(let agorot, let bonus):
            bonus ? Text("goal.left.salesBonus \(fmt.money(agorot))") : Text("goal.left.sales \(fmt.money(agorot))")
        }
    }

    var progress: Text {
        if goal.metric == .sales {
            return Text("goal.progress \(fmt.money(goal.done)) \(fmt.money(goal.target))")
        }
        return Text("goal.progress \(String(goal.done)) \(String(goal.target))")
    }

    var source: Text {
        switch goal.source {
        case .competition: Text("goal.source.competition \(goal.label ?? "")")
        case .worker: Text("goal.source.worker")
        case .stand: Text("goal.source.stand")
        case .business, .unknown: Text("goal.source.business")
        }
    }
}

/// The progress bar: the accent while on the way, success once reached.
struct GoalBar: View {
    @Environment(Theme.self) private var theme
    let goal: DailyGoalOut
    var height: CGFloat = 10

    var body: some View {
        let reached = GoalLine(goal).isReached
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(BrandColor.surfaceSunken)
                Capsule()
                    .fill(reached ? BrandColor.success : theme.accent)
                    .frame(width: max(height, geo.size.width * GoalProgress.fraction(goal)))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// The station home's card.
struct GoalCard: View {
    @Environment(\.fmt) private var fmt
    let goal: DailyGoalOut

    var body: some View {
        let text = GoalText(goal: goal, fmt: fmt)
        let reached = GoalLine(goal).isReached
        Card {
            HStack(alignment: .top, spacing: Space.s3) {
                AccentChip(symbol: reached ? "party.popper.fill" : "target",
                           color: reached ? BrandColor.success : AccentHue.meadow.color, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: Space.s1) {
                        Text("goal.title")
                        Text(verbatim: "·")
                        text.source
                    }
                    .font(.caption)
                    .foregroundStyle(BrandColor.inkMuted)
                    .lineLimit(1)
                    text.headline
                        .font(.title3.weight(.bold))
                        .foregroundStyle(BrandColor.ink)
                }
            }
            GoalBar(goal: goal, height: 12)
            HStack {
                text.progress.monospacedDigit()
                Spacer(minLength: Space.s2)
                Text(verbatim: "\(goal.pct)%").monospacedDigit()
            }
            .font(.footnote)
            .foregroundStyle(BrandColor.inkMuted)
            let meta = metaLines
            if !meta.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(meta.indices, id: \.self) { i in meta[i] }
                }
                .font(.caption)
                .foregroundStyle(BrandColor.inkMuted)
            }
        }
        .accessibilityElement(children: .combine)
        .sensoryFeedback(.success, trigger: reached)
    }

    private var metaLines: [Text] {
        var out: [Text] = []
        if goal.team { out.append(Text("goal.team")) } else if goal.period == "competition" { out.append(Text("goal.untilEnd")) }
        if let product = goal.productName(locale: AppLocale.current.rawValue), !product.isEmpty {
            out.append(Text("goal.product \(product)"))
        }
        if let reward = goal.reward, !reward.isEmpty { out.append(Text("goal.reward \(reward)")) }
        if let bonus = goal.rewardAgorot, bonus > 0 { out.append(Text("goal.bonus \(fmt.money(bonus))")) }
        return out
    }
}

/// The till's header strip: an icon, the headline and a thin bar.
struct GoalStrip: View {
    @Environment(\.fmt) private var fmt
    let goal: DailyGoalOut

    var body: some View {
        let text = GoalText(goal: goal, fmt: fmt)
        let reached = GoalLine(goal).isReached
        HStack(spacing: Space.s3) {
            Image(systemName: reached ? "party.popper.fill" : "target")
                .foregroundStyle(reached ? BrandColor.success : BrandColor.meadow)
            VStack(alignment: .leading, spacing: Space.s1) {
                HStack {
                    text.headline.font(.subheadline.weight(.semibold)).foregroundStyle(BrandColor.ink)
                    Spacer(minLength: Space.s2)
                    text.progress.font(.caption).monospacedDigit().foregroundStyle(BrandColor.inkMuted)
                }
                GoalBar(goal: goal, height: 6)
            }
        }
        .padding(.horizontal, Space.s3)
        .padding(.vertical, Space.s2)
        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.md))
        .overlay(RoundedRectangle(cornerRadius: Radius.md).strokeBorder(BrandColor.line, lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("goal.title"))
    }
}

// MARK: the owner's daily goals

struct GoalSettingsScreen: View {
    @Environment(AppModel.self) private var app

    var body: some View { GoalSettingsHost(api: app.api) }
}

private struct GoalSettingsHost: View {
    @State private var model: GoalSettingsModel

    init(api: APIClient) { _model = State(initialValue: GoalSettingsModel(api: api)) }

    var body: some View { GoalSettingsView(model: model) }
}

/// "יעדים יומיים": one goal per worker or per stand, in units or in sales; a running competition
/// with a target comes first. Tap a goal to edit it, swipe to remove it.
struct GoalSettingsView: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: GoalSettingsModel
    @State private var saved = false

    var body: some View {
        Form {
            Section {
                Picker("goals.who", selection: $model.who) {
                    Text("goals.whoWorker").tag(GoalSettingsModel.Who.worker)
                    Text("goals.whoStand").tag(GoalSettingsModel.Who.stand)
                }
                .pickerStyle(.segmented)
                .onChange(of: model.who) { _, _ in model.target = nil }
                Picker("goals.who", selection: $model.target) {
                    Text(verbatim: "—").tag(UUID?.none)
                    if model.who == .worker {
                        ForEach(model.workers) { w in Text(w.name).tag(UUID?.some(w.id)) }
                    } else {
                        ForEach(model.stands) { b in Text(b.name).tag(UUID?.some(b.id)) }
                    }
                }
                Picker("goals.metric", selection: $model.metric) {
                    Text("goals.units").tag(GoalMetric.units)
                    Text("goals.sales").tag(GoalMetric.sales)
                }
                TextField(model.metric == .sales ? LocalizedStringKey("goals.targetSalesField") : LocalizedStringKey("goals.target"),
                          text: $model.amount)
                    .keyboardType(model.metric == .sales ? .decimalPad : .numberPad)
                    .environment(\.layoutDirection, .leftToRight)
                TextField("goals.reward", text: $model.reward, prompt: Text("goals.rewardHint"))
                Button {
                    Task { saved = await model.save() }
                } label: {
                    HStack {
                        if model.busy { ProgressView().controlSize(.small) }
                        Text("goals.save")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .disabled(!model.canSave)
            } header: {
                Text("goals.title")
            } footer: {
                Text("goals.hint")
            }

            if saved {
                Section { NoticeBanner(text: "goals.saved") }
                    .task {
                        try? await Task.sleep(for: NoticeTiming.dwell)
                        saved = false
                    }
            }
            if let problem = model.problem {
                Section { ProblemBanner(error: problem) }
            }

            Section {
                if model.goals.isEmpty, !model.loading {
                    Text("goals.empty").foregroundStyle(BrandColor.inkMuted)
                }
                ForEach(model.goals) { g in
                    Button {
                        model.edit(g)
                    } label: {
                        HStack(spacing: Space.s3) {
                            Image(systemName: g.workerId != nil ? "person" : "storefront")
                                .foregroundStyle(BrandColor.meadow)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: g.name).foregroundStyle(BrandColor.ink)
                                if let reward = g.reward, !reward.isEmpty {
                                    Text(verbatim: reward).font(.caption).foregroundStyle(BrandColor.inkMuted)
                                }
                            }
                            Spacer()
                            (g.metric == .sales ? Text("goals.targetSales \(fmt.money(g.target))") : Text("goals.targetUnits \(g.target)"))
                                .font(.subheadline)
                                .monospacedDigit()
                                .foregroundStyle(BrandColor.ink)
                        }
                    }
                    .swipeActions {
                        Button("goals.remove", systemImage: "trash", role: .destructive) {
                            Task { await model.remove(g) }
                        }
                    }
                }
            }
        }
        .navigationTitle(Text("goals.title"))
        .refreshable { await model.load() }
        .task { await model.load() }
    }
}

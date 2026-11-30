import EponaKit
import SwiftUI

/// Competitions between stand workers: current and past, live standings, a new one (or an
/// edit) for managers (`ops:manage`), cancel. Workers see their own card on Me.
struct CompetitionsView: View {
    @Environment(AppModel.self) private var app
    @Bindable var model: CompetitionsModel
    @State private var editing: Editing?

    struct Editing: Identifiable {
        let id = UUID()
        let competition: CompetitionOut?
    }

    var body: some View {
        let canManage = app.session.capabilities.manageOps
        List {
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }.listRowBackground(Color.clear)
            }
            Section {
                Text("competitions.subtitle").font(.footnote).foregroundStyle(BrandColor.inkMuted)
                if canManage {
                    Button("competitions.new", systemImage: "plus") { editing = Editing(competition: nil) }
                }
            }
            if model.loaded && model.competitions.isEmpty {
                EmptyState(title: "competitions.empty", message: "competitions.emptyBody", symbol: "trophy")
                    .listRowBackground(Color.clear)
            }
            if !model.current.isEmpty {
                Section {
                    ForEach(model.current) { c in
                        NavigationLink(value: c) { CompetitionRow(competition: c) }
                    }
                }
            }
            if !model.past.isEmpty {
                Section("competitions.history") {
                    ForEach(model.past) { c in
                        NavigationLink(value: c) { CompetitionRow(competition: c) }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .refreshable { await model.load() }
        .task { await model.load() }
        .navigationDestination(for: CompetitionOut.self) { c in
            StandingsView(model: model, competition: c) { editing = Editing(competition: c) }
        }
        .sheet(item: $editing) { e in
            NavigationStack { CompetitionForm(model: model, competition: e.competition) }
        }
    }
}

struct CompetitionRow: View {
    @Environment(\.fmt) private var fmt
    let competition: CompetitionOut

    var body: some View {
        let c = competition
        VStack(alignment: .leading, spacing: Space.s1) {
            HStack {
                Text(c.name).font(.headline)
                Spacer()
                ToneBadge(text: Text(CompetitionCopy.status(c)), tone: CompetitionCopy.tone(c.status))
            }
            Text("competitions.summary \(String(localized: CompetitionCopy.metric(c.metric))) \(Bidi.ltr(fmt.day(c.startsOn) + "–" + fmt.day(c.endsOn)))")
                .font(.caption)
                .foregroundStyle(BrandColor.inkMuted)
            CompetitionModeLabel(mode: CompetitionLogic.mode(c))
                .font(.caption)
                .foregroundStyle(BrandColor.inkMuted)
            CompetitionCountdown(competition: c).font(.caption.weight(.semibold))
            PrizeBadges(competition: c).font(.caption)
            BonusBadges(competition: c).font(.caption)
            if c.status == .finished {
                Text(c.winnerNames.isEmpty ? String(localized: "competitions.card.noWinner")
                     : String(localized: "competitions.card.winner \(ListFormatter.localizedString(byJoining: c.winnerNames))"))
                    .font(.caption.weight(.semibold))
            }
        }
    }
}

/// "מקום {place}: {prize}" for each place with a prize (1st–3rd).
struct PrizeBadges: View {
    let competition: CompetitionOut

    var body: some View {
        ForEach(CompetitionLogic.prizeBadges(competition)) { b in
            Label("competitions.prizeOf \(b.place) \(b.prize)", systemImage: "gift")
                .foregroundStyle(BrandColor.gallopInk)
        }
    }
}

/// "מי מוביל בסוף" / "מי מגיע ראשון ליעד" / "יעד אישי" / "הגרלה בין המצליחים" with its symbol.
struct CompetitionModeLabel: View {
    let mode: CompetitionMode

    var body: some View {
        Label {
            Text(CompetitionCopy.mode(mode))
        } icon: {
            Image(systemName: CompetitionCopy.modeSymbol(mode))
        }
    }
}

/// The cash bonuses: "בונוס למקום 1: ₪200" per place, or "בונוס לכל זוכה: ₪100".
struct BonusBadges: View {
    @Environment(\.fmt) private var fmt
    let competition: CompetitionOut

    var body: some View {
        ForEach(CompetitionLogic.bonusBadges(competition)) { b in
            Group {
                if let place = b.place {
                    Label("competitions.bonusOf \(place) \(fmt.money(b.agorot))", systemImage: "banknote")
                } else {
                    Label("competitions.bonusEach \(fmt.money(b.agorot))", systemImage: "banknote")
                }
            }
            .foregroundStyle(BrandColor.success)
        }
    }
}

/// "נותרו 1:05" / "נותרו 12 דק׳" while it ends today at a set time (`minutes_left`).
struct CompetitionCountdown: View {
    let competition: CompetitionOut

    var body: some View {
        if let left = CompetitionLogic.countdown(competition) {
            Group {
                if left.hours > 0 {
                    Label("competitions.countdown \(Bidi.ltr(String(format: "%d:%02d", left.hours, left.minutes)))", systemImage: "timer")
                } else {
                    Label("competitions.countdownMinutes \(left.minutes)", systemImage: "timer")
                }
            }
            .foregroundStyle(left.hours == 0 && left.minutes <= 30 ? BrandColor.danger : BrandColor.gallopInk)
            .monospacedDigit()
        }
    }
}

enum CompetitionCopy {
    static func mode(_ m: CompetitionMode) -> LocalizedStringResource {
        switch m {
        case .leaderboard, .unknown: "competitions.mode.leaderboard"
        case .race: "competitions.mode.race"
        case .personal: "competitions.mode.personal"
        case .random: "competitions.mode.random"
        }
    }

    static func modeHint(_ m: CompetitionMode) -> LocalizedStringResource {
        switch m {
        case .leaderboard, .unknown: "competitions.mode.leaderboardHint"
        case .race: "competitions.mode.raceHint"
        case .personal: "competitions.mode.personalHint"
        case .random: "competitions.mode.randomHint"
        }
    }

    static func modeSymbol(_ m: CompetitionMode) -> String {
        switch m {
        case .leaderboard, .unknown: "list.number"
        case .race: "flag.checkered"
        case .personal: "target"
        case .random: "dice"
        }
    }

    static func metric(_ m: CompetitionMetric) -> LocalizedStringResource {
        switch m {
        case .sales: "competitions.metric.sales"
        case .units: "competitions.metric.units"
        case .combos: "competitions.metric.combos"
        case .zeroMissingDays: "competitions.metric.zeroMissingDays"
        case .avgBasket, .unknown: "competitions.metric.avgBasket"
        }
    }

    static func period(_ p: CompetitionPeriod) -> LocalizedStringResource {
        switch p {
        case .day: "competitions.period.day"
        case .week: "competitions.period.week"
        case .month: "competitions.period.month"
        case .custom, .unknown: "competitions.period.custom"
        }
    }

    static func scope(_ s: CompetitionScope) -> LocalizedStringResource {
        switch s {
        case .all, .unknown: "competitions.scope.all"
        case .branches: "competitions.scope.branches"
        case .teams: "competitions.scope.teams"
        }
    }

    static func status(_ c: CompetitionOut) -> LocalizedStringResource {
        switch c.status {
        case .active:
            if c.daysLeft > 0 { return "competitions.card.daysLeft \(c.daysLeft)" }
            return "competitions.card.lastDay"
        case .upcoming: return "competitions.upcoming"
        case .finished: return "competitions.card.ended"
        case .cancelled, .unknown: return "competitions.statusCancelled"
        }
    }

    static func tone(_ s: CompetitionStatus) -> Tone {
        switch s {
        case .active: .success
        case .upcoming: .info
        case .finished: .neutral
        case .cancelled, .unknown: .danger
        }
    }

    /// A score in the competition's unit ("₪1,240", "38 יח׳", "₪310 לשעה").
    static func score(_ c: CompetitionOut, _ value: Double, fmt: Fmt) -> String {
        let base: String
        switch CompetitionLogic.score(c, value) {
        case .money(let agorot): base = fmt.money(agorot)
        case .units(let n): base = String(localized: "competitions.units.units \(n)")
        case .days(let n): base = String(localized: "competitions.units.days \(n)")
        }
        return CompetitionLogic.perHour(c) ? String(localized: "competitions.units.perHour \(base)") : base
    }
}

/// Live standings: rank, score, gap to the place above, progress toward the target, streak.
struct StandingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fmt) private var fmt
    let model: CompetitionsModel
    let competition: CompetitionOut
    let edit: () -> Void
    @State private var confirmCancel = false

    var body: some View {
        let canManage = app.session.capabilities.manageOps
        let c = model.standings?.competition ?? competition
        List {
            Section {
                CompetitionRow(competition: c)
                if let target = c.target {
                    Text("competitions.targetIs \(CompetitionCopy.score(c, Double(target), fmt: fmt))").font(.subheadline)
                }
                if let minute = c.endMinute {
                    Label("competitions.endsAt \(Bidi.ltr(JerusalemTime.clock(minutes: minute)))", systemImage: "clock")
                        .font(.subheadline)
                }
                if c.perHour { ToneBadge(text: Text("competitions.perHourBadge"), tone: .info) }
            }
            Section {
                if let rows = model.standings?.rows {
                    if rows.isEmpty { Text("competitions.noRows").foregroundStyle(BrandColor.inkMuted) }
                    ForEach(rows) { row in
                        HStack(alignment: .top, spacing: Space.s3) {
                            Text(String(row.rank))
                                .font(.title3.weight(.bold))
                                .monospacedDigit()
                                .frame(minWidth: 28)
                                .foregroundStyle(row.rank == 1 ? BrandColor.gallopInk : BrandColor.ink)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(row.name).font(.subheadline.weight(.semibold))
                                    if row.rank == 1 { Image(systemName: "crown.fill").foregroundStyle(BrandColor.gallop) }
                                    if let prize = row.prize, !prize.isEmpty {
                                        Label(prize, systemImage: "gift")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(BrandColor.gallopInk)
                                            .lineLimit(1)
                                    }
                                    if row.score > 0, let bonus = CompetitionLogic.bonus(c, place: row.rank) {
                                        Label(fmt.money(bonus), systemImage: "banknote")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(BrandColor.success)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Text(CompetitionCopy.score(c, row.score, fmt: fmt)).monospacedDigit()
                                }
                                if let progress = row.progress {
                                    ProgressView(value: min(max(progress, 0), 1)).tint(BrandColor.meadow)
                                }
                                HStack(spacing: Space.s3) {
                                    if let gap = row.gapToNext, gap > 0 {
                                        Text("competitions.gapIs \(CompetitionCopy.score(c, gap, fmt: fmt))")
                                    }
                                    if row.streak > 0 {
                                        Label("competitions.card.streak \(row.streak)", systemImage: "flame.fill")
                                    }
                                }
                                .font(.caption)
                                .foregroundStyle(BrandColor.inkMuted)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            } header: {
                Text("competitions.standings")
            }
            if canManage && (c.status == .active || c.status == .upcoming) {
                Section {
                    Button("competitions.edit", systemImage: "pencil", action: edit)
                    Button("competitions.cancel", systemImage: "xmark.circle", role: .destructive) { confirmCancel = true }
                }
            }
        }
        .navigationTitle(c.name)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.loadStandings(competition.id) }
        .task { await model.loadStandings(competition.id) }
        .confirmationDialog("competitions.cancel", isPresented: $confirmCancel, titleVisibility: .visible) {
            Button("competitions.cancel", role: .destructive) {
                Task { if await model.cancel(competition.id) { dismiss() } }
            }
        }
    }
}

/// A new competition, or an edit: name, the kind (leaderboard, race, personal goal, draw), the
/// prizes for places 1–3, the cash bonus in ₪ (per place, or one amount for every winner), period
/// (or dates) and an optional end time, metric, who takes part, target (needed for a race and a
/// personal goal), the punch card's daily goal, names, per hour, WhatsApp winner notice.
struct CompetitionForm: View {
    @Environment(\.dismiss) private var dismiss
    let model: CompetitionsModel
    let competition: CompetitionOut?
    @State private var draft: CompetitionIn
    @State private var targetText = ""
    @State private var dailyText = ""
    /// "פרס למקום 1/2/3" (`prizes`; the first is also sent as `prize`).
    @State private var prizeFields: [String]
    /// Cash bonus fields in ₪ (`prize_amounts`): places 1–3, or the first for every winner.
    @State private var bonusFields: [String]
    @State private var hasEndTime = false
    @State private var endTime = CompetitionLogic.endDate(minute: 18 * 60)
    @State private var start = Date()
    @State private var end = Date().addingTimeInterval(6 * 86_400)

    init(model: CompetitionsModel, competition: CompetitionOut?) {
        self.model = model
        self.competition = competition
        let initial = competition.map { CompetitionIn(competition: $0) } ?? CompetitionIn()
        _draft = State(initialValue: initial)
        _prizeFields = State(initialValue: CompetitionLogic.prizeFields(competition))
        _bonusFields = State(initialValue: CompetitionLogic.bonusFields(competition))
        if let minute = competition?.endMinute {
            _hasEndTime = State(initialValue: true)
            _endTime = State(initialValue: CompetitionLogic.endDate(minute: minute))
        }
        if let c = competition {
            let money = CompetitionLogic.isMoney(c.metric)
            _targetText = State(initialValue: c.target.map { money ? String($0 / 100) : String($0) } ?? "")
            _dailyText = State(initialValue: c.dailyGoal.map { money ? String($0 / 100) : String($0) } ?? "")
            _start = State(initialValue: JerusalemTime.start(of: c.startsOn))
            _end = State(initialValue: JerusalemTime.start(of: c.endsOn))
        }
    }

    private var metric: CompetitionMetric { draft.metric ?? .sales }
    private var mode: CompetitionMode { draft.mode ?? .leaderboard }
    private var targetMissing: Bool {
        CompetitionLogic.needsTarget(mode) && CompetitionLogic.target(fromInput: targetText, metric: metric) == nil
    }
    private var bonusInvalid: Bool { CompetitionLogic.bonusAmounts(bonusFields, mode: mode) == nil }

    var body: some View {
        Form {
            Section {
                TextField("competitions.form.name", text: $draft.name)
            }
            Section {
                Picker("competitions.form.mode", selection: Binding(get: { mode }, set: { draft.mode = $0 })) {
                    ForEach(CompetitionMode.listed, id: \.self) { m in
                        CompetitionModeLabel(mode: m).tag(m)
                    }
                }
            } footer: {
                Text(CompetitionCopy.modeHint(mode))
            }
            Section {
                ForEach(0..<CompetitionLogic.prizePlaces, id: \.self) { i in
                    TextField(
                        "competitions.form.prizePlace \(i + 1)",
                        text: Binding(get: { prizeFields[i] }, set: { prizeFields[i] = $0 }),
                        prompt: i == 0 ? Text("competitions.form.prizePlaceholder") : Text("competitions.form.prizeOptional"))
                }
            }
            Section {
                ForEach(0..<CompetitionLogic.bonusPlaces(mode), id: \.self) { i in
                    TextField(
                        mode == .leaderboard ? LocalizedStringKey("competitions.form.bonusPlace \(i + 1)") : LocalizedStringKey("competitions.form.bonusEach"),
                        text: Binding(get: { bonusFields[i] }, set: { bonusFields[i] = $0 }),
                        prompt: Text("competitions.form.prizeOptional"))
                        .keyboardType(.decimalPad)
                        .monospacedDigit()
                }
            } header: {
                Text("competitions.form.bonus")
            } footer: {
                Text(bonusInvalid ? LocalizedStringKey("competitions.form.bonusInvalid") : LocalizedStringKey("competitions.form.bonusHint"))
                    .foregroundStyle(bonusInvalid ? BrandColor.danger : BrandColor.inkMuted)
            }
            Section {
                Picker("competitions.form.period", selection: Binding(get: { draft.period ?? .week }, set: { draft.period = $0 })) {
                    ForEach(CompetitionPeriod.listed, id: \.self) { p in Text(CompetitionCopy.period(p)).tag(p) }
                }
                if draft.period == .custom {
                    DatePicker("competitions.form.startsOn", selection: $start, displayedComponents: .date)
                    DatePicker("competitions.form.endsOn", selection: $end, in: start..., displayedComponents: .date)
                }
                Toggle("competitions.form.hasEndTime", isOn: $hasEndTime)
                if hasEndTime {
                    DatePicker("competitions.form.endTime", selection: $endTime, displayedComponents: .hourAndMinute)
                        .environment(\.timeZone, JerusalemTime.zone)
                }
                Picker("competitions.form.metric", selection: Binding(get: { metric }, set: { draft.metric = $0 })) {
                    ForEach(CompetitionMetric.listed, id: \.self) { m in Text(CompetitionCopy.metric(m)).tag(m) }
                }
                Picker("competitions.form.scope", selection: Binding(get: { draft.scope ?? .all }, set: { draft.scope = $0 })) {
                    ForEach(CompetitionScope.listed, id: \.self) { s in Text(CompetitionCopy.scope(s)).tag(s) }
                }
            }
            if draft.scope == .branches {
                Section("competitions.form.stands") {
                    ForEach(model.branches) { b in
                        Toggle(b.name, isOn: Binding(
                            get: { (draft.branchIds ?? []).contains(b.id) },
                            set: { on in
                                var ids = draft.branchIds ?? []
                                ids.removeAll { $0 == b.id }
                                if on { ids.append(b.id) }
                                draft.branchIds = ids
                            }))
                    }
                }
            }
            Section {
                TextField("competitions.form.target", text: $targetText)
                    .keyboardType(CompetitionLogic.isMoney(metric) ? .decimalPad : .numberPad)
                    .environment(\.layoutDirection, .leftToRight)
                TextField("competitions.form.dailyGoal", text: $dailyText)
                    .keyboardType(CompetitionLogic.isMoney(metric) ? .decimalPad : .numberPad)
                    .environment(\.layoutDirection, .leftToRight)
            } footer: {
                if targetMissing {
                    Text("competitions.form.targetRequired").foregroundStyle(BrandColor.danger)
                } else {
                    Text(CompetitionLogic.isMoney(metric) ? LocalizedStringKey("competitions.form.moneyHint") : LocalizedStringKey("competitions.form.unitsHint"))
                }
            }
            Section {
                Picker("competitions.form.names", selection: Binding(get: { draft.nameMode ?? .named }, set: { draft.nameMode = $0 })) {
                    Text("competitions.form.named").tag(CompetitionNameMode.named)
                    Text("competitions.form.initial").tag(CompetitionNameMode.initial)
                }
                Toggle("competitions.form.perHour", isOn: Binding(get: { draft.perHour ?? false }, set: { draft.perHour = $0 }))
                Toggle("competitions.form.whatsapp", isOn: Binding(get: { draft.whatsapp ?? false }, set: { draft.whatsapp = $0 }))
            } footer: {
                Text("competitions.form.fair")
            }
            if let problem = model.problem { ProblemBanner(error: problem).listRowBackground(Color.clear) }
        }
        .navigationTitle(Text(competition == nil ? LocalizedStringKey("competitions.form.title") : LocalizedStringKey("competitions.form.editTitle")))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(competition == nil ? LocalizedStringKey("competitions.form.create") : LocalizedStringKey("competitions.form.save")) {
                    Task { if await save() { dismiss() } }
                }
                .disabled(draft.name.trimmingCharacters(in: .whitespaces).isEmpty || targetMissing || bonusInvalid || model.busy)
            }
        }
    }

    private func save() async -> Bool {
        var out = draft
        CompetitionLogic.applyPrizes(prizeFields, to: &out)
        out.mode = mode
        out.prizeAmounts = CompetitionLogic.bonusAmounts(bonusFields, mode: mode) ?? []
        out.endMinute = hasEndTime ? CompetitionLogic.endMinute(of: endTime) : nil
        out.target = CompetitionLogic.target(fromInput: targetText, metric: metric)
        out.dailyGoal = CompetitionLogic.target(fromInput: dailyText, metric: metric)
        if out.period == .custom {
            out.startsOn = JerusalemTime.day(of: start)
            out.endsOn = JerusalemTime.day(of: end)
        } else if competition == nil {
            out.startsOn = nil
            out.endsOn = nil
        }
        if out.scope != .branches { out.branchIds = [] }
        return await model.save(competition?.id, out)
    }
}

/// The employee's competition card (Me): the kind, the cash bonus, the countdown, rank of N,
/// score, the gap to who's above, the live 1-2-3 (refreshed by Me every 20 s while it shows),
/// streak flames, the punch card, a nudge when someone overtook them.
struct CompetitionCard: View {
    @Environment(\.fmt) private var fmt
    let data: StationCompetitionOut

    var body: some View {
        let c = data.competition
        Card {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(CompetitionCopy.metric(c.metric)).font(.caption).foregroundStyle(BrandColor.inkMuted)
                    Text(c.name).font(.headline)
                    CompetitionModeLabel(mode: CompetitionLogic.mode(c))
                        .font(.caption)
                        .foregroundStyle(BrandColor.inkMuted)
                    PrizeBadges(competition: c).font(.caption.weight(.semibold))
                    BonusBadges(competition: c).font(.caption.weight(.semibold))
                }
                Spacer()
                ToneBadge(text: Text(CompetitionCopy.status(c)), tone: CompetitionCopy.tone(c.status))
            }
            CompetitionCountdown(competition: c).font(.subheadline.weight(.semibold))
            if c.status == .finished {
                Label(c.winnerNames.isEmpty ? String(localized: "competitions.card.noWinner")
                      : String(localized: "competitions.card.winner \(ListFormatter.localizedString(byJoining: c.winnerNames))"),
                      systemImage: "crown.fill")
                    .font(.subheadline.weight(.semibold))
            }
            if let me = data.me {
                HStack(alignment: .firstTextBaseline) {
                    Text(String(me.rank)).font(.system(.largeTitle, design: .rounded).weight(.bold)).monospacedDigit()
                    Text("competitions.card.of \(data.participants)").font(.subheadline)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(CompetitionCopy.score(c, me.score, fmt: fmt)).font(.headline).monospacedDigit()
                        if me.streak > 0 {
                            Label("competitions.card.streak \(me.streak)", systemImage: "flame.fill")
                                .font(.caption)
                                .foregroundStyle(BrandColor.gallopInk)
                        }
                    }
                }
                if c.status == .active {
                    if let above = data.above {
                        Text("competitions.card.gap \(CompetitionCopy.score(c, me.gapToNext ?? 0, fmt: fmt)) \(above.name)").font(.subheadline)
                    } else if me.rank == 1 {
                        Text("competitions.card.leading").font(.subheadline)
                    }
                }
                if let progress = me.progress, let target = c.target {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("competitions.card.target \(CompetitionCopy.score(c, Double(target), fmt: fmt))").font(.caption)
                        ProgressView(value: min(max(progress, 0), 1)).tint(BrandColor.meadow)
                    }
                }
                if c.dailyGoal != nil || c.metric == .zeroMissingDays {
                    HStack(spacing: Space.s2) {
                        ForEach(CompetitionLogic.slots(c), id: \.self) { day in
                            let stamped = me.stamps.contains(day.description)
                            Image(systemName: stamped ? "seal.fill" : "seal")
                                .font(.title3)
                                .foregroundStyle(stamped ? BrandColor.meadow : BrandColor.lineStrong)
                                .accessibilityLabel(Text(stamped ? LocalizedStringKey("competitions.card.stamped") : LocalizedStringKey("competitions.card.notStamped")))
                        }
                    }
                }
            }
            if !data.top.isEmpty {
                VStack(alignment: .leading, spacing: Space.s1) {
                    Text("competitions.card.live").font(.caption.weight(.semibold)).foregroundStyle(BrandColor.inkMuted)
                    ForEach(data.top.prefix(3)) { row in
                        HStack(spacing: Space.s2) {
                            Text(String(row.rank))
                                .font(.subheadline.weight(.bold))
                                .monospacedDigit()
                                .frame(minWidth: 22)
                                .foregroundStyle(row.rank == 1 ? BrandColor.gallopInk : BrandColor.ink)
                            Text(row.name).font(.subheadline.weight(row.me == true ? .bold : .regular)).lineLimit(1)
                            if row.rank == 1 { Image(systemName: "crown.fill").foregroundStyle(BrandColor.gallop).accessibilityHidden(true) }
                            Spacer()
                            Text(CompetitionCopy.score(c, row.score, fmt: fmt)).font(.subheadline).monospacedDigit()
                        }
                        .padding(.horizontal, Space.s2)
                        .padding(.vertical, Space.s1)
                        .background(row.me == true ? BrandColor.meadowSoft : Color.clear, in: .rect(cornerRadius: Radius.md))
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            if let by = data.overtakenBy, c.status == .active {
                Label("competitions.card.overtaken \(by)", systemImage: "arrow.up.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(BrandColor.gallopInk)
            }
        }
    }
}

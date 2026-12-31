import EponaKit
import MapKit
import SwiftUI

/// מרכז שליטה for businesses that sell at their stands only (`channels.online` false) and
/// viewers with `ops:read`: it replaces the chain's Today content. Top to bottom, one idea per
/// card: the date and last update; today's forecast (one big number, against the same weekday
/// when the server sends it); a 2×2 grid (recorded revenue with held Bit/PayBox apart, bunches
/// left, the top stand, workers on shift); the stands on a small map (dots in the stock colour
/// with the number left, tap → the stand); "דורש טיפול עכשיו" (the server's five actions, one
/// tap each); the last three notifications; every stand "12 מתוך 34 זרים" red first; transfers
/// waiting for a stand; the tills and today's discounts. Polled every 20 s
/// (`GET /v1/stall-ops/control`). Green / orange / red only for stock and exceptions.
struct ControlCenterContent: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Bindable var model: ControlCenterModel
    let scope: BusinessScope
    /// The day opening / all-employees buttons, for layouts without the Employees and Stock tabs.
    var quickLinks = true
    @State private var suggestion: StandTransferSuggestionOut?
    @State private var adding: AddStock?
    @State private var proof: ProofPick?
    @State private var bell = false
    @State private var showLeft = false
    @State private var showSold = false
    /// "עוד נתונים": the secondary tiles, the map, the latest alerts and the tills.
    @State private var moreOpen = false
    @State private var allStands = false
    @State private var allActions = false
    /// Counts "רענון" taps that worked, for the short confirmation.
    @State private var refreshed = 0
    @State private var showRefreshed = false
    @Environment(\.dynamicTypeSize) private var typeSize

    /// As many as the site lists before "all" / "N more".
    private static let standsShown = 6
    private static let actionsShown = 3
    /// A route an action pushes (the links push by value).
    @State private var path: ControlRoute?

    struct AddStock: Identifiable, Hashable {
        let worker: UUID
        let branch: UUID?
        var id: UUID { worker }
    }

    struct ProofPick: Identifiable, Hashable {
        let id: UUID
    }

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        ScrollViewReader { proxy in
            VStack(alignment: .leading, spacing: Space.s4) {
                if let problem = model.problem {
                    ProblemBanner(error: problem) { Task { await model.load() } }
                }
                if let notice = model.notice {
                    NoticeBanner(text: ControlCopy.notice(notice))
                        .task(id: notice) {
                            try? await Task.sleep(for: .seconds(4))
                            model.notice = nil
                        }
                }
                // The website's home, in its order: header, the day's buttons, what is unusual today,
                // the money, the units, the leading stand, the stands live, what needs a hand.
                header(model.control)
                dayButtons
                if showRefreshed {
                    NoticeBanner(text: "home.refreshed")
                        .task(id: refreshed) {
                            try? await Task.sleep(for: .seconds(3))
                            if !Task.isCancelled { showRefreshed = false }
                        }
                }
                if let c = model.control {
                    if let closed = c.dayClosed { DayClosedBanner(closed: closed) }
                    if c.scoped {
                        Text("control.scoped").font(.footnote).foregroundStyle(BrandColor.inkMuted)
                    }
                    ActiveHoursBanner()
                    if let line = scope.factors.factors.flatMap({ WeatherLine.of($0, on: c.day) }) {
                        WeatherChip(line: line)
                    }
                    hero(c)
                    methods(c)
                    moneyTiles(c)
                    unitTiles(c)
                    lead(c)
                    stands(c)
                    actions(c, proxy: proxy)
                    if !c.pendingTransfers.isEmpty {
                        pending(c).id("pending")
                    }
                    // "כמה עוד אפשר להרוויח היום": approve in one tap, or open the transfer sheet.
                    EarnMoreCard(
                        control: c, model: model,
                        canAct: app.session.capabilities.supply || app.session.capabilities.manageOps
                    ) { suggestion = $0 }
                    if quickLinks { links }
                    CopilotCard { Task { await model.load() } }
                    moreData(c)
                    DecisionsStrip(model: scope.decisions)
                } else if model.loading || model.problem == nil {
                    ControlSkeleton()
                }
            }
        }
        .onChange(of: refreshed) { _, _ in showRefreshed = true }
        .sensoryFeedback(.success, trigger: refreshed)
        .task {
            if !scope.inbox.loaded { await scope.inbox.load() }
            // The weather line (hidden without a provider or the permission to read it).
            if app.session.capabilities.chain, !scope.factors.loaded { await scope.factors.load() }
            if app.session.capabilities.chain, scope.chain.today == nil { await scope.chain.load() }
        }
        .sheet(item: $suggestion) { s in
            TransferSuggestionSheet(model: model, suggestion: s)
        }
        .sheet(isPresented: $showSold) {
            if let c = model.control {
                SoldTodaySheet(control: c, unit: c.thresholds.unit(locale: AppLocale.current.rawValue))
            }
        }
        .sheet(isPresented: $showLeft) {
            if let c = model.control {
                RemainingSheet(control: c, unit: c.thresholds.unit(locale: AppLocale.current.rawValue))
            }
        }
        .sheet(item: $adding) { a in
            AddStockSheet(model: StockIssueModel(api: app.api, addingFor: a.worker, branch: a.branch)) {
                Task { await model.load() }
            }
        }
        .sheet(item: $proof) { p in
            ProofReviewSheet(model: scope.ops, proofID: p.id)
                .onDisappear { Task { await model.load() } }
        }
        .sheet(isPresented: $bell) {
            NavigationStack {
                NotificationCenterView(scope: scope)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("action.close", systemImage: "xmark") { bell = false }
                        }
                    }
            }
        }
        .navigationDestination(item: $path) { route in
            ControlDestination(route: route, scope: scope)
        }
    }

    // MARK: header

    /// `.cc-hhead`: the title, the day, the last update and the sample-data chip on one side,
    /// "רענון" and the bell on the other.
    private func header(_ c: ControlOut?) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: Space.s3) {
                titles(c)
                Spacer(minLength: Space.s2)
                headerButtons
            }
            VStack(alignment: .leading, spacing: Space.s3) {
                titles(c)
                headerButtons
            }
        }
        .padding(.top, Space.s4)
    }

    private var headerButtons: some View {
        HStack(spacing: Space.s2) {
            RefreshPill { await refresh() }
            BellButton(round: true)
        }
    }

    private func titles(_ c: ControlOut?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("control.title")
                .font(.display(28, relativeTo: .title))
                .foregroundStyle(BrandColor.ink)
                .accessibilityAddTraits(.isHeader)
            if let c {
                Text(verbatim: fmt.weekdayDate(c.day))
                    .font(.sansSemibold(15, relativeTo: .subheadline))
                    .foregroundStyle(BrandColor.ink)
                HStack(spacing: 6) {
                    Circle().fill(BrandColor.meadow).frame(width: 8, height: 8).accessibilityHidden(true)
                    Text("home.updated \(fmt.clock(c.asOf))")
                }
                .font(.sans(13, relativeTo: .caption))
                .foregroundStyle(BrandColor.inkMuted)
                if app.session.capabilities.isOwner, c.demoLoaded == true {
                    DemoChip { await model.load() }.padding(.top, 2)
                }
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    /// Everything on the home again, from the server (nothing is sent or reset).
    private func refresh() async {
        await model.load()
        await scope.inbox.load()
        if app.session.capabilities.chain {
            await scope.chain.load()
            await scope.factors.load()
        }
        if model.problem == nil { refreshed += 1 }
    }

    // MARK: the numbers

    /// `.cc-hero`: "הכנסה בפועל היום", the big number on meadow into sky.
    private func hero(_ c: ControlOut) -> some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            HStack(spacing: Space.s1) {
                Text("control.actualToday").font(.sansSemibold(15, relativeTo: .subheadline))
                InfoTip("home.actualInfo")
            }
            .foregroundStyle(BrandColor.ink)
            Text(verbatim: fmt.whole(model.actualAgorot))
                .font(.display(44, relativeTo: .largeTitle))
                .monospacedDigit()
                .foregroundStyle(BrandColor.ink)
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            if c.heldAgorot > 0 {
                HStack(spacing: 6) {
                    BrandIcon("clock").font(.sans(13))
                    Text("home.heldVerify \(fmt.whole(c.heldAgorot))")
                }
                .font(.sansSemibold(14, relativeTo: .footnote))
                .foregroundStyle(BrandColor.inkMuted)
            }
        }
        .padding(.vertical, Space.s6)
        .padding(.horizontal, Space.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: Radius.lg).fill(BrandColor.surfaceRaised)
            RoundedRectangle(cornerRadius: Radius.lg).fill(LinearGradient(
                colors: [AccentHue.meadow.soft, AccentHue.sky.soft.opacity(0.7)],
                startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(AccentHue.meadow.color.opacity(0.18), lineWidth: 1))
    }

    private static let mainMethods = ["cash", "bit", "paybox"]

    /// `.cc-methods`: cash, Bit and PayBox side by side; any other method in a line under them.
    @ViewBuilder
    private func methods(_ c: ControlOut) -> some View {
        let confirmed = c.confirmedByMethod ?? [:]
        let others = confirmed.filter { !Self.mainMethods.contains($0.key) && $0.value != 0 }.sorted { $0.key < $1.key }
        VStack(alignment: .leading, spacing: Space.s2) {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: Space.s2)) : AnyLayout(HStackLayout(spacing: Space.s2))
            layout {
                ForEach(Self.mainMethods, id: \.self) { m in
                    HomeMethodCard(method: m, amount: confirmed[m] ?? 0, held: c.heldByMethod?[m] ?? 0)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            if !others.isEmpty {
                HStack(spacing: Space.s2) {
                    Text("home.otherMethods")
                    ForEach(others, id: \.key) { m, amount in
                        PaymentMark(method: m, compact: true)
                        Text(verbatim: fmt.whole(amount)).monospacedDigit().foregroundStyle(BrandColor.ink)
                    }
                }
                .font(.sans(13, relativeTo: .caption))
                .foregroundStyle(BrandColor.inkMuted)
            }
        }
    }

    /// Expected and the stock's value left; stands and people at work.
    @ViewBuilder
    private func moneyTiles(_ c: ControlOut) -> some View {
        let unit = c.thresholds.unit(locale: locale)
        let units = c.allocatedUnits ?? 0
        let active = c.standsActive ?? 0
        HomePair {
            HomeTile(hue: .meadow, symbol: "target", label: Text("home.expectedShort"), info: "home.expectedInfo",
                     value: fmt.whole(model.expectedAgorot),
                     sub: units > 0 ? Text("home.expectedSub \(fmt.count(units)) \(unit)") : Text("control.expectedNone"))
            Button { showLeft = true } label: {
                HomeTile(hue: .lilac, symbol: "wallet.bifold", label: Text("home.remainingValue"),
                         value: fmt.whole(c.remainingValueAgorot ?? 0), sub: Text("control.remainingTap"))
            }
            .buttonStyle(.plain)
        }
        HomePair {
            HomeTile(hue: .sky, symbol: "storefront", label: Text("control.standsActive"),
                     value: Bidi.ltr("\(active) / \(c.standsTotal ?? c.stands.count)"),
                     sub: active > 0 ? Text("control.standsActiveSub") : Text("control.standsActiveNone"))
            Button { path = .employees } label: {
                HomeTile(hue: .sun, symbol: "person.2", label: Text("control.active"),
                         value: fmt.count(c.workersActive), sub: Text("control.activeDetail"))
            }
            .buttonStyle(.plain)
        }
    }

    /// `.cc-units`: the units left and sold, with the opening and the additions under them. More
    /// than one counting word (bunches, strawberry boxes): a pair per word, never one sum.
    @ViewBuilder
    private func unitTiles(_ c: ControlOut) -> some View {
        let groups = c.inventory?.byUnit ?? []
        if groups.count > 1 {
            VStack(alignment: .leading, spacing: Space.s4) {
                ForEach(groups) { g in
                    let word = g.unit(locale: locale)
                    VStack(alignment: .leading, spacing: Space.s1) {
                        unitPair(word: word, left: g.left ?? 0, sold: g.sold ?? 0,
                                 sub: Text("home.unitsOutOf \(fmt.count(g.supplied ?? 0)) \(word)"))
                        unitLine(Text("home.unitsLine \(fmt.count(g.opening ?? 0)) \(fmt.count(g.added ?? 0)) \(word)"))
                        if let removed = g.removed, removed > 0 {
                            unitLine(Text("home.unitsRemoved \(fmt.count(removed)) \(word)"))
                        }
                    }
                }
            }
        } else {
            let word = c.thresholds.unit(locale: locale)
            let inv = c.inventory
            let sales = c.salesCount
            VStack(alignment: .leading, spacing: Space.s1) {
                unitPair(word: word, left: inv?.left ?? c.bunchesLeft,
                         sold: inv?.sold ?? max(0, c.bunchesSupplied - c.bunchesLeft),
                         sub: sales > 0
                            ? Text("home.soldSub \(fmt.count(sales)) \(fmt.whole(model.actualAgorot / sales))")
                            : Text("control.salesNone"),
                         info: "home.unitsLeftInfo")
                if let inv {
                    unitLine(Text("home.unitsLine \(fmt.count(inv.opening ?? 0)) \(fmt.count(inv.added ?? 0)) \(word)"))
                    if let removed = inv.removed, removed > 0 {
                        unitLine(Text("home.unitsRemoved \(fmt.count(removed)) \(word)"))
                    }
                    if let moved = inv.movedNet, moved != 0 {
                        unitLine(Text("home.unitsMoved \(fmt.signedCount(moved)) \(word)"))
                    }
                    if let gap = inv.unaccounted, gap != 0 {
                        HStack(spacing: 6) {
                            BrandIcon("exclamationmark.circle").foregroundStyle(BrandColor.warning)
                            Text("home.unitsGap \(fmt.count(abs(gap))) \(word)").foregroundStyle(BrandColor.ink)
                        }
                        .font(.sansSemibold(13, relativeTo: .caption))
                        .padding(.horizontal, Space.s1)
                    }
                }
            }
        }
    }

    private func unitPair(word: String, left: Int, sold: Int, sub: Text, info: LocalizedStringResource? = nil) -> some View {
        HomePair {
            HomeTile(hue: .rose, symbol: "camera.macro", label: Text("home.unitsLeft \(word)"), info: info,
                     value: fmt.count(left))
            Button { showSold = true } label: {
                HomeTile(hue: .meadow, symbol: "receipt", label: Text("home.unitsSold \(word)"),
                         value: fmt.count(sold), sub: sub)
            }
            .buttonStyle(.plain)
        }
        .padding(.bottom, Space.s1)
    }

    private func unitLine(_ text: Text) -> some View {
        text
            .font(.sans(13, relativeTo: .caption))
            .monospacedDigit()
            .foregroundStyle(BrandColor.inkMuted)
            .padding(.horizontal, Space.s1)
    }

    @ViewBuilder
    private func lead(_ c: ControlOut) -> some View {
        let card = HomeLeadCard(top: c.topStand, unit: c.thresholds.unit(locale: locale))
        if let top = c.topStand, app.session.capabilities.chain {
            NavigationLink(value: ControlRoute.stand(top.branchId)) { card }.buttonStyle(.plain)
        } else {
            card
        }
    }

    /// "עוד נתונים": how the expected is computed, the map, the latest alerts and the tills.
    private func moreData(_ c: ControlOut) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.snappy(duration: 0.2)) { moreOpen.toggle() } } label: {
                HStack {
                    Text("control.moreData").font(.sansSemibold(16)).foregroundStyle(BrandColor.ink)
                    Spacer()
                    BrandIcon("chevron.down").foregroundStyle(BrandColor.inkMuted)
                        .rotationEffect(.degrees(moreOpen ? 180 : 0))
                }
                .padding(.horizontal, Space.s4)
                .frame(minHeight: 52)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(Text(moreOpen ? "home.open" : "home.closed"))
            if moreOpen {
                VStack(alignment: .leading, spacing: Space.s4) {
                    ExpectedBreakdownView(lines: c.expectedLines ?? [], unit: c.thresholds.unit(locale: locale))
                    map(c)
                    recentAlerts
                    tills(c)
                }
                .padding(.horizontal, Space.s3)
                .padding(.bottom, Space.s4)
            }
        }
        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
    }

    /// `.cc-daybtns`: open the day across the whole width; closing it and moving stock between
    /// stands half each (a lone one takes the row).
    @ViewBuilder
    private var dayButtons: some View {
        let caps = app.session.capabilities
        let moves = caps.supply || caps.manageOps
        if caps.supply || caps.profit || moves {
            VStack(spacing: Space.s2) {
                if caps.supply {
                    NavigationLink(value: ControlRoute.openDay(worker: nil, branch: nil)) {
                        dayLabel("control.openDay", "shippingbox.and.arrow.backward")
                    }
                    .buttonStyle(.brandPrimary)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Space.s2) { otherDayButtons(caps, moves: moves) }
                    VStack(spacing: Space.s2) { otherDayButtons(caps, moves: moves) }
                }
            }
        }
    }

    @ViewBuilder
    private func otherDayButtons(_ caps: Capabilities, moves: Bool) -> some View {
        if caps.profit {
            NavigationLink(value: ControlRoute.dayEnd) { dayLabel("control.dayEnd", "checkmark.seal") }
                .buttonStyle(.brandSecondary)
        }
        if moves {
            NavigationLink(value: ControlRoute.manualTransfer(from: nil, to: nil)) {
                dayLabel("control.manualTransfer", "arrow.left.arrow.right")
            }
            .buttonStyle(.brandSecondary)
        }
    }

    private func dayLabel(_ title: LocalizedStringKey, _ icon: String) -> some View {
        Label(title, icon: icon)
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 44)
    }

    /// Branch managers' layout (no Employees / Stock tabs): the everyday link to the team.
    private var links: some View {
        HStack(spacing: Space.s2) {
            NavigationLink(value: ControlRoute.employees) {
                Label("control.allEmployees", icon: "person.2")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.brandSecondary)
        }
    }

    // MARK: the map

    @ViewBuilder
    private func map(_ c: ControlOut) -> some View {
        let points = StandPoints.join(c.stands, scope.chain.today?.branches ?? [])
        if !points.isEmpty {
            HomeSection(title: "control.mapTitle", trailing: {
                if app.session.capabilities.chain {
                    NavigationLink(value: ControlRoute.map) { Text("home.allAlerts") }.buttonStyle(.brandGhost).controlSize(.small)
                }
            }) {
                StandMapCard(points: points) { id in
                    if app.session.capabilities.chain { path = .stand(id) }
                }
            }
        }
    }

    // MARK: what to do now

    private func actions(_ c: ControlOut, proxy: ScrollViewProxy) -> some View {
        // Kinds this build doesn't know yet are left out (one tap each needs a known target).
        let known = c.actions.filter { $0.kind != .unknown }
        let shown = allActions ? known : Array(known.prefix(Self.actionsShown))
        return HomeSection(title: "control.actionsTitle") {
            if known.isEmpty {
                Text("control.actionsNone")
                    .font(.sansSemibold(15, relativeTo: .subheadline))
                    .foregroundStyle(BrandColor.inkMuted)
                    .padding(.vertical, Space.s1)
            } else {
                VStack(spacing: 0) {
                    ForEach(shown) { a in
                        ControlActionRow(action: a, unit: c.thresholds.unit(locale: locale), busy: model.busy) {
                            run(a, in: c, proxy: proxy)
                        }
                        if a.id != shown.last?.id { Divider().overlay(BrandColor.line) }
                    }
                }
            }
            if known.count > Self.actionsShown {
                Button { withAnimation(.snappy(duration: 0.2)) { allActions.toggle() } } label: {
                    if allActions { Text("home.actionsLess") } else { Text("home.actionsMore \(fmt.count(known.count - Self.actionsShown))") }
                }
                .buttonStyle(.brandGhost)
                .controlSize(.small)
            }
        }
    }

    /// One tap per action, as on the web: transfer → the suggestion sheet; restock → add stock
    /// for that worker (or open the day); proof → the photo review; cash → the closes; not
    /// opened → the day opening; discount → reviewed at once (`ops:manage`); waiting → the list.
    private func run(_ a: ControlActionOut, in c: ControlOut, proxy: ScrollViewProxy) {
        let caps = app.session.capabilities
        switch a.kind {
        case .transfer:
            suggestion = c.suggestion(for: a)
        case .restock:
            if let worker = a.uuid("worker_id") {
                adding = AddStock(worker: worker, branch: a.uuid("branch_id"))
            } else {
                path = .openDay(worker: nil, branch: a.uuid("branch_id"))
            }
        case .proof:
            if let id = a.uuid("proof_id") { proof = ProofPick(id: id) }
        case .cash:
            path = .closes
        case .unopened:
            path = .openDay(worker: nil, branch: a.uuid("branch_id"))
        case .discount:
            if caps.manageOps, let id = a.uuid("discount_id") {
                Task { await model.reviewDiscount(id) }
            } else if let worker = a.uuid("worker_id") {
                path = .employee(worker)
            }
        case .transferWaiting:
            withAnimation { proxy.scrollTo("pending", anchor: .top) }
        case .presence, .away:
            // "לבדוק עם …": the worker's screen (their presence and absences today).
            if let worker = a.uuid("worker_id") {
                path = .employee(worker)
            } else {
                path = .employees
            }
        case .stockoutSoon:
            // Nothing to move from another stand: more stock for that stand.
            path = .openDay(worker: nil, branch: a.uuid("branch_id"))
        case .rush, .slowdown:
            if caps.chain, let id = a.uuid("branch_id") { path = .stand(id) }
        case .unknown:
            break
        }
    }

    // MARK: recent notifications

    @ViewBuilder
    private var recentAlerts: some View {
        let items = Array(scope.inbox.items.prefix(3))
        if !items.isEmpty {
            HomeSection(title: "control.recentAlerts", trailing: {
                Button("home.allAlerts") { bell = true }.buttonStyle(.brandGhost).controlSize(.small)
            }) {
                VStack(spacing: 0) {
                    ForEach(items) { item in
                        Button { bell = true } label: { RecentAlertRow(item: item) }
                            .buttonStyle(.plain)
                        if item.id != items.last?.id { Divider().overlay(BrandColor.line) }
                    }
                }
            }
        }
    }

    // MARK: stands

    @ViewBuilder
    private func stands(_ c: ControlOut) -> some View {
        if c.nothingHandedOut, c.stands.isEmpty {
            // Empty state with its one action.
            VStack(spacing: Space.s2) {
                AccentChip(symbol: "storefront", color: BrandColor.tintMeadowInk, size: 48)
                Text("control.emptyTitle").font(.title3).foregroundStyle(BrandColor.ink)
                Text("control.emptyBody").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
                if app.session.capabilities.supply {
                    NavigationLink(value: ControlRoute.openDay(worker: nil, branch: nil)) { Text("control.openDay") }
                        .buttonStyle(.brandPrimary)
                        .padding(.top, Space.s2)
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .brandSection()
        } else {
            let t = c.thresholds
            let unit = t.unit(locale: locale)
            let all = model.stands
            let rows = allStands ? all : Array(all.prefix(Self.standsShown))
            HomeSection(title: "home.liveTitle",
                        info: "home.standsInfo \(String(t.greenPct)) \(String(t.redPct)) \(String(t.redUnits)) \(unit)",
                        live: true) {
                VStack(spacing: Space.s2) {
                    ForEach(rows) { s in standRow(s) }
                }
                if all.count > Self.standsShown {
                    Button { withAnimation(.snappy(duration: 0.2)) { allStands.toggle() } } label: {
                        if allStands { Text("home.standsLess") } else { Text("home.standsAll \(fmt.count(all.count))") }
                    }
                    .buttonStyle(.brandGhost)
                    .controlSize(.small)
                }
            }
        }
    }

    @ViewBuilder
    private func standRow(_ s: ControlStandOut) -> some View {
        if app.session.capabilities.chain {
            NavigationLink(value: ControlRoute.stand(s.branchId)) { LiveStandCard(stand: s) }.buttonStyle(.plain)
        } else {
            LiveStandCard(stand: s)
        }
    }

    // MARK: transfers waiting for a stand

    private func pending(_ c: ControlOut) -> some View {
        HomeSection(title: "control.pendingTitle", trailing: {
            NavigationLink(value: ControlRoute.transfers) { Text("home.allAlerts") }.buttonStyle(.brandGhost).controlSize(.small)
        }) {
            ForEach(c.pendingTransfers) { t in
                NavigationLink(value: ControlRoute.transfers) { PendingTransferLine(transfer: t) }.buttonStyle(.plain)
            }
        }
    }

    // MARK: tills

    private func tills(_ c: ControlOut) -> some View {
        HomeSection(title: "control.tills", info: "home.tillsInfo") {
            TillGrid(till: c.till)
            NavigationLink { DiscountsReportScreen() } label: {
                HStack(spacing: 6) {
                    BrandIcon("percent")
                    Group {
                        if c.discountsAgorot > 0 {
                            Text("control.discounts \(fmt.whole(c.discountsAgorot))")
                        } else {
                            Text("control.discountsNone")
                        }
                    }
                    .underline()
                }
                .font(.sansSemibold(14, relativeTo: .footnote))
                .foregroundStyle(BrandColor.meadowStrong)
                .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
        }
    }
}

/// One number per card: the big value, a medium label, a muted line. Fills its grid row so the
/// two cards of a row are the same height; long labels (a stand's name) end with an ellipsis.
struct StatTile: View {
    let value: String
    let label: Text
    let detail: Text
    var chevron = false
    /// The tile's tint and its icon chip (the web's `.cc-tile2--tinted`).
    var hue: AccentHue? = nil
    var symbol: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            if let symbol {
                AccentChip(symbol: symbol, color: (hue ?? .meadow).color, size: 32)
                    .padding(.bottom, Space.s1)
            }
            HStack(alignment: .firstTextBaseline, spacing: Space.s1) {
                Text(verbatim: value)
                    .font(.sansBold(22, relativeTo: .title2).weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(BrandColor.ink)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer(minLength: 0)
                if chevron {
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(BrandColor.lineStrong)
                        .accessibilityHidden(true)
                }
            }
            label
                .font(.subheadline.weight(.medium))
                .foregroundStyle(BrandColor.ink)
                .lineLimit(1)
                .truncationMode(.tail)
            detail
                .font(.caption)
                .foregroundStyle(BrandColor.inkMuted)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(Space.s4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: Radius.lg).fill(BrandColor.surfaceRaised)
            if let hue {
                RoundedRectangle(cornerRadius: Radius.lg).fill(hue.soft.opacity(0.45))
            }
        }
        .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(hue.map { $0.color.opacity(0.16) } ?? BrandColor.line, lineWidth: 1))
        .contentShape(.rect(cornerRadius: Radius.lg))
        .accessibilityElement(children: .combine)
    }
}

/// A notification in the home's short list: severity dot, title on one line, the time.
struct RecentAlertRow: View {
    @Environment(\.fmt) private var fmt
    let item: NotificationOut

    var body: some View {
        HStack(spacing: Space.s3) {
            Circle()
                .fill(StatusTone.severity(item.severity).color)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title(fmt.locale))
                    .font(.subheadline.weight(item.read ? .regular : .semibold))
                    .foregroundStyle(BrandColor.ink)
                    .lineLimit(1)
                if let branch = item.branch, !branch.isEmpty {
                    Text(branch).font(.caption).foregroundStyle(BrandColor.inkMuted).lineLimit(1)
                }
            }
            Spacer(minLength: Space.s2)
            Text(fmt.clock(item.createdAt))
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(BrandColor.inkMuted)
        }
        .padding(.horizontal, Space.s4)
        .padding(.vertical, Space.s3)
        .frame(minHeight: 44)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// The home's shape while the first answer loads (redacted placeholders, same layout).
struct ControlSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            Card {
                Text(verbatim: "צפי הכנסה היום").font(.subheadline)
                Text(verbatim: "₪12,480").font(.display(32, relativeTo: .largeTitle))
                Text(verbatim: "לפי הקצב עד עכשיו").font(.footnote)
            }
            Grid(horizontalSpacing: Space.s2, verticalSpacing: Space.s2) {
                GridRow {
                    StatTile(value: "₪8,320", label: Text(verbatim: "הכנסה"), detail: Text(verbatim: "61 מכירות"))
                    StatTile(value: "346", label: Text(verbatim: "זרים"), detail: Text(verbatim: "מתוך 500"))
                }
                GridRow {
                    StatTile(value: "₪2,140", label: Text(verbatim: "דוכן"), detail: Text(verbatim: "מוביל"))
                    StatTile(value: "18/20", label: Text(verbatim: "עובדים"), detail: Text(verbatim: "במשמרת"))
                }
            }
            RoundedRectangle(cornerRadius: Radius.lg).fill(BrandColor.surfaceSunken).frame(height: 168)
        }
        .redacted(reason: .placeholder)
        .accessibilityLabel(Text("control.loading"))
    }
}

/// One thing to do now: what, in a line, and the one tap that does it.
struct ControlActionRow: View {
    @Environment(\.fmt) private var fmt
    let action: ControlActionOut
    let unit: String
    let busy: Bool
    let go: () -> Void

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        HStack(alignment: .top, spacing: Space.s3) {
            BrandIcon(symbol)
                .font(.sans(17))
                .foregroundStyle(kindColor)
                .frame(width: 36, height: 36)
                .background(AccentHue.background(for: kindColor), in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.s2) {
                // The server's line, from the numbers only; else the same words from its facts.
                (action.sentence(locale: locale).map { Text(verbatim: $0) } ?? text)
                    .font(.sansSemibold(15, relativeTo: .subheadline))
                    .foregroundStyle(BrandColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Button(action: go) { Text(button).frame(minWidth: 60) }
                    .buttonStyle(.brandSecondary)
                    .controlSize(.small)
                    .disabled(busy)
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, Space.s3)
        .padding(.vertical, Space.s3)
        // The exception's colour on a thin edge; never the only signal.
        .overlay(alignment: .leading) { tone.color.frame(width: 3) }
    }

    /// A decorative colour per kind, as on the web (`tints.ts::actionTint`). A proof is a problem.
    private var kindColor: Color {
        switch action.kind {
        case .transfer, .transferWaiting: AccentHue.lilac.color
        case .presence, .away, .unopened, .slowdown: AccentHue.sky.color
        case .restock, .stockoutSoon: AccentHue.rose.color
        case .rush, .discount: AccentHue.sun.color
        case .cash: AccentHue.meadow.color
        case .proof: BrandColor.danger
        case .unknown: BrandColor.inkMuted
        }
    }

    private var tone: Tone {
        switch action.kind {
        case .transfer, .restock, .cash, .stockoutSoon: .danger
        case .proof: action.text("status") == "flagged" ? .danger : .warning
        case .transferWaiting, .slowdown: .info
        case .unopened, .discount, .presence, .away, .rush, .unknown: .warning
        }
    }

    private var symbol: String {
        switch action.kind {
        case .transfer: "arrow.left.arrow.right"
        case .restock: "shippingbox.and.arrow.backward"
        case .proof: "camera.badge.ellipsis"
        case .cash: "banknote"
        case .unopened: "storefront"
        case .discount: "percent"
        case .transferWaiting: "clock"
        case .presence, .away: "figure.walk"
        case .stockoutSoon: "timer"
        case .rush: "chart.line.uptrend.xyaxis"
        case .slowdown: "chart.line.downtrend.xyaxis"
        case .unknown: "exclamationmark.circle"
        }
    }

    /// Minutes away, from whichever fact the server sends.
    private var awayMinutes: Int? {
        for name in ["away_min", "minutes", "away_minutes"] where !action.text(name).isEmpty {
            return action.int(name)
        }
        return nil
    }

    private var who: String {
        let name = action.text("worker")
        let base = name.isEmpty ? String(localized: "control.action.someone") : name
        let number = action.text("worker_number")
        return number.isEmpty ? base : "\(base) \(Bidi.ltr("#\(number)"))"
    }

    private var text: Text {
        let branch = action.text("branch")
        switch action.kind {
        case .transfer:
            let product = locale == "en" && !action.text("product_en").isEmpty ? action.text("product_en") : action.text("product")
            return Text("control.action.transfer \(action.int("quantity")) \(product) \(Place.name(.to, branch, locale: locale))")
        case .restock:
            return Text("control.action.restock \(Place.name(.at, branch, locale: locale)) \(action.int("left")) \(unit)")
        case .proof:
            let method = ControlCopy.method(action.text("method"))
            let amount = fmt.money(action.int("amount_agorot"))
            let at = Place.name(.at, branch, locale: locale)
            return action.text("status") == "flagged"
                ? Text("control.action.proofFlagged \(method) \(amount) \(at)")
                : Text("control.action.proofReview \(method) \(amount) \(at)")
        case .cash:
            return Text("control.action.cash \(who) \(Bidi.ltr(fmt.money(action.int("gap_agorot"))))")
        case .unopened:
            return Text("control.action.unopened \(branch)")
        case .discount:
            return Text("control.action.discount \(action.int("pct")) \(who)")
        case .transferWaiting:
            return Text("control.action.waiting \(Place.name(.at, branch, locale: locale)) \(action.int("quantity"))")
        case .presence, .away:
            if let minutes = awayMinutes {
                return Text("control.action.presence \(who) \(minutes)")
            }
            return Text("control.action.presenceNoMin \(who)")
        case .stockoutSoon:
            let product = locale == "en" && !action.text("product_en").isEmpty ? action.text("product_en") : action.text("product")
            return Text("control.action.stockout \(product) \(Place.name(.at, branch, locale: locale))")
        case .rush:
            return Text("control.action.rush \(Place.name(.at, branch, locale: locale)) \(abs(action.int("pct")))")
        case .slowdown:
            return Text("control.action.slowdown \(Place.name(.at, branch, locale: locale)) \(abs(action.int("pct")))")
        case .unknown:
            return Text("control.action.other")
        }
    }

    private var button: LocalizedStringResource {
        switch action.kind {
        case .transfer: "control.action.transferGo"
        case .restock: "control.action.restockGo"
        case .proof: "control.action.proofGo"
        case .cash: "control.action.cashGo"
        case .unopened: "control.action.unopenedGo"
        case .discount: "control.action.discountGo"
        case .presence, .away: "control.action.presenceGo"
        case .stockoutSoon: "control.action.stockoutGo"
        case .rush, .slowdown: "control.action.standGo"
        case .transferWaiting, .unknown: "control.action.waitingGo"
        }
    }
}

/// `.cc-pending__row`: "2 זר חמניות מתל אביב לנתניה", and that it waits for the other stand.
/// Cancelling is on the transfers' own screen, one tap away.
private struct PendingTransferLine: View {
    let transfer: StandTransferOut

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s3) {
            BrandIcon("arrow.left.arrow.right").font(.sans(16)).foregroundStyle(BrandColor.inkMuted)
            VStack(alignment: .leading, spacing: 2) {
                Text("control.pendingLine \(transfer.quantity) \(transfer.product(locale: locale)) \(Place.name(.from, transfer.fromName, locale: locale)) \(Place.name(.to, transfer.toName, locale: locale))")
                    .font(.sansSemibold(15, relativeTo: .subheadline)).foregroundStyle(BrandColor.ink)
                Text("control.pendingWaiting").font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// "3 גרברות ממחנה 80 ל-BIG · מחכה שהתחנה תאשר שהגיע", with cancel for `supply:manage`.
struct PendingTransferRow: View {
    let transfer: StandTransferOut
    let canCancel: Bool
    let busy: Bool
    let cancel: () -> Void

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        HStack(spacing: Space.s3) {
            ProductThumb(name: transfer.product(locale: locale), path: transfer.photoUrl, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text("control.pendingLine \(transfer.quantity) \(transfer.product(locale: locale)) \(Place.name(.from, transfer.fromName, locale: locale)) \(Place.name(.to, transfer.toName, locale: locale))")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(BrandColor.ink)
                if transfer.status == .pending {
                    Text("control.pendingWaiting").font(.caption).foregroundStyle(BrandColor.inkMuted)
                } else {
                    ToneBadge(text: Text(ControlCopy.transferStatus(transfer.status)), tone: ControlCopy.transferTone(transfer.status))
                }
            }
            Spacer(minLength: 0)
            if canCancel && transfer.status == .pending {
                Button("control.transfer.cancel", role: .destructive, action: cancel)
                    .buttonStyle(.brandSecondary)
                    .controlSize(.small)
                    .disabled(busy)
            }
        }
        .padding(Space.s3)
        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.md))
        .overlay(RoundedRectangle(cornerRadius: Radius.md).strokeBorder(BrandColor.line, lineWidth: 1))
    }
}


/// "שווי מה שנשאר" opened: each product's units left now × its list price, the total (the
/// server's `remaining_lines`, the same numbers as the tile), how "left" is counted from the
/// stock given out, and the stands from the most stock worth to the least.
/// "מה נמכר היום" (the web's `SoldSheet`): units sold per product in its own word, totals per
/// word with the business's first, and each product's day (cash / Bit / PayBox, the counting
/// word) one tap away.
struct SoldTodaySheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fmt) private var fmt
    let control: ControlOut
    let unit: String
    @State private var products: [ProductCardOut] = []
    @State private var day: ProductDayTarget?

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        let words = Dictionary(products.map { ($0.productId, (he: $0.unitHe, en: $0.unitEn)) },
                               uniquingKeysWith: { a, _ in a })
        let lines = SoldSummary.lines(control.soldLines ?? [], words: words, locale: locale, fallback: unit)
        let totals = SoldSummary.byWord(lines, business: unit)
        NavigationStack {
            List {
                Section {
                    if totals.isEmpty {
                        Text("control.salesNone").foregroundStyle(BrandColor.inkMuted)
                    }
                    ForEach(totals, id: \.word) { t in
                        Text("control.soldWord \(t.units) \(t.word)")
                            .font(.title2.weight(.bold)).monospacedDigit()
                    }
                } footer: {
                    Text("control.soldHow")
                }
                if !lines.isEmpty {
                    Section {
                        ForEach(lines) { l in
                            Button {
                                day = ProductDayTarget(id: l.line.productId, branch: nil)
                            } label: {
                                HStack {
                                    Text(l.line.name(locale: locale)).lineLimit(1)
                                    Spacer(minLength: Space.s2)
                                    Text("control.soldLine \(l.line.units) \(l.word) \(fmt.money(l.line.totalAgorot))")
                                        .monospacedDigit()
                                    Image(systemName: "chevron.forward").font(.caption).foregroundStyle(BrandColor.inkMuted)
                                }
                                .foregroundStyle(BrandColor.ink)
                            }
                        }
                    }
                }
            }
            .siteGround()
            .navigationTitle(Text("control.soldTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.close") { dismiss() }
                }
            }
            .task { products = (try? await app.api.send(API.listStallControlProducts())) ?? [] }
            .sheet(item: $day) { t in ProductDayView(target: t) }
        }
    }
}

struct RemainingSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fmt) private var fmt
    let control: ControlOut
    let unit: String

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(fmt.money(ControlMoney.whole(control.remainingValueAgorot ?? 0)))
                        .font(.display(32, relativeTo: .largeTitle))
                        .monospacedDigit()
                        .foregroundStyle(BrandColor.ink)
                } footer: {
                    Text("control.leftHow")
                }
                let lines = control.remainingLines ?? []
                Section {
                    if lines.isEmpty {
                        Text("control.leftNone").foregroundStyle(BrandColor.inkMuted)
                    }
                    ForEach(lines) { l in
                        HStack {
                            Text(l.name(locale: locale)).lineLimit(1)
                            Spacer(minLength: Space.s2)
                            Text(verbatim: Bidi.ltr("\(l.units) × \(fmt.money(l.priceAgorot)) = \(fmt.money(l.totalAgorot))"))
                                .monospacedDigit()
                                .foregroundStyle(BrandColor.ink)
                        }
                    }
                } footer: {
                    if !lines.isEmpty {
                        let sum = ExpectedBreakdown.totals(lines)
                        Text("control.expectedTotal \(sum.units) \(unit) \(fmt.money(sum.totalAgorot))")
                            .monospacedDigit()
                    }
                }
                let stands = control.stands
                    .filter { ($0.remainingValueAgorot ?? 0) > 0 }
                    .sorted { ($0.remainingValueAgorot ?? 0) > ($1.remainingValueAgorot ?? 0) }
                if stands.count > 1 {
                    Section("control.leftByStand") {
                        ForEach(stands, id: \.branchId) { s in
                            HStack {
                                Text(s.name).lineLimit(1)
                                Spacer(minLength: Space.s2)
                                Text(verbatim: Bidi.ltr("\(s.left) \(unit) · \(fmt.money(s.remainingValueAgorot ?? 0))"))
                                    .monospacedDigit()
                                    .foregroundStyle(BrandColor.inkMuted)
                            }
                        }
                    }
                }
            }
            .siteGround()
            .navigationTitle(Text("control.leftTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.close", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// "גשם היום · 30° · בדרך כלל −16% במכירות": today's weather and its learned effect on sales
/// (`WeatherLine`, the same read as the factors screen). Decoration tint only.
struct WeatherChip: View {
    @Environment(\.fmt) private var fmt
    let line: WeatherLine

    private var symbol: String {
        switch line.kind {
        case .rain: "cloud.rain"
        case .heat: "sun.max"
        case .fair: "cloud.sun"
        }
    }

    private var title: LocalizedStringResource {
        switch line.kind {
        case .rain: "control.weather.rain"
        case .heat: "control.weather.heat"
        case .fair: "control.weather.fair"
        }
    }

    var body: some View {
        HStack(spacing: Space.s2) {
            BrandIcon(symbol)
            Text(title)
            if let temp = line.temp {
                Text(verbatim: "·")
                Text(verbatim: Bidi.ltr("\(temp)°"))
            }
            if let pct = line.pct {
                Text(verbatim: "·")
                Text("control.weather.effect \(Bidi.ltr(NumberText.signed(Double(pct), locale: fmt.locale, maxFraction: 0) + "%"))")
            }
        }
        .font(.sansSemibold(14, relativeTo: .footnote))
        .foregroundStyle(BrandColor.tintSkyInk)
        .padding(.horizontal, Space.s3)
        .padding(.vertical, Space.s1)
        .frame(minHeight: 36)
        .background(BrandColor.tintSky, in: .capsule)
        .accessibilityElement(children: .combine)
    }
}

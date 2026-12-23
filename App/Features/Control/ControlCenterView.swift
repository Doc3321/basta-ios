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
                if let c = model.control {
                    // Read top-down like the web's home: the day's two buttons, the weather,
                    // what needs a hand now, the money, the stands; the rest folds away.
                    if app.session.capabilities.isOwner, c.demoLoaded == true {
                        DemoChip { await model.load() }
                    }
                    header(c)
                    if let closed = c.dayClosed { DayClosedBanner(closed: closed) }
                    dayButtons
                    ActiveHoursBanner()
                    if let line = scope.factors.factors.flatMap({ WeatherLine.of($0, on: c.day) }) {
                        WeatherChip(line: line)
                    }
                    // The web's order: money in, by method, the day's numbers, the stands, then what
                    // needs a hand now.
                    hero(c)
                    methods(c)
                    moneyTiles(c)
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
                    // The AI helper and today's likely mistakes, before the folded extras (the web's order).
                    CopilotCard { Task { await model.load() } }
                    DisclosureGroup(isExpanded: $moreOpen) {
                        VStack(alignment: .leading, spacing: Space.s4) {
                            forecast(c)
                            moreTiles(c)
                            map(c)
                            recentAlerts
                            tills(c)
                        }
                        .padding(.top, Space.s2)
                    } label: {
                        Text("control.moreData")
                            .font(.headline)
                            .foregroundStyle(BrandColor.ink)
                            .frame(minHeight: 44)
                    }
                    .padding(.horizontal, Space.s3)
                    .padding(.vertical, Space.s1)
                    .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
                    DecisionsStrip(model: scope.decisions)
                } else if model.loading || model.problem == nil {
                    ControlSkeleton()
                }
            }
        }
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

    /// "יום ב׳, 5 באוקטובר 2026 · עודכן 13:59" under the large title.
    private func header(_ c: ControlOut) -> some View {
        HStack(spacing: Space.s2) {
            LiveDot()
            Text(verbatim: fmt.longDay(c.day))
                .lineLimit(1)
            Text(verbatim: "·")
            Text("control.updated \(fmt.clock(c.asOf))")
                .lineLimit(1)
            if c.scoped {
                Spacer(minLength: Space.s2)
                Text("control.scoped")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(BrandColor.ink)
                    .padding(.horizontal, Space.s2)
                    .padding(.vertical, 2)
                    .background(BrandColor.surfaceSunken, in: .capsule)
            }
        }
        .font(.footnote)
        .foregroundStyle(BrandColor.inkMuted)
        .accessibilityElement(children: .combine)
    }

    // MARK: the forecast

    /// The forecast on a gentle brand gradient (the accent at a low opacity over the raised
    /// surface, so the number keeps full contrast in both themes).
    private func forecast(_ c: ControlOut) -> some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            VStack(alignment: .leading, spacing: Space.s1) {
                HStack(spacing: Space.s2) {
                    AccentChip(symbol: "chart.line.uptrend.xyaxis", color: AccentHue.sun.color, size: 28)
                    Text("control.forecast")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(BrandColor.ink)
                }
                Text(fmt.money(ControlMoney.whole(c.forecastAgorot)))
                    .font(.system(.largeTitle, design: .rounded).weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(BrandColor.ink)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if let pct = model.forecastChangePct {
                    Label {
                        Text("control.forecastVs \(Bidi.ltr(NumberText.signed(Double(pct), locale: fmt.locale, maxFraction: 0) + "%")) \(fmt.weekdayName(c.day))")
                    } icon: {
                        Image(systemName: pct >= 0 ? "arrow.up.right" : "arrow.down.right")
                    }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(BrandColor.inkMuted)
                } else {
                    Text(c.forecastBasis == "stock" ? "control.forecastFromStock" : "control.forecastHint")
                        .font(.footnote).foregroundStyle(BrandColor.inkMuted)
                }
            }
        }
        .padding(Space.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: Radius.lg).fill(BrandColor.surfaceRaised)
            RoundedRectangle(cornerRadius: Radius.lg).fill(AccentHue.sun.soft.opacity(0.45))
        }
        .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(AccentHue.sun.color.opacity(0.18), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    // MARK: the numbers

    /// "הכנסה בפועל היום": the big number on the brand gradient (meadow into sky, `.cc-fc`).
    private func hero(_ c: ControlOut) -> some View {
        VStack(spacing: Space.s2) {
            Text("control.actualToday")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(BrandColor.ink)
            Text(verbatim: fmt.money(ControlMoney.whole(model.actualAgorot)))
                .font(.system(size: 44, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(BrandColor.ink)
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            if c.heldAgorot > 0 {
                Label {
                    Text("control.heldShort \(fmt.money(ControlMoney.whole(c.heldAgorot)))")
                } icon: {
                    Image(systemName: "clock")
                }
                .font(.footnote.weight(.medium))
                .foregroundStyle(BrandColor.inkMuted)
            }
        }
        .padding(.vertical, Space.s6)
        .padding(.horizontal, Space.s4)
        .frame(maxWidth: .infinity)
        .background {
            RoundedRectangle(cornerRadius: Radius.lg).fill(BrandColor.surfaceRaised)
            RoundedRectangle(cornerRadius: Radius.lg).fill(LinearGradient(
                colors: [AccentHue.meadow.soft, AccentHue.sky.soft.opacity(0.7)],
                startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(AccentHue.meadow.color.opacity(0.18), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    /// Cash, Bit and PayBox side by side: confirmed money, what waits for its photo check under it.
    @ViewBuilder
    private func methods(_ c: ControlOut) -> some View {
        if let confirmed = c.confirmedByMethod {
            HStack(alignment: .top, spacing: Space.s2) {
                ForEach(["cash", "bit", "paybox"], id: \.self) { method in
                    let held = c.heldByMethod?[method] ?? 0
                    VStack(alignment: .leading, spacing: Space.s2) {
                        PaymentMark(method: method, compact: true)
                        Text(verbatim: fmt.money(ControlMoney.whole(confirmed[method] ?? 0)))
                            .font(.headline)
                            .monospacedDigit()
                            .foregroundStyle(BrandColor.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        if held > 0 {
                            Label {
                                Text(verbatim: fmt.money(ControlMoney.whole(held)))
                            } icon: {
                                Image(systemName: "clock")
                            }
                            .font(.caption)
                            .foregroundStyle(BrandColor.inkMuted)
                            .accessibilityLabel(Text("control.heldShort \(fmt.money(ControlMoney.whole(held)))"))
                        }
                    }
                    .padding(Space.s3)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
                    .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
                    .accessibilityElement(children: .combine)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The four tiles in the web's colours: expected (meadow) · value left (lilac), active stands
    /// (sky) · people at work (sun). Equal heights per row (`Grid`).
    private func moneyTiles(_ c: ControlOut) -> some View {
        let unit = c.thresholds.unit(locale: locale)
        let units = c.allocatedUnits ?? 0
        let active = c.standsActive ?? 0
        return Grid(horizontalSpacing: Space.s2, verticalSpacing: Space.s2) {
            GridRow {
                StatTile(
                    value: fmt.money(ControlMoney.whole(model.expectedAgorot)),
                    label: Text("control.expected"),
                    detail: units > 0 ? Text("control.expectedSub \(units) \(unit)") : Text("control.expectedNone"),
                    hue: .meadow, symbol: "target")
                Button {
                    showLeft = true
                } label: {
                    StatTile(
                        value: fmt.money(ControlMoney.whole(c.remainingValueAgorot ?? 0)),
                        label: Text("control.remaining"),
                        detail: Text("control.remainingTap"),
                        hue: .lilac, symbol: "wallet.bifold")
                }
                .buttonStyle(.plain)
                .accessibilityHint(Text("control.remainingTap"))
            }
            GridRow {
                StatTile(
                    value: Bidi.ltr("\(active) / \(c.standsTotal ?? c.stands.count)"),
                    label: Text("control.standsActive"),
                    detail: active > 0 ? Text("control.standsActiveSub") : Text("control.standsActiveNone"),
                    hue: .sky, symbol: "storefront")
                Button { path = .employees } label: {
                    StatTile(
                        value: String(c.workersActive),
                        label: Text("control.active"),
                        detail: Text("control.activeDetail"),
                        hue: .sun, symbol: "person.2")
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// Under "עוד נתונים": how the expected is computed, value and bunches left, the top stand
    /// and who's on shift.
    private func moreTiles(_ c: ControlOut) -> some View {
        let unit = c.thresholds.unit(locale: locale)
        return Grid(horizontalSpacing: Space.s2, verticalSpacing: Space.s2) {
            GridRow {
                ExpectedBreakdownView(lines: c.expectedLines ?? [], unit: unit)
                    .gridCellColumns(2)
            }
            GridRow {
                StatTile(
                    value: String(c.bunchesLeft),
                    label: Text("control.leftLabel \(unit)"),
                    detail: c.bunchesSupplied > 0 ? Text("control.ofSupplied \(c.bunchesSupplied)") : Text("control.status.none"),
                    hue: .rose, symbol: "camera.macro")
                StatTile(
                    value: c.topStand.map { fmt.money(ControlMoney.whole($0.salesAgorot)) } ?? "—",
                    label: c.topStand.map { Text(verbatim: $0.name) } ?? Text("control.topNone"),
                    detail: Text("control.top"),
                    hue: .meadow, symbol: "trophy")
            }
            if let groups = c.inventory?.byUnit, groups.count > 1 {
                // Strawberry boxes and bunches apart: one line per counting word.
                GridRow {
                    VStack(alignment: .leading, spacing: Space.s1) {
                        ForEach(groups) { g in
                            Text("control.unitTotals \(g.unit(locale: AppLocale.current.rawValue)) \(g.sold ?? 0) \(g.supplied ?? 0) \(g.left ?? 0)")
                                .font(.subheadline).monospacedDigit()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Space.s3)
                    .background(BrandColor.surfaceSunken, in: .rect(cornerRadius: Radius.md))
                    .gridCellColumns(2)
                }
            }
            GridRow {
                // "מה נמכר היום": each product sold, in its own word (strawberries apart).
                Button { showSold = true } label: {
                    Label("control.soldOpen", systemImage: "chart.bar")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.glass)
                .gridCellColumns(2)
            }
        }
    }

    /// The day's two buttons where an owner looks first: open the day (`supply:manage`) and
    /// close the day (whoever sees the money, like the web's home and employees screen).
    @ViewBuilder
    private var dayButtons: some View {
        let caps = app.session.capabilities
        if caps.supply || caps.profit || caps.manageOps {
            VStack(spacing: Space.s2) {
            HStack(spacing: Space.s2) {
                if caps.supply {
                    NavigationLink(value: ControlRoute.openDay(worker: nil, branch: nil)) {
                        Label("control.openDay", systemImage: "shippingbox.and.arrow.backward")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.glassProminent)
                }
                if caps.profit {
                    NavigationLink(value: ControlRoute.dayEnd) {
                        Label("control.dayEnd", systemImage: "checkmark.seal")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.glass)
                }
            }
            // A manager moves bouquets between stands whenever they choose (manual transfer).
            if caps.supply || caps.manageOps {
                NavigationLink(value: ControlRoute.manualTransfer(from: nil, to: nil)) {
                    Label("control.manualTransfer", systemImage: "arrow.left.arrow.right")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.glass)
            }
            }
        }
    }

    /// Branch managers' layout (no Employees / Stock tabs): the everyday link to the team.
    private var links: some View {
        HStack(spacing: Space.s2) {
            NavigationLink(value: ControlRoute.employees) {
                Label("control.allEmployees", systemImage: "person.2")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.glass)
        }
    }

    // MARK: the map

    @ViewBuilder
    private func map(_ c: ControlOut) -> some View {
        let points = StandPoints.join(c.stands, scope.chain.today?.branches ?? [])
        if !points.isEmpty {
            VStack(alignment: .leading, spacing: Space.s2) {
                HStack {
                    Text("control.mapTitle").sectionTitle()
                    Spacer()
                    if app.session.capabilities.chain {
                        NavigationLink(value: ControlRoute.map) { Text("action.seeAll") }
                            .font(.subheadline.weight(.medium))
                    }
                }
                StandMapCard(points: points) { id in
                    if app.session.capabilities.chain { path = .stand(id) }
                }
            }
        }
    }

    // MARK: what to do now

    private func actions(_ c: ControlOut, proxy: ScrollViewProxy) -> some View {
        // Kinds this build doesn't know yet are left out (one tap each needs a known target).
        let shown = Array(c.actions.filter { $0.kind != .unknown }.prefix(5))
        return VStack(alignment: .leading, spacing: Space.s2) {
            Text("control.actionsTitle").sectionTitle()
            if shown.isEmpty {
                Label("control.actionsNone", systemImage: "checkmark.seal")
                    .font(.subheadline)
                    .foregroundStyle(BrandColor.inkMuted)
                    .padding(.vertical, Space.s2)
            } else {
                VStack(spacing: 0) {
                    ForEach(shown) { a in
                        ControlActionRow(action: a, unit: c.thresholds.unit(locale: locale), busy: model.busy,
                                         suggestion: c.suggestion(for: a)) {
                            run(a, in: c, proxy: proxy)
                        }
                        if a.id != shown.last?.id { Divider().padding(.leading, Space.s12) }
                    }
                }
                .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
                .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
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
            VStack(alignment: .leading, spacing: Space.s2) {
                HStack {
                    Text("control.recentAlerts").sectionTitle()
                    Spacer()
                    Button("action.seeAll") { bell = true }
                        .font(.subheadline.weight(.medium))
                }
                VStack(spacing: 0) {
                    ForEach(items) { item in
                        Button { bell = true } label: { RecentAlertRow(item: item) }
                            .buttonStyle(.plain)
                        if item.id != items.last?.id { Divider().padding(.leading, Space.s8) }
                    }
                }
                .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
                .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
            }
        }
    }

    // MARK: stands

    private func stands(_ c: ControlOut) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text("control.standsTitle").sectionTitle()
            if c.nothingHandedOut {
                // Empty state with its one action.
                VStack(alignment: .leading, spacing: Space.s2) {
                    Text("control.emptyTitle").font(.headline).foregroundStyle(BrandColor.ink)
                    Text("control.emptyBody").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
                    if app.session.capabilities.supply {
                        NavigationLink(value: ControlRoute.openDay(worker: nil, branch: nil)) {
                            Text("control.openDay").frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.glassProminent)
                    }
                }
                .padding(Space.s4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
                .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
            } else {
                let unit = c.thresholds.unit(locale: locale)
                let rows = model.stands
                VStack(spacing: 0) {
                    ForEach(rows) { s in
                        standRow(s, unit: unit)
                        if s.id != rows.last?.id { Divider().padding(.leading, Space.s8) }
                    }
                }
                .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
                .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
                Text("control.standsInfo \(c.thresholds.greenPct) \(c.thresholds.redPct) \(c.thresholds.redUnits) \(unit)")
                    .font(.caption)
                    .foregroundStyle(BrandColor.inkMuted)
            }
        }
    }

    @ViewBuilder
    private func standRow(_ s: ControlStandOut, unit: String) -> some View {
        let row = ControlStandRow(stand: s, unit: unit)
        if app.session.capabilities.chain {
            NavigationLink(value: ControlRoute.stand(s.branchId)) { row }.buttonStyle(.plain)
        } else {
            row
        }
    }

    // MARK: transfers waiting for a stand

    private func pending(_ c: ControlOut) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack {
                Text("control.pendingTitle").sectionTitle()
                Spacer()
                NavigationLink(value: ControlRoute.transfers) { Text("action.seeAll") }
                    .font(.subheadline.weight(.medium))
            }
            ForEach(c.pendingTransfers) { t in
                PendingTransferRow(transfer: t, canCancel: app.session.capabilities.supply, busy: model.busy) {
                    Task { await model.cancel(t) }
                }
            }
        }
    }

    // MARK: tills

    private func tills(_ c: ControlOut) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text("control.tills").sectionTitle()
            TillGrid(till: c.till)
            Label {
                if c.discountsAgorot > 0 {
                    Text("control.discounts \(fmt.money(ControlMoney.whole(c.discountsAgorot)))")
                } else {
                    Text("control.discountsNone")
                }
            } icon: {
                Image(systemName: "percent")
            }
            .font(.footnote)
            .foregroundStyle(BrandColor.inkMuted)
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
                    .font(.system(.title2, design: .rounded).weight(.bold))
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
            Text(verbatim: "יום ב׳, 5 באוקטובר · 13:59").font(.footnote)
            Card {
                Text(verbatim: "צפי הכנסה היום").font(.subheadline)
                Text(verbatim: "₪12,480").font(.system(.largeTitle, design: .rounded).weight(.bold))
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

/// One stand: dot, name, "12 מתוך 34 זרים", who is on shift. Red first (the list's order).
struct ControlStandRow: View {
    @Environment(\.fmt) private var fmt
    let stand: ControlStandOut
    let unit: String

    var body: some View {
        HStack(spacing: Space.s3) {
            StatusDot(status: stand.status)
            VStack(alignment: .leading, spacing: 2) {
                Text(stand.name).font(.body.weight(.semibold)).foregroundStyle(BrandColor.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Group {
                    if stand.workers.isEmpty {
                        Text("control.nobody")
                    } else {
                        Text(stand.workers.joined(separator: ", "))
                    }
                }
                .font(.footnote)
                .foregroundStyle(BrandColor.inkMuted)
                .lineLimit(1)
                if let expected = stand.expectedAgorot, expected > 0 {
                    Text("control.standMoney \(fmt.money(ControlMoney.whole(expected))) \(fmt.money(ControlMoney.whole(stand.actualAgorot ?? 0)))")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(BrandColor.inkMuted)
                        .lineLimit(1)
                }
                if let soon = stand.soonest {
                    HStack(spacing: Space.s1) {
                        Text(soon.name(locale: AppLocale.current.rawValue))
                            .foregroundStyle(BrandColor.ink)
                        EtaLabel(minutes: soon.etaMin, at: soon.etaAt, confidence: soon.confidence)
                    }
                    .font(.caption)
                    .lineLimit(1)
                }
            }
            Spacer(minLength: Space.s2)
            StockFraction(left: stand.left, supplied: stand.supplied, unit: unit)
                .font(.subheadline)
                .foregroundStyle(BrandColor.ink)
        }
        .padding(.horizontal, Space.s4)
        .padding(.vertical, Space.s3)
        .frame(minHeight: 48)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// One thing to do now: what, in a line, and the one tap that does it.
struct ControlActionRow: View {
    @Environment(\.fmt) private var fmt
    let action: ControlActionOut
    let unit: String
    let busy: Bool
    /// For a transfer: the suggestion it points at (the server's sentence, "המלצה חכמה", pace).
    var suggestion: StandTransferSuggestionOut? = nil
    let go: () -> Void

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        HStack(spacing: Space.s3) {
            // The kind's own colour in a chip; the exception's colour stays on the thin edge.
            AccentChip(symbol: symbol, color: kindColor, size: 32)
            VStack(alignment: .leading, spacing: Space.s1) {
                if let suggestion {
                    SmartTransferTags(suggestion: suggestion)
                    Text(suggestion.sentence(locale: locale))
                } else if let sentence = action.sentence(locale: locale) {
                    // The server's line, from the numbers only.
                    Text(verbatim: sentence)
                } else {
                    text
                }
            }
            .font(.subheadline)
            .foregroundStyle(BrandColor.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: go) {
                Text(button).font(.subheadline.weight(.semibold)).frame(minHeight: 32)
            }
            .buttonStyle(.glass)
            .disabled(busy)
        }
        .padding(.horizontal, Space.s3)
        .padding(.vertical, Space.s3)
        .overlay(alignment: .leading) {
            // A thin edge in the exception's colour (red / orange); never the only signal.
            Rectangle().fill(tone.color).frame(width: 3).padding(.vertical, Space.s2)
        }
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
                    .buttonStyle(.glass)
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
                        .font(.system(.largeTitle, design: .rounded).weight(.bold))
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
            Image(systemName: symbol)
            Text(title)
            if let temp = line.temp {
                Text(verbatim: "· " + Bidi.ltr("\(temp)°"))
            }
            if let pct = line.pct {
                Text(verbatim: "·")
                Text("control.weather.effect \(Bidi.ltr(NumberText.signed(Double(pct), locale: fmt.locale, maxFraction: 0) + "%"))")
            }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(BrandColor.tintSkyInk)
        .padding(.horizontal, Space.s3)
        .padding(.vertical, Space.s1)
        .frame(minHeight: 36)
        .background(BrandColor.tintSky, in: .capsule)
        .accessibilityElement(children: .combine)
    }
}

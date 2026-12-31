import EponaKit
import SwiftUI

/// "סגירות קופה" (the site's `/ops/closes`): a day, and per stand its employees' closes, the
/// stand's own close, and each one's details with approve and reopen.
struct ClosesReviewView: View {
    @Environment(AppModel.self) private var app
    let model: OpsModel
    @State private var forceBranch: UUID?
    @State private var open: Opened?

    private struct Opened: Identifiable {
        let id: UUID
    }

    /// The stands in the order the server lists their closes.
    private var stands: [(id: UUID, name: String)] {
        var seen = Set<UUID>()
        return model.closes.compactMap { seen.insert($0.branchId).inserted ? ($0.branchId, $0.branchName) : nil }
    }

    var body: some View {
        SitePage(title: Text("closes.title")) {
            SiteDay(label: "closes.day", day: Binding(
                get: { model.closesDay ?? JerusalemTime.today() },
                set: { day in Task { await model.showCloses(day: day) } }))
            OpsTabs(current: "/ops/closes")
            if let problem = model.problem, !model.stationsOpen {
                ProblemBanner(error: problem) { Task { await model.loadCloses() } }
            }
            if !model.closesLoaded {
                if model.problem == nil { ProgressView().frame(maxWidth: .infinity, minHeight: 200) }
            } else if model.closes.isEmpty {
                EmptyState(title: "closes.emptyTitle", message: "closes.emptyBody", symbol: "checkmark.seal")
            }
            ForEach(stands, id: \.id) { stand in card(stand.id, stand.name) }
        }
        .refreshable { await model.loadCloses() }
        .task { await model.loadCloses() }
        .sheet(item: $open) { CloseDetailSheet(model: model, id: $0.id) }
        .confirmationDialog("closes.forceConfirm", isPresented: Binding(get: { forceBranch != nil }, set: { if !$0 { forceBranch = nil } }),
                            titleVisibility: .visible) {
            Button("closes.closeBranch", role: .destructive) {
                if let branch = forceBranch { close(branch, force: true) }
                forceBranch = nil
            }
        }
    }

    private func card(_ id: UUID, _ name: String) -> some View {
        let stations = model.stationCloses.filter { $0.branchId == id }
        let branch = model.branchCloses.first { $0.branchId == id }
        return VStack(alignment: .leading, spacing: Space.s3) {
            HStack(alignment: .top, spacing: Space.s3) {
                VStack(alignment: .leading, spacing: Space.s1) {
                    Text(verbatim: name).font(.display(18, relativeTo: .headline)).foregroundStyle(BrandColor.ink)
                        .accessibilityAddTraits(.isHeader)
                    Group {
                        if let branch { Text(Self.branchStatus(branch.status)) } else {
                            Text("closes.stationsClosed \(stations.count { $0.status != "reopened" })")
                        }
                    }
                    .font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
                }
                Spacer(minLength: 0)
                if let branch, branch.status != "reopened" {
                    Button("closes.review") { open = Opened(id: branch.id) }
                        .buttonStyle(.brandSecondary).controlSize(.small)
                } else if app.session.capabilities.closeBranch {
                    Button("closes.closeBranch") { close(id, force: false) }
                        .buttonStyle(.brandPrimary).controlSize(.small)
                        .disabled(model.busy)
                }
            }
            ForEach(stations) { c in
                Button { open = Opened(id: c.id) } label: { CloseRow(close: c) }
                    .buttonStyle(.plain)
            }
        }
        .brandSection()
    }

    private func close(_ branch: UUID, force: Bool) {
        Task {
            if let out = await model.closeBranch(branch, force: force) {
                open = Opened(id: out.id)
            } else if model.stationsOpen, !force {
                forceBranch = branch
            }
        }
    }

    static func branchStatus(_ status: String) -> LocalizedStringKey {
        switch status {
        case "approved": "closes.branchStatus.approved"
        case "reopened": "closes.branchStatus.reopened"
        default: "closes.branchStatus.submitted"
        }
    }
}

/// `.so-closerow`: who, how much, what is missing and where the close stands.
struct CloseRow: View {
    @Environment(\.fmt) private var fmt
    let close: CloseOut

    var body: some View {
        WrapRow(spacing: Space.s2) {
            Text(verbatim: close.workerName ?? "").font(.sans(16)).foregroundStyle(BrandColor.ink)
            Text(verbatim: fmt.money(close.salesAgorot)).font(.sans(16)).monospacedDigit().foregroundStyle(BrandColor.ink)
            if close.missingUnits > 0 {
                ToneBadge(text: Text("closes.missingN \(close.missingUnits)"), tone: .danger)
            } else {
                ToneBadge(text: Text("closes.noMissing"), tone: .success)
            }
            let cash = close.gaps["cash"] ?? 0
            if CloseMath.kind(cash, tolerance: 2000) != .even {
                ToneBadge(text: Text("closes.cashGap \(fmt.money(abs(cash)))"), tone: .warning)
            }
            switch close.status {
            case "approved": ToneBadge(text: Text("closes.status.approved"), tone: .success)
            case "reopened": ToneBadge(text: Text("closes.status.reopened"), tone: .neutral)
            default: ToneBadge(text: Text("closes.status.submitted"), tone: .info)
            }
        }
        .padding(Space.s2)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .background(BrandColor.surface, in: .rect(cornerRadius: Radius.md))
        .overlay(RoundedRectangle(cornerRadius: Radius.md).strokeBorder(BrandColor.line, lineWidth: 1))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// One close: the three numbers, money and products against what was expected, approve or reopen.
private struct CloseDetailSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fmt) private var fmt
    let model: OpsModel
    let id: UUID
    @State private var reopening = false
    @State private var reason = ""

    private var close: CloseOut? { model.closes.first { $0.id == id } }

    var body: some View {
        NavigationStack {
            SitePage(title: title) {
                if let problem = model.problem { ProblemBanner(error: problem) }
                if let c = close { detail(c) }
            }
            .safeAreaInset(edge: .bottom) { if let c = close, c.status != "reopened" { actions(c) } }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("action.close", systemImage: "xmark") { dismiss() } }
            }
            .alert("closes.reopen", isPresented: $reopening) {
                TextField("closes.reopenReason", text: $reason)
                Button("closes.reopenConfirm", role: .destructive) {
                    guard let c = close else { return }
                    Task {
                        if await model.reopen(c, reason: reason) { reason = "" }
                    }
                }
                .disabled(reason.trimmingCharacters(in: .whitespacesAndNewlines).count < 2)
                Button("action.cancel", role: .cancel) {}
            } message: {
                Text("closes.reopenNote")
            }
        }
        .interactiveDismissDisabled(model.busy)
    }

    private var title: Text {
        guard let c = close else { return Text("closes.loading") }
        return c.scope == "branch" ? Text("closes.branchTitle \(c.branchName)")
            : Text(verbatim: "\(c.workerName ?? "") · \(c.branchName)")
    }

    @ViewBuilder
    private func detail(_ c: CloseOut) -> some View {
        HStack(spacing: Space.s2) {
            tile("closes.sales", Text(verbatim: fmt.money(c.salesAgorot)))
            tile("closes.expenses", Text(verbatim: fmt.money(c.expensesAgorot)))
            tile("closes.missing", Text("closes.units \(c.missingUnits)"), alert: c.missingUnits > 0)
        }
        .fixedSize(horizontal: false, vertical: true)
        SiteCard(title: "closes.money") {
            table(["closes.method", "closes.expected", "closes.reported", "closes.gap"]) {
                ForEach(CloseMethod.allCases.filter { c.expected[$0.rawValue] != nil }, id: \.self) { m in
                    GridRow {
                        Text(CloseCopy.name(m))
                        Text(verbatim: fmt.money(c.expected[m.rawValue] ?? 0))
                        Text(verbatim: fmt.money(c.reported[m.rawValue] ?? 0))
                        GapText(agorot: c.gaps[m.rawValue] ?? 0)
                    }
                }
            }
        }
        if !c.products.isEmpty {
            SiteCard(title: "closes.products") {
                table(["closes.product", "closes.expected", "closes.counted", "closes.missing"]) {
                    ForEach(c.products) { p in
                        GridRow {
                            Text(verbatim: AppLocale.current.rawValue == "en" && !p.nameEn.isEmpty ? p.nameEn : p.nameHe)
                            Text(verbatim: String(p.expected))
                            Text(verbatim: String(p.counted))
                            Text(verbatim: p.missing > 0 ? String(p.missing) : "—")
                                .foregroundStyle(p.missing > 0 ? BrandColor.danger : BrandColor.inkMuted)
                        }
                    }
                }
            }
        }
        if c.scope == "branch" {
            let stations = model.stationCloses.filter { $0.branchId == c.branchId }
            if !stations.isEmpty {
                SiteCard(title: "closes.stations") {
                    table([]) {
                        ForEach(stations) { s in
                            GridRow {
                                Text(verbatim: s.workerName ?? "")
                                Text(verbatim: fmt.money(s.salesAgorot))
                                Text("closes.units \(s.missingUnits)")
                            }
                        }
                    }
                }
            }
            if let names = c.openStations, !names.isEmpty {
                Text("closes.openStations \(names.joined(separator: ", "))")
                    .font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
            }
        }
        if let note = c.note, !note.isEmpty { Text(verbatim: note).font(.sans(15, relativeTo: .subheadline)) }
        Text("closes.submittedAt \(fmt.dateTime(c.submittedAt))")
            .font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
    }

    private func tile(_ label: LocalizedStringKey, _ value: Text, alert: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
            value.font(.display(18, relativeTo: .headline)).monospacedDigit()
                .foregroundStyle(alert ? BrandColor.danger : BrandColor.ink)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(Space.s3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    private func table<Rows: View>(_ heads: [LocalizedStringKey], @ViewBuilder rows: () -> Rows) -> some View {
        Grid(alignment: .leading, horizontalSpacing: Space.s3, verticalSpacing: Space.s3) {
            if !heads.isEmpty {
                GridRow {
                    ForEach(Array(heads.enumerated()), id: \.offset) { index, head in
                        Text(head).font(.sansSemibold(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
                            .frame(maxWidth: index == 0 ? .infinity : nil, alignment: .leading)
                    }
                }
            }
            rows()
        }
        .font(.sans(15, relativeTo: .subheadline))
        .monospacedDigit()
        .foregroundStyle(BrandColor.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func actions(_ c: CloseOut) -> some View {
        HStack(spacing: Space.s2) {
            if c.status == "submitted", app.session.capabilities.closeBranch {
                Button { Task { await model.approve(c) } } label: {
                    Text("closes.approve").frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.brandPrimary)
            }
            if app.session.capabilities.manageOps {
                Button { reopening = true } label: {
                    Text("closes.reopen").frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.brandSecondary)
            }
        }
        .disabled(model.busy)
        .padding(Space.s4)
        .background(BrandColor.surface)
    }
}

/// The site's `OpsNav`: the stand management pages as underlined links that wrap.
struct OpsTabs: View {
    @Environment(AppModel.self) private var app
    let current: String

    private var items: [(path: String, title: LocalizedStringKey)] {
        let caps = app.session.capabilities
        var out: [(path: String, title: LocalizedStringKey)] = []
        if caps.ops { out.append(("/ops/employees", "opsNav.employees")) }
        if caps.supply { out.append(("/ops/open-day", "opsNav.openDay")) }
        out.append(("/ops/closes", "opsNav.closes"))
        if caps.ops {
            out.append(("/ops/rankings", "opsNav.rankings"))
            out.append(("/ops/handovers", "opsNav.handovers"))
            out.append(("/ops/competitions", "opsNav.competitions"))
        }
        if caps.manageOps { out.append(("/ops/preview", "opsNav.preview")) }
        return out
    }

    var body: some View {
        WrapRow(spacing: Space.s1) {
            ForEach(items, id: \.path) { item in
                let on = item.path == current
                Button { if !on { app.open(webPath: item.path) } } label: {
                    Text(item.title).font(.sansSemibold(16)).foregroundStyle(on ? BrandColor.ink : BrandColor.inkMuted)
                        .padding(.horizontal, Space.s3)
                        .frame(minHeight: 44)
                        .overlay(alignment: .bottom) { if on { BrandColor.meadow.frame(height: 2) } }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { BrandColor.line.frame(height: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("opsNav.label"))
    }
}

/// The site's date field, up to today (Israel's day whatever the phone's zone).
struct SiteDay: View {
    let label: LocalizedStringKey
    @Binding var day: LocalDate

    private static let zone = TimeZone(identifier: "Asia/Jerusalem") ?? .current
    private static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone
        return c
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            Text(label).font(.sansSemibold(14, relativeTo: .footnote)).foregroundStyle(BrandColor.ink)
                .accessibilityHidden(true)
            DatePicker(selection: Binding(
                get: { JerusalemTime.start(of: day) },
                set: { day = JerusalemTime.day(of: $0) }), in: ...Date(), displayedComponents: .date) { Text(label) }
                .labelsHidden()
                .datePickerStyle(.compact)
                .tint(BrandColor.meadow)
                .environment(\.timeZone, Self.zone)
                .environment(\.calendar, Self.calendar)
                .frame(minHeight: 44)
        }
    }
}

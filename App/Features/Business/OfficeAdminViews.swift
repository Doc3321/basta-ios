import Charts
import EponaKit
import SwiftUI

// The payments ledger, the stands comparison and the office team, from the same endpoints as
// the web's `/payments`, `/chain/compare` and `/settings/staff`. Content sits on solid token
// surfaces; glass stays on the controls (filters, the confirm buttons).

// MARK: - payments ledger

/// "תשלומים" (the business's record of money it received: online, cash, transfer, Bit,
/// card terminal). Managers (`payments:manage`) can refund a paid one. Nothing is sold here.
struct PaymentsLedgerScreen: View {
    @Environment(AppModel.self) private var app
    @State private var model: PaymentsLedgerModel?

    var body: some View {
        Group {
            if let model { PaymentsLedgerView(model: model) } else { ProgressView() }
        }
        .navigationTitle(Text("payments.title"))
        .task {
            if model == nil { model = PaymentsLedgerModel(api: app.api) }
            await model?.load()
        }
    }
}

struct PaymentsLedgerView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Bindable var model: PaymentsLedgerModel
    @State private var confirming: PaymentOut?

    private var canManage: Bool {
        let caps = app.session.capabilities
        return caps.isOwner || caps.permissions.contains("payments:manage")
    }

    var body: some View {
        SitePage(title: Text("payments.title")) {
            SiteSections {
                if let problem = model.problem {
                    ProblemBanner(error: problem) { Task { await model.load() } }
                        .sitePlain()
                }
                Section {
                    if let s = model.summary {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: Space.s3), GridItem(.flexible())], spacing: Space.s3) {
                            StatPill(title: "payments.gross", value: fmt.money(s.grossAgorot))
                            StatPill(title: "payments.fees", value: fmt.money(s.feesAgorot))
                            StatPill(title: "payments.net", value: fmt.money(s.netAgorot), tone: .success)
                            StatPill(title: "payments.count", value: String(s.payments))
                        }
                        .sitePlain()
                    } else {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                } footer: {
                    Text("payments.monthNote")
                }
                Section {
                    Picker("payments.status", selection: Binding(
                        get: { model.status }, set: { s in Task { await model.filter(s) } })) {
                        Text("payments.all").tag(PaymentStatus?.none)
                        ForEach([PaymentStatus.succeeded, .pending, .refunded, .failed], id: \.self) { s in
                            Text(PaymentsCopy.status(s)).tag(PaymentStatus?.some(s))
                        }
                    }
                    .pickerStyle(.segmented)
                    .sitePlain()
                }
                Section {
                    if let payments = model.payments {
                        if payments.isEmpty {
                            ContentUnavailableView {
                                Label("payments.emptyTitle", icon: "creditcard")
                            } description: {
                                Text("payments.emptyBody")
                            }
                        }
                        if !payments.isEmpty { SiteLazyRows(items: payments) { p in row(p) } }
                    } else {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .background(Backdrop())
        .refreshable { await model.load() }
        .confirmationDialog(
            Text("payments.refundTitle"),
            isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
            titleVisibility: .visible,
            presenting: confirming
        ) { p in
            Button("payments.refund", role: .destructive) {
                Task { await model.refund(p) }
            }
        } message: { p in
            Text("payments.refundConfirm \(fmt.money(p.amountAgorot))")
        }
    }

    private func row(_ p: PaymentOut) -> some View {
        HStack(alignment: .top, spacing: Space.s3) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: p.description).font(.body.weight(.semibold)).lineLimit(2)
                HStack(spacing: Space.s2) {
                    Text(PaymentsCopy.method(p.method))
                    if let at = p.paidAt { Text(verbatim: fmt.dateTime(at)) }
                }
                .font(.caption)
                .foregroundStyle(BrandColor.inkMuted)
                if p.platformFeeAgorot > 0 {
                    Text("payments.feeOf \(fmt.money(p.platformFeeAgorot))")
                        .font(.caption).foregroundStyle(BrandColor.inkMuted)
                }
            }
            Spacer(minLength: Space.s2)
            VStack(alignment: .trailing, spacing: Space.s1) {
                Text(fmt.money(p.amountAgorot)).font(.headline).monospacedDigit()
                ToneBadge(text: Text(PaymentsCopy.status(p.state)), tone: PaymentsCopy.tone(p.state))
                if canManage && p.state == .succeeded {
                    Button("payments.refund") { confirming = p }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.brandSecondary)
                        .controlSize(.small)
                        .disabled(!model.canRefund(p))
                }
            }
        }
        .padding(.vertical, Space.s1)
        .accessibilityElement(children: .combine)
    }
}

enum PaymentsCopy {
    static func status(_ s: PaymentStatus) -> LocalizedStringResource {
        switch s {
        case .succeeded: "payments.status.succeeded"
        case .pending: "payments.status.pending"
        case .failed: "payments.status.failed"
        case .refunded: "payments.status.refunded"
        case .unknown: "payments.status.unknown"
        }
    }

    static func tone(_ s: PaymentStatus) -> Tone {
        switch s {
        case .succeeded: .success
        case .pending: .warning
        case .failed: .danger
        case .refunded, .unknown: .neutral
        }
    }

    static func method(_ m: String) -> LocalizedStringResource {
        switch m {
        case "cash": "payments.method.cash"
        case "transfer": "payments.method.transfer"
        case "bit": "payments.method.bit"
        case "card_terminal": "payments.method.cardTerminal"
        case "other": "payments.method.other"
        default: "payments.method.online"
        }
    }
}

// MARK: - stands comparison

/// "השוואת דוכנים": the ranking, totals against the previous period, sales by day and the
/// stands' table, for a preset or a custom range.
struct ChainCompareScreen: View {
    @Environment(AppModel.self) private var app
    @State private var model: ChainCompareModel?

    var body: some View {
        Group {
            if let model { ChainCompareView(model: model) } else { ProgressView() }
        }
        .navigationTitle(Text("compare.title"))
        .task {
            if model == nil { model = ChainCompareModel(api: app.api) }
            if model?.data == nil { await model?.load() }
        }
    }
}

struct ChainCompareView: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: ChainCompareModel

    var body: some View {
        SitePage(title: Text("compare.title")) {
            SiteSections {
                Section {
                    Picker("compare.range", selection: Binding(
                        get: { model.preset }, set: { p in if let p { Task { await model.choose(p) } } })) {
                        ForEach(ComparePreset.allCases, id: \.self) { p in
                            Text(CompareCopy.preset(p)).tag(ComparePreset?.some(p))
                        }
                    }
                    .pickerStyle(.segmented)
                    DatePicker("compare.from", selection: dateBinding(\.start, isStart: true),
                               in: ...JerusalemTime.start(of: model.today), displayedComponents: .date)
                        .environment(\.timeZone, JerusalemTime.zone)
                    DatePicker("compare.to", selection: dateBinding(\.end, isStart: false),
                               in: ...JerusalemTime.start(of: model.today), displayedComponents: .date)
                        .environment(\.timeZone, JerusalemTime.zone)
                }
                if let problem = model.problem {
                    ProblemBanner(error: problem) { Task { await model.load() } }
                        .sitePlain()
                }
                if let data = model.data {
                    totals(data)
                    ranking(data)
                    daily(data)
                    table(data)
                } else if model.loading {
                    ProgressView().frame(maxWidth: .infinity).sitePlain()
                }
            }
        }
        .background(Backdrop())
        .refreshable { await model.load() }
    }

    private func dateBinding(_ key: KeyPath<ChainCompareModel, LocalDate>, isStart: Bool) -> Binding<Date> {
        Binding(
            get: { JerusalemTime.start(of: model[keyPath: key]).addingTimeInterval(12 * 3600) },
            set: { picked in
                let day = JerusalemTime.day(of: picked)
                Task {
                    if isStart {
                        await model.setRange(start: day, end: model.end)
                    } else {
                        await model.setRange(start: model.start, end: day)
                    }
                }
            })
    }

    private func totals(_ d: ComparisonOut) -> some View {
        Section {
            let change = fmt.change(d.salesAgorot, vs: d.previousAgorot)
            MetricTile(title: "compare.total", value: fmt.money(d.salesAgorot),
                       change: change.map { String(localized: "compare.vsPrevious \($0)") },
                       positive: d.salesAgorot >= d.previousAgorot)
                .sitePlain()
            LazyVGrid(columns: [GridItem(.flexible(), spacing: Space.s3), GridItem(.flexible())], spacing: Space.s3) {
                StatPill(title: "compare.transactions", value: String(d.transactions))
                StatPill(title: "compare.avgBasket",
                         value: fmt.money(CompareMath.averageBasket(d.salesAgorot, transactions: d.transactions)))
                if d.showsOnline {
                    StatPill(title: "compare.onlineShare",
                             value: NumberText.percent(CompareMath.share(d.onlineAgorot, d.salesAgorot), locale: fmt.locale))
                }
            }
            .sitePlain()
        }
    }

    private func ranking(_ d: ComparisonOut) -> some View {
        Section("compare.ranking") {
            ForEach(Array(d.rows.enumerated()), id: \.element.id) { i, r in
                VStack(alignment: .leading, spacing: Space.s1) {
                    HStack {
                        Text(verbatim: "\(i + 1)").font(.headline).monospacedDigit().foregroundStyle(BrandColor.inkMuted)
                        Text(verbatim: r.name).font(.body.weight(.semibold))
                        Spacer()
                        Text(fmt.money(r.salesAgorot)).font(.body.weight(.semibold)).monospacedDigit()
                    }
                    GeometryReader { geo in
                        Capsule().fill(BrandColor.meadow)
                            .frame(width: max(4, geo.size.width * CompareMath.bar(r.salesAgorot, rows: d.rows)))
                    }
                    .frame(height: 6)
                    .accessibilityHidden(true)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func daily(_ d: ComparisonOut) -> some View {
        Section("compare.daily") {
            Chart(d.daily, id: \.day) { p in
                BarMark(x: .value("day", JerusalemTime.start(of: p.day), unit: .day),
                        y: .value("ils", (p.stallAgorot + p.onlineAgorot) / 100))
                    .foregroundStyle(BrandColor.meadow)
            }
            .frame(height: 160)
            .environment(\.timeZone, JerusalemTime.zone)
            .accessibilityLabel(Text("compare.dailyLabel"))
        }
    }

    private func table(_ d: ComparisonOut) -> some View {
        Section("compare.table") {
            ForEach(d.rows) { r in
                VStack(alignment: .leading, spacing: Space.s1) {
                    HStack {
                        Text(verbatim: r.name).font(.body.weight(.semibold))
                        if let city = r.city { Text(verbatim: city).font(.caption).foregroundStyle(BrandColor.inkMuted) }
                        Spacer()
                        if let change = fmt.change(r.salesAgorot, vs: r.previousAgorot) {
                            Text(verbatim: change).font(.caption.weight(.semibold))
                                .foregroundStyle(r.salesAgorot >= r.previousAgorot ? BrandColor.success : BrandColor.danger)
                        }
                    }
                    HStack(spacing: Space.s4) {
                        LabeledValue(title: "compare.sales", value: fmt.money(r.salesAgorot))
                        LabeledValue(title: "compare.perHour", value: r.perOpenHourAgorot.map { fmt.money($0) } ?? "–")
                        LabeledValue(title: "compare.basket", value: fmt.money(r.avgBasketAgorot))
                        if d.showsOnline {
                            LabeledValue(title: "compare.share",
                                         value: NumberText.percent(CompareMath.share(r.onlineAgorot, r.salesAgorot), locale: fmt.locale))
                        }
                    }
                    if !r.topProducts.isEmpty {
                        Text("compare.top \(r.topProducts.prefix(3).map(\.name).joined(separator: " · "))")
                            .font(.caption).foregroundStyle(BrandColor.inkMuted).lineLimit(2)
                    }
                }
                .padding(.vertical, Space.s1)
            }
        }
    }
}

/// A caption over a number, for the comparison's table rows.
private struct LabeledValue: View {
    let title: LocalizedStringKey
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.caption2).foregroundStyle(BrandColor.inkMuted)
            Text(verbatim: value).font(.subheadline.weight(.semibold)).monospacedDigit()
        }
    }
}

enum CompareCopy {
    static func preset(_ p: ComparePreset) -> LocalizedStringResource {
        switch p {
        case .days7: "compare.preset.7d"
        case .days28: "compare.preset.28d"
        case .month: "compare.preset.month"
        case .lastMonth: "compare.preset.lastMonth"
        }
    }
}

// MARK: - office team

/// "צוות" (`/settings/staff`): the business's office members (role, disable, remove, a sign-in
/// code by SMS from owners), invitations by email, and the roles to give. Stand employees are
/// managed on the employees screen; owners (partners) on the partners screen.
struct OfficeStaffScreen: View {
    @Environment(AppModel.self) private var app
    @State private var model: OfficeStaffModel?

    var body: some View {
        Group {
            if let model { OfficeStaffView(model: model) } else { ProgressView() }
        }
        .navigationTitle(Text("staff.title"))
        .task {
            if model == nil {
                model = OfficeStaffModel(api: app.api, hasPassword: app.session.me?.user.hasPassword ?? true,
                                         hasSms: app.session.hasSms)
            }
            await model?.load()
        }
    }
}

struct OfficeStaffView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Bindable var model: OfficeStaffModel
    @State private var removing: StaffOut?
    /// "באילו דוכנים" for a stand-limited member without a worker (WP5).
    @State private var standsFor: StaffOut?

    private var isOwner: Bool { app.session.capabilities.isOwner }
    private var me: UUID? { app.session.me?.user.id }

    var body: some View {
        SitePage(title: Text("staff.title")) {
            SiteSections {
                if let notice = model.notice {
                    NoticeBannerText(text: noticeText(notice))
                        .sitePlain()
                        .task(id: notice) {
                            try? await Task.sleep(for: .seconds(4))
                            model.notice = nil
                        }
                }
                if let problem = model.problem {
                    ProblemBanner(error: problem) { Task { await model.load() } }
                        .sitePlain()
                }
                Section {
                    if let staff = model.staff {
                        ForEach(staff) { member in memberRow(member) }
                    } else {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                } header: {
                    Text("staff.members")
                } footer: {
                    Text("staff.subtitle")
                }
                inviteSection
                // Custom roles and the stand role templates (owners, like the web's RolesManager).
                if isOwner {
                    Section {
                        NavigationLink {
                            StaffRolesScreen()
                        } label: {
                            Label("team.roles.title", systemImage: "person.badge.key")
                        }
                        .buttonStyle(SiteRowStyle())
                    } footer: {
                        Text("team.roles.linkHint")
                    }
                }
                Section("staff.pending") {
                    if model.invites.isEmpty {
                        Text("staff.noInvites").foregroundStyle(BrandColor.inkMuted)
                    }
                    ForEach(model.invites) { inv in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: inv.email).font(.body.weight(.semibold))
                                Text(roleName(role: inv.role, roleID: inv.roleId))
                                    .font(.caption).foregroundStyle(BrandColor.inkMuted)
                            }
                            Spacer()
                            Button("staff.revoke", role: .destructive) { Task { await model.revoke(inv) } }
                                .buttonStyle(.brandSecondary)
                                .controlSize(.small)
                                .disabled(model.busyID != nil)
                        }
                    }
                }
            }
        }
        .background(Backdrop())
        .refreshable { await model.load() }
        .confirmationDialog(
            Text("staff.removeTitle"),
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible,
            presenting: removing
        ) { member in
            Button("staff.remove", role: .destructive) { Task { await model.remove(member) } }
        } message: { member in
            Text("staff.confirmRemove \(member.name)")
        }
        .sheet(isPresented: Binding(get: { model.verify.asking }, set: { if !$0 { model.verify.dismiss() } })) {
            ReverifySheet(step: model.verify)
        }
        .sheet(item: $standsFor) { member in
            StaffStandsSheet(member: member) { _ in
                Task { await model.load() }
            }
        }
    }

    private func memberRow(_ member: StaffOut) -> some View {
        let editable = StaffRules.canEdit(member, viewerIsOwner: isOwner, viewerUserID: me)
        let current = StaffRoleChoice(member: member)
        return VStack(alignment: .leading, spacing: Space.s2) {
            HStack(spacing: Space.s2) {
                Text(verbatim: member.name).font(.body.weight(.semibold))
                if member.userId == me { ToneBadge(text: Text("staff.you"), tone: .info) }
                ToneBadge(text: Text(member.isActive ? LocalizedStringKey("staff.active") : LocalizedStringKey("staff.disabled")),
                          tone: member.isActive ? .neutral : .warning)
                Spacer()
            }
            Text(verbatim: member.email).font(.caption).foregroundStyle(BrandColor.inkMuted)
            if editable {
                LabeledContent("staff.role") {
                    Picker("staff.role", selection: Binding(
                        get: { current }, set: { choice in Task { await model.setRole(member, choice) } })) {
                        ForEach(StaffRoleChoice.options(roles: model.roles, canGrantOwner: isOwner, current: current)) { c in
                            Text(choiceName(c)).tag(c)
                        }
                    }
                        .labelsHidden()
                }
                .disabled(model.busyID != nil)
                HStack(spacing: Space.s2) {
                    if RoleRules.picksStands(member, roles: model.roles) {
                        Button("team.stands.button", systemImage: "mappin.and.ellipse") { standsFor = member }
                            .accessibilityHint(Text("team.stands.buttonHint \(member.branchIds?.count ?? 0)"))
                    }
                    if StaffRules.canSendCode(member, viewerIsOwner: isOwner, viewerUserID: me) {
                        Button("staff.sendCode", systemImage: "message") { Task { await model.sendLoginCode(member) } }
                            .accessibilityHint(Text("staff.sendCodeHint \(member.signinPhoneHint ?? "")"))
                    }
                    Button(member.isActive ? LocalizedStringKey("staff.disable") : LocalizedStringKey("staff.enable")) {
                        Task { await model.setActive(member, !member.isActive) }
                    }
                    Button("staff.remove", role: .destructive) { removing = member }
                }
                .font(.caption.weight(.semibold))
                .buttonStyle(.brandSecondary)
                .controlSize(.small)
                .disabled(model.busyID != nil)
            } else {
                LabeledContent("staff.role") { Text(choiceName(current)) }
                    .font(.subheadline)
            }
        }
        .padding(.vertical, Space.s1)
    }

    private var inviteSection: some View {
        Section {
            TextField("staff.email", text: $model.email)
                .keyboardType(.emailAddress)
                .ltrInput(.leading)
                .textContentType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .fieldStyle()
            LabeledContent("staff.role") {
                Picker("staff.role", selection: $model.inviteRole) {
                    ForEach(StaffRoleChoice.options(roles: model.roles, canGrantOwner: isOwner)) { c in
                        Text(choiceName(c)).tag(c)
                    }
                }
                    .labelsHidden()
            }
            Button {
                Task { await model.invite() }
            } label: {
                if model.inviting {
                    ProgressView()
                } else {
                    Label("staff.send", icon: "paperplane").frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .buttonStyle(.brandPrimary)
            .disabled(!model.canInvite)
            if let sent = model.sent {
                VStack(alignment: .leading, spacing: Space.s1) {
                    Text("staff.sent \(sent.email)").font(.subheadline.weight(.semibold))
                    if let link = sent.link, let url = URL(string: link) {
                        Text("staff.demoLink").font(.caption).foregroundStyle(BrandColor.inkMuted)
                        ShareLink(item: url) { Label(link, systemImage: "square.and.arrow.up").lineLimit(1) }
                            .font(.caption)
                    }
                }
            }
        } header: {
            Text("staff.inviteTitle")
        }
    }

    private func choiceName(_ c: StaffRoleChoice) -> String {
        switch c {
        case .owner: return String(localized: "staff.roleOwner")
        case .staff: return String(localized: "staff.roleDefault")
        case .role(let id):
            guard let r = model.role(id) else { return String(localized: "staff.roleStaff") }
            if let raw = r.bundle, let bundle = InviteBundle(rawValue: raw) {
                return String(localized: InviteCopy.bundle(bundle))
            }
            return r.name
        }
    }

    private func roleName(role: String, roleID: UUID?) -> String {
        if role == "owner" { return choiceName(.owner) }
        return choiceName(roleID.map(StaffRoleChoice.role) ?? .staff)
    }

    private func noticeText(_ n: OfficeStaffModel.Notice) -> Text {
        switch n {
        case .saved: Text("staff.saved")
        case .removed(let name): Text("staff.removed \(name)")
        case .codeSent(let name, let hint): Text("staff.codeSent \(name) \(hint)")
        case .inviteRevoked: Text("staff.inviteRevoked")
        }
    }
}

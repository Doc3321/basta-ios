import EponaKit
import SwiftUI

/// "משמרות" for managers (the web's `/ops/shifts`, `ops:read` to look, `ops:manage` to plan):
/// the week by day and stand, who confirmed, open shifts and hand-overs on the market, taken
/// shifts waiting for approval, adding / editing / cancelling a shift, and whether a swap
/// needs a manager.
struct ShiftBoardView: View {
    @Environment(AppModel.self) private var app
    @State private var model: ShiftBoardModel?
    @State private var editing: Editing?

    /// The add / edit sheet's model, identified for `.sheet(item:)`.
    struct Editing: Identifiable {
        let id = UUID()
        let model: ShiftEditorModel
    }

    var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task {
            if model == nil { model = ShiftBoardModel(api: app.api) }
            await model?.load()
        }
    }

    @ViewBuilder
    private func content(_ model: ShiftBoardModel) -> some View {
        @Bindable var model = model
        SitePage(title: Text("shifts.title"), subtitle: "shifts.subtitle") {
            SiteSections {
                if let notice = model.notice {
                    NoticeBannerText(text: notice == .approved ? Text("shifts.approved") : Text("shifts.rejected"))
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
                    WeekStepper(model: model)
                    if let branches = model.data?.branches, branches.count > 1 {
                        SiteSelect(label: "shifts.stand", placeholder: "shifts.allStands", value: $model.branch,
                                   options: branches.map { ($0.id, $0.name) }, none: "shifts.allStands")
                        .onChange(of: model.branch) { _, _ in Task { await model.load() } }
                    }
                }
                if let d = model.data, !d.pending.isEmpty {
                    Section("shifts.pendingTitle") {
                        ForEach(d.pending) { swap in pendingRow(swap, canManage: d.canManage, model: model) }
                    }
                }
                if let d = model.data {
                    if model.days.isEmpty {
                        Section {
                            EmptyState(title: "shifts.emptyTitle", message: "shifts.emptyBody", symbol: "calendar.badge.clock")
                            if d.canManage {
                                Button {
                                    startAdding(d, model: model)
                                } label: {
                                    Label("shifts.add", icon: "plus")
                                        .font(.headline)
                                        .frame(maxWidth: .infinity, minHeight: 48)
                                }
                                .buttonStyle(.brandPrimary)
                                .tint(BrandColor.meadow)
                            }
                        }
                        .sitePlain()
                    }
                    ForEach(model.days) { day in
                        Section {
                            ForEach(day.shifts) { shift in
                                if d.canManage {
                                    Button {
                                        editing = Editing(model: ShiftEditorModel(api: app.api, board: d, shift: shift,
                                                                                  defaultDay: model.newShiftDay))
                                    } label: {
                                        ShiftBoardRow(shift: shift)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityHint(Text("shifts.sheet.editTitle"))
                                } else {
                                    ShiftBoardRow(shift: shift)
                                }
                            }
                        } header: {
                            Text(verbatim: ShiftText.day(day.day))
                        }
                    }
                    if d.canManage {
                        Section {
                            Toggle(isOn: Binding(
                                get: { d.settings.swapNeedsApproval },
                                set: { on in Task { await model.setApproval(on) } })) {
                                Text("shifts.approval")
                            }
                            .disabled(model.busy == "approval")
                        } footer: {
                            Text("shifts.approvalHint")
                        }
                    }
                } else if model.problem == nil {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
        }
        .refreshable { await model.load() }
        .toolbar {
            if model.data?.canManage == true {
                ToolbarItem(placement: .primaryAction) {
                    Button("shifts.add", systemImage: "plus") {
                        if let d = model.data { startAdding(d, model: model) }
                    }
                }
            }
        }
        .sheet(item: $editing, onDismiss: { Task { await model.load() } }) { edit in
            ShiftEditorSheet(model: edit.model) { editing = nil }
        }
    }

    private func startAdding(_ board: ShiftsOut, model: ShiftBoardModel) {
        editing = Editing(model: ShiftEditorModel(api: app.api, board: board, shift: nil, defaultDay: model.newShiftDay))
    }

    private func pendingRow(_ swap: ShiftSwapOut, canManage: Bool, model: ShiftBoardModel) -> some View {
        let to = swap.toWorkerName ?? ""
        let from = swap.fromWorkerName ?? String(localized: "shifts.openShift")
        return VStack(alignment: .leading, spacing: Space.s2) {
            Text("shifts.pendingLine \(to) \(from)")
                .font(.body.weight(.semibold))
                .foregroundStyle(BrandColor.ink)
            Text(verbatim: "\(ShiftText.day(swap.shift.day)) · \(ShiftLogic.span(swap.shift.startMinute, swap.shift.endMinute)) · \(swap.shift.branchName)")
                .font(.footnote)
                .foregroundStyle(BrandColor.inkMuted)
            if canManage {
                HStack(spacing: Space.s2) {
                    Button {
                        Task { await model.decide(swap, approve: true) }
                    } label: {
                        HStack(spacing: Space.s1) {
                            if model.isDeciding(swap) { ProgressView() } else { BrandIcon("checkmark") }
                            Text("shifts.approve")
                        }
                        .frame(minHeight: 36)
                    }
                    .buttonStyle(.brandPrimary)
                    .tint(BrandColor.meadow)
                    Button("shifts.reject", systemImage: "xmark") {
                        Task { await model.decide(swap, approve: false) }
                    }
                    .buttonStyle(.brandSecondary)
                }
                .disabled(model.busy != nil)
            }
        }
        .padding(.vertical, Space.s1)
        .accessibilityElement(children: .contain)
    }
}

/// "‹ 04/10 – 10/10 ›": the previous or next Sunday–Saturday week.
private struct WeekStepper: View {
    @Environment(\.fmt) private var fmt
    let model: ShiftBoardModel

    var body: some View {
        HStack(spacing: Space.s2) {
            Button { Task { await model.moveWeek(-1) } } label: {
                Image(systemName: "chevron.backward").frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel(Text("shifts.prevWeek"))
            Spacer(minLength: 0)
            Text(verbatim: "\(fmt.day(model.weekStart)) – \(fmt.day(model.weekEnd))")
                .font(.headline)
                .monospacedDigit()
                .foregroundStyle(BrandColor.ink)
                .accessibilityLabel(Text("shifts.week"))
                .accessibilityValue(Text(verbatim: "\(ShiftText.day(model.weekStart)) – \(ShiftText.day(model.weekEnd))"))
            Spacer(minLength: 0)
            Button { Task { await model.moveWeek(1) } } label: {
                Image(systemName: "chevron.forward").frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel(Text("shifts.nextWeek"))
        }
        .buttonStyle(.brandSecondary)
    }
}

/// One shift on the board: the hours, who (or "משמרת פתוחה"), the stand and note, the status.
struct ShiftBoardRow: View {
    let shift: StaffShiftOut

    var body: some View {
        HStack(alignment: .top, spacing: Space.s3) {
            Text(verbatim: ShiftLogic.span(shift.startMinute, shift.endMinute))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(BrandColor.ink)
                .frame(minWidth: 96, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Group {
                    if let name = shift.workerName {
                        Text(verbatim: name)
                    } else {
                        Text("shifts.openShift")
                    }
                }
                .font(.body.weight(.semibold))
                .foregroundStyle(BrandColor.ink)
                Text(verbatim: [shift.branchName, shift.note].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(BrandColor.inkMuted)
            }
            Spacer(minLength: 0)
            ShiftBadge(text: ShiftCopy.board(ShiftLogic.boardStatus(shift)),
                       tone: ShiftLogic.tone(ShiftLogic.boardStatus(shift)))
        }
        .frame(minHeight: 48)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// A status as a word on a soft tone (never colour alone).
struct ShiftBadge: View {
    let text: Text
    let tone: ShiftTone

    var body: some View {
        text
            .font(.caption.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, Space.s2)
            .padding(.vertical, 2)
            .background(tint.opacity(0.16), in: .capsule)
            .foregroundStyle(BrandColor.ink)
    }

    private var tint: Color {
        switch tone {
        case .warning: BrandColor.warning
        case .info: BrandColor.info
        case .success: BrandColor.success
        case .danger: BrandColor.danger
        case .neutral: BrandColor.inkMuted
        }
    }
}

/// "משמרת חדשה" / "עריכת משמרת": stand, worker (or an open shift for the market), day, from /
/// until, note; an existing shift can be cancelled (asks once more).
struct ShiftEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: ShiftEditorModel
    let done: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("shifts.sheet.stand", selection: $model.branch) {
                        ForEach(model.branches) { b in Text(b.name).tag(UUID?.some(b.id)) }
                    }
                    .onChange(of: model.branch) { _, _ in model.branchChanged() }
                    Picker("shifts.sheet.worker", selection: $model.worker) {
                        Text("shifts.sheet.openShift").tag(UUID?.none)
                        ForEach(model.workers) { w in Text(w.name).tag(UUID?.some(w.id)) }
                    }
                } footer: {
                    Text(model.worker == nil ? LocalizedStringKey("shifts.sheet.openHint") : LocalizedStringKey("shifts.sheet.workerHint"))
                }
                Section {
                    DatePicker("shifts.sheet.day", selection: Binding(
                        get: { JerusalemTime.start(of: model.day).addingTimeInterval(12 * 3600) },
                        set: { model.day = JerusalemTime.day(of: $0) }),
                        in: JerusalemTime.start(of: JerusalemTime.adding(days: -1, to: JerusalemTime.today()))...,
                        displayedComponents: .date)
                    DatePicker("shifts.sheet.from", selection: Binding(
                        get: { ShiftLogic.pickerDate(minute: model.start) },
                        set: { model.start = ShiftLogic.minute(of: $0) }),
                        displayedComponents: .hourAndMinute)
                    DatePicker("shifts.sheet.to", selection: Binding(
                        get: { ShiftLogic.pickerDate(minute: model.end) },
                        set: { model.end = ShiftLogic.endMinute(picked: ShiftLogic.minute(of: $0)) }),
                        displayedComponents: .hourAndMinute)
                } footer: {
                    if ShiftLogic.isValid(start: model.start, end: model.end) {
                        Text("shifts.sheet.span \(ShiftLogic.span(model.start, model.end))")
                    } else {
                        Text("shifts.sheet.timesInvalid").foregroundStyle(BrandColor.danger)
                    }
                }
                .environment(\.timeZone, JerusalemTime.zone)
                Section {
                    TextField("shifts.sheet.note", text: $model.note, axis: .vertical)
                        .lineLimit(1...3)
                        .onChange(of: model.note) { _, text in
                            if text.count > 200 { model.note = String(text.prefix(200)) }
                        }
                }
                if let problem = model.problem {
                    Section { ProblemBanner(error: problem) }
                        .listRowBackground(Color.clear)
                }
                if model.shift != nil {
                    Section {
                        Button(role: .destructive) {
                            Task { if await model.cancel() { done() } }
                        } label: {
                            HStack(spacing: Space.s2) {
                                if model.busy == .cancel { ProgressView() }
                                Text(model.sure ? LocalizedStringKey("shifts.sheet.cancelSure") : LocalizedStringKey("shifts.sheet.cancel"))
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .disabled(model.busy != nil)
                    }
                }
            }
            .siteGround()
            .navigationTitle(Text(model.shift == nil ? LocalizedStringKey("shifts.sheet.addTitle") : LocalizedStringKey("shifts.sheet.editTitle")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("shifts.sheet.save") {
                        Task { if await model.save() { done() } }
                    }
                    .disabled(!model.valid || model.busy != nil)
                }
            }
        }
        .presentationDetents([.large])
    }
}

// MARK: the employee

/// The employee's "המשמרות שלי" (the web's `/station/shifts`): my next shifts to confirm
/// ("אישור משמרת") or hand to the market, the market of colleagues' and open shifts I can take,
/// and my swaps that someone took.
struct MyShiftsView: View {
    @Environment(AppModel.self) private var app
    @State private var model: MyShiftsModel?
    @State private var offering: Offering?

    struct Offering: Identifiable {
        let id = UUID()
        let model: ShiftOfferModel
    }

    var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task {
            if model == nil { model = MyShiftsModel(api: app.api) }
            await model?.load()
        }
    }

    @ViewBuilder
    private func content(_ model: MyShiftsModel) -> some View {
        @Bindable var model = model
        SitePage(title: Text("shifts.mine.title"), subtitle: "shifts.mine.subtitle") {
            SiteSections {
                if let notice = model.notice {
                    NoticeBannerText(text: ShiftCopy.notice(notice))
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
                if let d = model.data {
                    Section("shifts.mine.mineTitle") {
                        if d.mine.isEmpty {
                            Text("shifts.mine.mineEmpty").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
                        }
                        ForEach(d.mine) { shift in mineRow(shift, model: model) }
                    }
                    Section("shifts.mine.marketTitle") {
                        if d.market.isEmpty {
                            EmptyState(title: "shifts.mine.marketEmpty", message: "shifts.mine.marketEmptyBody",
                                       symbol: "calendar.badge.checkmark")
                        }
                        ForEach(d.market) { swap in marketRow(swap, needsApproval: d.swapNeedsApproval, model: model) }
                    }
                    if !model.decidedSwaps.isEmpty {
                        Section("shifts.mine.swapsTitle") {
                            ForEach(model.decidedSwaps) { swap in
                                HStack(spacing: Space.s3) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(verbatim: ShiftText.when(swap.shift))
                                            .font(.body.weight(.semibold))
                                            .foregroundStyle(BrandColor.ink)
                                        Text(verbatim: swap.shift.branchName)
                                            .font(.caption)
                                            .foregroundStyle(BrandColor.inkMuted)
                                    }
                                    Spacer(minLength: 0)
                                    ShiftBadge(text: ShiftCopy.swap(swap.status), tone: ShiftLogic.tone(swap.status))
                                }
                                .frame(minHeight: 48)
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }
                } else if model.problem == nil {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
        }
        .refreshable { await model.load() }
        .sheet(item: $offering) { offer in
            ShiftOfferSheet(model: offer.model) {
                offering = nil
                Task { await model.offered() }
            }
        }
    }

    private func mineRow(_ shift: StaffShiftOut, model: MyShiftsModel) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack(alignment: .top, spacing: Space.s2) {
                Text(verbatim: ShiftText.when(shift))
                    .font(.body.weight(.semibold))
                    .foregroundStyle(BrandColor.ink)
                Spacer(minLength: Space.s2)
                ShiftBadge(text: ShiftCopy.mine(ShiftLogic.mineStatus(shift)),
                           tone: ShiftLogic.tone(ShiftLogic.mineStatus(shift)))
            }
            Text(verbatim: [shift.branchName, shift.note].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(BrandColor.inkMuted)
            HStack(spacing: Space.s2) {
                if ShiftLogic.canConfirm(shift) {
                    Button {
                        Task { await model.confirm(shift) }
                    } label: {
                        HStack(spacing: Space.s1) {
                            if model.busy == shift.id { ProgressView() } else { BrandIcon("checkmark") }
                            Text("shifts.mine.confirm")
                        }
                        .frame(minHeight: 36)
                    }
                    .buttonStyle(.brandPrimary)
                    .tint(BrandColor.meadow)
                }
                if let swap = shift.swap, ShiftLogic.canWithdraw(shift) {
                    Button {
                        Task { await model.withdraw(swap.id) }
                    } label: {
                        HStack(spacing: Space.s1) {
                            if model.busy == swap.id { ProgressView() }
                            Text("shifts.mine.withdraw")
                        }
                        .frame(minHeight: 36)
                    }
                    .buttonStyle(.brandSecondary)
                }
                if ShiftLogic.canOffer(shift) {
                    Button("shifts.mine.offer", systemImage: "arrow.left.arrow.right") {
                        offering = Offering(model: ShiftOfferModel(api: app.api, shift: shift))
                    }
                    .buttonStyle(.brandSecondary)
                }
            }
            .disabled(model.busy != nil)
        }
        .padding(.vertical, Space.s1)
    }

    private func marketRow(_ swap: ShiftSwapOut, needsApproval: Bool, model: MyShiftsModel) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack(alignment: .top, spacing: Space.s2) {
                Text(verbatim: ShiftText.when(swap.shift))
                    .font(.body.weight(.semibold))
                    .foregroundStyle(BrandColor.ink)
                Spacer(minLength: Space.s2)
                ShiftBadge(text: ShiftCopy.market(from: swap.fromWorkerName), tone: .info)
            }
            Text(verbatim: [swap.shift.branchName, swap.note].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(BrandColor.inkMuted)
            HStack(spacing: Space.s2) {
                Button {
                    Task { await model.claim(swap) }
                } label: {
                    HStack(spacing: Space.s1) {
                        if model.busy == swap.id { ProgressView() } else { Image(systemName: "hand.raised") }
                        Text("shifts.mine.take")
                    }
                    .frame(minHeight: 36)
                }
                .buttonStyle(.brandPrimary)
                .tint(BrandColor.meadow)
                .disabled(model.busy != nil)
                if needsApproval {
                    Text("shifts.mine.approvalNote")
                        .font(.caption)
                        .foregroundStyle(BrandColor.inkMuted)
                }
            }
        }
        .padding(.vertical, Space.s1)
    }
}

/// "מסירת משמרת לשוק": the shift, what it means, an optional note shown on the market.
struct ShiftOfferSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: ShiftOfferModel
    let done: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(verbatim: "\(ShiftText.when(model.shift)) · \(model.shift.branchName)")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(BrandColor.ink)
                    Text("shifts.mine.offerHint")
                        .font(.subheadline)
                        .foregroundStyle(BrandColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Section {
                    TextField("shifts.mine.offerNote", text: $model.note, axis: .vertical)
                        .lineLimit(1...3)
                        .onChange(of: model.note) { _, text in
                            if text.count > 200 { model.note = String(text.prefix(200)) }
                        }
                }
                if let problem = model.problem {
                    Section { ProblemBanner(error: problem) }
                        .listRowBackground(Color.clear)
                }
            }
            .siteGround()
            .navigationTitle(Text("shifts.mine.offerTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("shifts.mine.offerConfirm") {
                        Task { if await model.offer() { done() } }
                    }
                    .disabled(model.busy)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Dates and times on the shift screens, on the Jerusalem calendar.
enum ShiftText {
    /// "יום שני, 5 באוקטובר" / "Monday, October 5".
    static func day(_ day: LocalDate) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: AppLocale.current.rawValue)
        f.timeZone = JerusalemTime.zone
        f.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        return f.string(from: JerusalemTime.start(of: day).addingTimeInterval(12 * 3600))
    }

    /// "יום שני, 5 באוקטובר · 08:00–14:00".
    static func when(_ shift: StaffShiftOut) -> String {
        "\(day(shift.day)) · \(ShiftLogic.span(shift.startMinute, shift.endMinute))"
    }
}

/// The shift screens' fixed words (one literal key per value, so the catalog check sees each).
enum ShiftCopy {
    static func board(_ status: ShiftLogic.BoardStatus) -> Text {
        switch status {
        case .claimed(let name): Text("shifts.status.claimed \(name)")
        case .offered: Text("shifts.status.offered")
        case .open: Text("shifts.status.open")
        case .confirmed: Text("shifts.status.confirmed")
        case .waiting: Text("shifts.status.waiting")
        }
    }

    static func mine(_ status: ShiftLogic.MineStatus) -> Text {
        switch status {
        case .claimed(let name): Text("shifts.mine.claimedBy \(name)")
        case .onMarket: Text("shifts.mine.onMarket")
        case .confirmed: Text("shifts.mine.confirmed")
        case .toConfirm: Text("shifts.mine.toConfirm")
        }
    }

    static func swap(_ status: ShiftSwapStatus) -> Text {
        switch status {
        case .open: Text("shifts.mine.swapStatus.open")
        case .claimed: Text("shifts.mine.swapStatus.claimed")
        case .approved: Text("shifts.mine.swapStatus.approved")
        case .rejected: Text("shifts.mine.swapStatus.rejected")
        case .withdrawn: Text("shifts.mine.swapStatus.withdrawn")
        case .cancelled, .unknown: Text("shifts.mine.swapStatus.cancelled")
        }
    }

    /// "של דנה" for a colleague's hand-over, "משמרת פתוחה" for an open shift.
    static func market(from name: String?) -> Text {
        if let name { return Text("shifts.mine.from \(name)") }
        return Text("shifts.mine.open")
    }

    static func notice(_ notice: MyShiftsModel.Notice) -> Text {
        switch notice {
        case .confirmed: Text("shifts.mine.confirmedToast")
        case .withdrawn: Text("shifts.mine.withdrawnToast")
        case .taken: Text("shifts.mine.taken")
        case .takenPending: Text("shifts.mine.takenPending")
        case .offered: Text("shifts.mine.offeredToast")
        }
    }
}

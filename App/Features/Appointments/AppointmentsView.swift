import EponaKit
import SwiftUI

/// "תורים": the day of each person who can be booked (the web's `/appointments`), and for a barber
/// their own day only (`/barber`). Tapping an appointment takes the money, marks, moves or cancels.
struct AppointmentsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @State private var model: CalendarModel?
    @State private var selected: Selected?
    @State private var booking = false

    /// The appointment in the sheet and whose column it is in.
    private struct Selected: Identifiable {
        let item: CalendarItemOut
        let staff: UUID
        var id: UUID { item.id }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let model {
                    content(model)
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background { Backdrop() }
            .navigationTitle(Text("appointments.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(removing: .title)
            .modifier(SalonTopBar { await model?.load() })
        }
        .task {
            if model == nil {
                model = CalendarModel(api: app.api, own: app.session.capabilities.calendarOnly)
            }
            await model?.load()
        }
    }

    private func content(_ model: CalendarModel) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Space.s4) {
                Text("appointments.title").font(.display(28, relativeTo: .title)).foregroundStyle(BrandColor.ink)
                    .accessibilityAddTraits(.isHeader)
                DayStepper(model: model) { booking = true }
                if let problem = model.problem {
                    ProblemBanner(error: problem) { Task { await model.load() } }
                }
                if !model.loaded {
                    ProgressView().frame(maxWidth: .infinity).padding(Space.s4)
                } else {
                    day(model)
                    if !model.waiting.isEmpty { waiting(model) }
                }
            }
            .padding(Space.s4)
        }
        .refreshable { await model.load() }
        .sheet(item: $selected) { chosen in
            AppointmentSheet(model: model, item: chosen.item, staff: chosen.staff)
        }
        .sheet(isPresented: $booking) {
            BookSheet(model: model)
        }
    }

    @ViewBuilder
    private func day(_ model: CalendarModel) -> some View {
        if model.people.isEmpty {
            // No answer yet (its problem is above), or nobody here can be booked.
            if model.problem == nil {
                EmptyState(title: "appointments.emptyTitle", message: "appointments.emptyBody", symbol: "calendar")
            }
        } else {
            DayGrid(people: model.people, day: model.day) { selected = Selected(item: $0, staff: $1) }
        }
    }

    private func waiting(_ model: CalendarModel) -> some View {
        SiteCard(title: "appointments.waiting", subtitle: "appointments.waitingHint") {
            ForEach(Array(model.waiting.enumerated()), id: \.offset) { index, w in
                if index > 0 { BrandColor.line.frame(height: 1) }
                HStack {
                    Text(verbatim: w.client).font(.sansSemibold(16))
                    Spacer()
                    Text(verbatim: w.service).font(.sans(14, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// The site's `CalendarHeader`: the day, then today, one day either side, and booking.
private struct DayStepper: View {
    let model: CalendarModel
    let book: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            Text(verbatim: ShiftText.day(model.day))
                .font(.display(22, relativeTo: .title3)).foregroundStyle(BrandColor.ink)
            HStack(spacing: Space.s1) {
                Button("appointments.today") { Task { await model.go(to: JerusalemTime.today()) } }
                    .buttonStyle(.brandSecondary)
                arrow("chevron.backward", "appointments.prevDay", -1)
                arrow("chevron.forward", "appointments.nextDay", 1)
                Button(action: book) { Label("appointments.book", icon: "calendar.badge.plus").lineLimit(1) }
                    .buttonStyle(.brandPrimary)
                    .disabled(model.types.isEmpty)
            }
        }
    }

    private func arrow(_ symbol: String, _ label: LocalizedStringKey, _ days: Int) -> some View {
        Button { Task { await model.step(days) } } label: {
            Image(systemName: symbol).font(.body.weight(.medium)).frame(width: 44, height: 44).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(BrandColor.ink)
        .accessibilityLabel(Text(label))
    }
}

/// The site's top bar for the shop's owner; a barber has no bell, and keeps the business's button.
struct SalonTopBar: ViewModifier {
    @Environment(AppModel.self) private var app
    let refresh: @MainActor () async -> Void

    func body(content: Content) -> some View {
        if app.session.capabilities.calendarOnly {
            content.toolbar { ToolbarItem(placement: .topBarLeading) { BusinessSwitcherButton() } }
        } else {
            content.siteTopBar(refresh: refresh)
        }
    }
}

/// One appointment: take the money, mark it, move it, cancel it.
private struct AppointmentSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fmt) private var fmt
    let model: CalendarModel
    let item: CalendarItemOut
    let staff: UUID?
    @State private var amount = ""
    @State private var method: AppointmentPayMethod = .cash
    @State private var moving = false
    @State private var newTime = Date()
    @State private var newStaff: UUID?
    @State private var cancelling = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let service = item.service { Text(verbatim: service) }
                    Text(verbatim: "\(ShiftText.day(model.day)) · \(fmt.clock(item.startsAt))–\(fmt.clock(item.endsAt))")
                        .foregroundStyle(BrandColor.inkMuted)
                }
                if let problem = model.problem {
                    ProblemBanner(error: problem).listRowBackground(Color.clear)
                }
                money
                if item.status == .booked || item.status == .noShow {
                    Section {
                        if item.status == .booked {
                            Button("appointments.markDone", systemImage: "checkmark.circle") { mark(.done) }
                            Button("appointments.markNoShow", systemImage: "person.slash") { mark(.noShow) }
                        } else {
                            Button("appointments.undoNoShow", systemImage: "arrow.uturn.backward") { mark(.booked) }
                        }
                    }
                }
                if AppointmentLogic.canMove(item) {
                    moveSection
                    Section {
                        Button("appointments.cancel", systemImage: "xmark.circle", role: .destructive) { cancelling = true }
                    }
                }
            }
            .siteGround()
            .disabled(model.busy)
            .navigationTitle(Text(verbatim: item.client))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.close", systemImage: "xmark") { dismiss() }
                }
            }
            .confirmationDialog(Text("appointments.cancelSure"), isPresented: $cancelling, titleVisibility: .visible) {
                Button("appointments.cancel", role: .destructive) { mark(.cancelled) }
                Button("appointments.keep", role: .cancel) {}
            }
        }
        .presentationDetents([.large])
        .onAppear {
            model.problem = nil
            newTime = item.startsAt
            newStaff = staff
            if let price = item.priceAgorot { amount = Self.shekels(price) }
        }
    }

    @ViewBuilder
    private var money: some View {
        if let paid = item.paidAgorot {
            Section {
                HStack {
                    Text("appointments.paid")
                    Spacer()
                    Text(verbatim: fmt.money(paid)).font(.headline).foregroundStyle(BrandColor.success)
                }
                if let method = item.paidMethod { Text(PayText.name(method)).foregroundStyle(BrandColor.inkMuted) }
                if !model.own {
                    Button("appointments.unpay", systemImage: "arrow.uturn.backward") {
                        run { await model.unpay(item) }
                    }
                }
            }
        } else if AppointmentLogic.canPay(item) {
            Section("appointments.payTitle") {
                TextField("appointments.amount", text: $amount)
                    .keyboardType(.decimalPad)
                    .ltrInput()
                    .font(.title3.weight(.semibold))
                Picker("appointments.method", selection: $method) {
                    ForEach(AppointmentPayMethod.offered, id: \.self) { m in Text(PayText.name(m)).tag(m) }
                }
                .pickerStyle(.segmented)
                Button {
                    if let agorot = Money.parse(amount), agorot > 0 {
                        run { await model.pay(item, agorot: agorot, method: method) }
                    }
                } label: {
                    Text("appointments.received \(fmt.money(Money.parse(amount) ?? 0))")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.brandPrimary)
                .tint(BrandColor.meadow)
                .disabled((Money.parse(amount) ?? 0) <= 0)
            }
        }
    }

    private var moveSection: some View {
        Section {
            if moving {
                DatePicker("appointments.newTime", selection: $newTime)
                    .environment(\.timeZone, JerusalemTime.zone)
                if model.people.count > 1 {
                    Picker("appointments.with", selection: $newStaff) {
                        ForEach(model.people) { p in Text(verbatim: p.name).tag(UUID?.some(p.userId)) }
                    }
                }
                Button("appointments.moveSave", systemImage: "checkmark") {
                    run { await model.move(item, to: newTime, staff: newStaff) }
                }
            } else {
                Button("appointments.move", systemImage: "calendar.badge.clock") { moving = true }
            }
        }
    }

    private func mark(_ status: AppointmentStatus) { run { await model.mark(item, status) } }

    /// Closes when it worked; what went wrong shows here.
    private func run(_ work: @escaping () async -> Bool) {
        Task { if await work() { dismiss() } }
    }

    private static func shekels(_ agorot: Int) -> String {
        agorot % 100 == 0 ? String(agorot / 100) : String(format: "%.2f", Double(agorot) / 100)
    }
}

/// Booking someone who called: the service, when, their name and (for a reminder) phone.
private struct BookSheet: View {
    @Environment(\.dismiss) private var dismiss
    let model: CalendarModel
    @State private var name = ""
    @State private var phone = ""
    @State private var type: UUID?
    @State private var staff: UUID?
    @State private var at = Date()

    var body: some View {
        let services = model.services(for: staff)
        NavigationStack {
            Form {
                if let problem = model.problem {
                    ProblemBanner(error: problem).listRowBackground(Color.clear)
                }
                Section {
                    TextField("appointments.clientName", text: $name)
                        .textContentType(.name)
                    TextField("appointments.clientPhone", text: $phone)
                        .keyboardType(.phonePad)
                        .ltrInput()
                } footer: {
                    Text("appointments.phoneHint")
                }
                Section {
                    if model.people.count > 1 {
                        Picker("appointments.with", selection: $staff) {
                            ForEach(model.people) { p in Text(verbatim: p.name).tag(UUID?.some(p.userId)) }
                        }
                        .onChange(of: staff) { _, _ in
                            if !model.services(for: staff).contains(where: { $0.id == type }) {
                                type = model.services(for: staff).first?.id
                            }
                        }
                    }
                    Picker("appointments.service", selection: $type) {
                        ForEach(services) { s in Text(verbatim: s.name).tag(UUID?.some(s.id)) }
                    }
                    DatePicker("appointments.when", selection: $at)
                        .environment(\.timeZone, JerusalemTime.zone)
                }
            }
            .siteGround()
            .disabled(model.busy)
            .navigationTitle(Text("appointments.book"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.save") {
                        guard let type else { return }
                        Task {
                            if await model.book(name: name, phone: phone, type: type, staff: staff, at: at) { dismiss() }
                        }
                    }
                    .disabled(type == nil || AppointmentLogic.blankAsNil(name) == nil || model.busy)
                }
            }
        }
        .onAppear {
            model.problem = nil
            staff = model.current?.userId
            type = model.services(for: staff).first?.id
            at = AppointmentLogic.firstTime(on: model.day)
        }
    }
}

enum PayText {
    static func name(_ method: AppointmentPayMethod) -> LocalizedStringResource {
        switch method {
        case .cash: "pay.cash"
        case .bit: "pay.bit"
        case .paybox: "pay.paybox"
        case .cardTerminal: "pay.card"
        case .transfer: "appointments.methodTransfer"
        case .other, .unknown: "pay.other"
        }
    }
}

/// "ספרים": each signs in with their phone and sees only their own calendar.
struct BarbersView: View {
    @Environment(AppModel.self) private var app
    @State private var model: BarbersModel?
    @State private var adding = false
    @State private var name = ""
    @State private var phone = ""
    @State private var removing: BarberOut?

    var body: some View {
        SitePage(title: Text("barbers.title"), subtitle: "barbers.intro") {
            Button {
                name = ""
                phone = ""
                model?.problem = nil
                adding = true
            } label: { Label("barbers.add", icon: "person.badge.plus") }
                .buttonStyle(.brandPrimary)
            if let model {
                if let problem = model.problem, !adding { ProblemBanner(error: problem) }
                if let added = model.added { addedCard(added) }
                if model.loaded, model.list.isEmpty, model.problem == nil {
                    EmptyState(title: "barbers.emptyTitle", message: "barbers.emptyBody", symbol: "person.2")
                }
                ForEach(model.list) { b in row(b) }
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .refreshable { await model?.load() }
        .task {
            if model == nil { model = BarbersModel(api: app.api) }
            await model?.load()
        }
        .sheet(isPresented: $adding) { addSheet }
        .confirmationDialog(
            Text("barbers.removeSure \(removing?.name ?? "")"),
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible
        ) {
            Button("barbers.remove", role: .destructive) {
                if let b = removing { Task { await model?.remove(b) } }
                removing = nil
            }
            Button("action.cancel", role: .cancel) { removing = nil }
        } message: {
            Text("barbers.removeBody")
        }
    }

    /// Whether the SMS went out; the link itself either way, so it can be sent by hand.
    private func addedCard(_ added: BarberAddedOut) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text("barbers.addedTitle \(added.name)").font(.display(18, relativeTo: .headline))
            Text(added.smsSent ? "barbers.addedSms" : "barbers.addedNoSms")
                .font(.sans(14, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
            if let url = URL(string: added.loginUrl) {
                ShareLink(item: url) { Label("barbers.shareLink", icon: "square.and.arrow.up") }
                    .buttonStyle(.brandSecondary)
            }
        }
        .brandSection()
    }

    private func row(_ b: BarberOut) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack(spacing: Space.s3) {
                WorkerFace(name: b.name, photo: nil, size: 40, id: b.userId)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: b.name).font(.display(18, relativeTo: .headline)).foregroundStyle(BrandColor.ink)
                    Text("barbers.upcoming \(b.upcoming)").font(.sans(13, relativeTo: .footnote))
                        .foregroundStyle(BrandColor.inkMuted)
                }
            }
            if !b.hasHours {
                Text("barbers.noHours").font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.warning)
            }
            Button("barbers.remove") { removing = b }.buttonStyle(.brandGhost)
        }
        .brandSection()
    }

    private var addSheet: some View {
        NavigationStack {
            Form {
                if let problem = model?.problem {
                    ProblemBanner(error: problem).listRowBackground(Color.clear)
                }
                Section {
                    TextField("barbers.name", text: $name).textContentType(.name)
                    TextField("barbers.phone", text: $phone).keyboardType(.phonePad).ltrInput()
                } footer: {
                    Text("barbers.addHint")
                }
            }
            .siteGround()
            .navigationTitle(Text("barbers.add"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel", systemImage: "xmark") { adding = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.save") {
                        Task {
                            if await model?.add(name: name, phone: phone, locale: .current) == true { adding = false }
                        }
                    }
                    .disabled(name.count < 2 || phone.count < 9 || model?.busy == true)
                }
            }
        }
    }
}

/// "הכנסות": what each barber brought in, by method.
struct StaffRevenueView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @State private var model: StaffRevenueModel?
    @State private var period: RevenuePeriod = .today

    var body: some View {
        SitePage(title: Text("revenue.title")) {
            SiteSegments(label: "revenue.period", value: $period, options: [
                (.today, "revenue.today"), (.week, "revenue.week"), (.month, "revenue.month"),
            ])
            .onChange(of: period) { _, next in Task { await model?.load(next) } }
            if let problem = model?.problem {
                ProblemBanner(error: problem) { Task { await model?.load() } }
            }
            if let report = model?.report {
                if report.staff.isEmpty {
                    EmptyState(title: "revenue.emptyTitle", message: "revenue.emptyBody", symbol: "banknote")
                } else {
                    HStack {
                        Text("revenue.total")
                        Spacer()
                        Text(verbatim: fmt.money(report.revenueAgorot)).monospacedDigit()
                    }
                    .font(.display(22, relativeTo: .title2)).foregroundStyle(BrandColor.ink)
                    SiteSections { ForEach(report.staff) { s in person(s) } }
                }
            } else if model?.problem == nil {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .refreshable { await model?.load() }
        .task {
            if model == nil { model = StaffRevenueModel(api: app.api) }
            await model?.load()
        }
    }

    private func person(_ s: StaffRevenueOut) -> some View {
        Section {
            HStack(spacing: Space.s3) {
                WorkerFace(name: s.name, photo: nil, size: 40, id: s.userId)
                Text(verbatim: s.name).font(.body.weight(.semibold))
                Spacer()
                Text(verbatim: fmt.money(s.revenueAgorot)).font(.headline).monospacedDigit()
            }
            ForEach(AppointmentLogic.methods(s.byMethod), id: \.method) { m in
                HStack {
                    Text(PayText.name(m.method)).foregroundStyle(BrandColor.inkMuted)
                    Spacer()
                    Text(verbatim: fmt.money(m.agorot)).monospacedDigit()
                }
                .font(.subheadline)
            }
            if s.unpaid > 0 {
                Text("revenue.unpaid \(s.unpaid)").font(.subheadline).foregroundStyle(BrandColor.warning)
            }
            if s.noShow > 0 {
                Text("revenue.noShow \(s.noShow)").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
            }
        }
    }
}

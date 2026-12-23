import EponaKit
import SwiftUI

/// "תורים": the day of each person who can be booked (the web's `/appointments`), and for a barber
/// their own day only (`/barber`). Tapping an appointment takes the money, marks, moves or cancels.
struct AppointmentsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @State private var model: CalendarModel?
    @State private var selected: CalendarItemOut?
    @State private var booking = false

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
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { BusinessSwitcherButton() }
                ToolbarItem(placement: .primaryAction) {
                    Button("appointments.book", systemImage: "plus") { booking = true }
                        .disabled(model?.types.isEmpty ?? true)
                }
            }
        }
        .task {
            if model == nil {
                model = CalendarModel(api: app.api, own: app.session.capabilities.calendarOnly)
            }
            await model?.load()
        }
    }

    private func content(_ model: CalendarModel) -> some View {
        List {
            Section {
                DayStepper(model: model)
                if model.people.count > 1 {
                    PersonPicker(model: model)
                }
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }
                    .listRowBackground(Color.clear)
            }
            if !model.loaded {
                ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
            } else {
                day(model)
                if !model.waiting.isEmpty { waiting(model) }
            }
        }
        .scrollContentBackground(.hidden)
        .refreshable { await model.load() }
        .sheet(item: $selected) { item in
            AppointmentSheet(model: model, item: item, staff: model.current?.userId)
        }
        .sheet(isPresented: $booking) {
            BookSheet(model: model)
        }
    }

    @ViewBuilder
    private func day(_ model: CalendarModel) -> some View {
        let items = model.current?.items ?? []
        if items.isEmpty {
            EmptyState(title: "appointments.emptyTitle", message: "appointments.emptyBody", symbol: "calendar")
                .listRowBackground(Color.clear)
        } else {
            Section {
                ForEach(items) { item in
                    Button { selected = item } label: { AppointmentRow(item: item) }
                        .buttonStyle(.plain)
                        .disabled(!item.isAppointment)
                }
            }
        }
    }

    private func waiting(_ model: CalendarModel) -> some View {
        Section {
            ForEach(Array(model.waiting.enumerated()), id: \.offset) { _, w in
                HStack {
                    Text(verbatim: w.client).font(.body.weight(.semibold))
                    Spacer()
                    Text(verbatim: w.service).font(.footnote).foregroundStyle(BrandColor.inkMuted)
                }
                .accessibilityElement(children: .combine)
            }
        } header: {
            ChipSectionHeader(title: "appointments.waiting", symbol: "bell", color: AccentHue.sun.color)
        } footer: {
            Text("appointments.waitingHint")
        }
    }
}

/// "‹ יום רביעי, 23 בדצמבר ›" and a way back to today.
private struct DayStepper: View {
    let model: CalendarModel

    var body: some View {
        HStack(spacing: Space.s2) {
            Button { Task { await model.step(-1) } } label: {
                Image(systemName: "chevron.backward").frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel(Text("appointments.prevDay"))
            Spacer(minLength: 0)
            Button { Task { await model.go(to: JerusalemTime.today()) } } label: {
                Text(verbatim: ShiftText.day(model.day))
                    .font(.headline)
                    .foregroundStyle(BrandColor.ink)
                    .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("appointments.today"))
            Spacer(minLength: 0)
            Button { Task { await model.step(1) } } label: {
                Image(systemName: "chevron.forward").frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel(Text("appointments.nextDay"))
        }
        .buttonStyle(.glass)
    }
}

/// Whose day: a chip per person, each in their own colour.
private struct PersonPicker: View {
    let model: CalendarModel

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.s2) {
                ForEach(model.people) { p in
                    let hue = AccentHash.hue(for: p.userId)
                    let on = p.userId == model.current?.userId
                    Button { model.person = p.userId } label: {
                        HStack(spacing: Space.s1) {
                            Text(verbatim: p.name).font(.subheadline.weight(.semibold))
                            Text(verbatim: String(p.items.filter(\.isAppointment).count))
                                .font(.caption.weight(.bold)).monospacedDigit()
                        }
                        .foregroundStyle(on ? hue.color : BrandColor.ink)
                        .padding(.horizontal, Space.s3)
                        .frame(minHeight: 44)
                        .background(on ? hue.soft : BrandColor.surfaceRaised, in: .capsule)
                        .overlay(Capsule().strokeBorder(on ? hue.color : BrandColor.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }
}

/// The time, who, what for, and where it stands.
private struct AppointmentRow: View {
    @Environment(\.fmt) private var fmt
    let item: CalendarItemOut

    var body: some View {
        HStack(alignment: .top, spacing: Space.s3) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: fmt.clock(item.startsAt)).font(.headline)
                Text(verbatim: fmt.clock(item.endsAt)).font(.caption).foregroundStyle(BrandColor.inkMuted)
            }
            .monospacedDigit()
            .frame(width: 56, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Group {
                    if item.isTimeOff { Text("appointments.timeOff") } else { Text(verbatim: item.client) }
                }
                .font(.body.weight(.semibold))
                .foregroundStyle(BrandColor.ink)
                if let service = item.service {
                    Text(verbatim: service).font(.footnote).foregroundStyle(BrandColor.inkMuted)
                }
            }
            Spacer(minLength: 0)
            if item.isAppointment { AppointmentBadge(item: item) }
        }
        .frame(minHeight: 48)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// One word for where it stands: paid, no show, done, coming, booked.
private struct AppointmentBadge: View {
    @Environment(\.fmt) private var fmt
    let item: CalendarItemOut

    var body: some View {
        if let paid = item.paidAgorot {
            ShiftBadge(text: Text(verbatim: fmt.money(paid)), tone: .success)
        } else if item.status == .noShow {
            ShiftBadge(text: Text("appointments.status.noShow"), tone: .warning)
        } else if item.status == .done {
            ShiftBadge(text: Text("appointments.status.done"), tone: .info)
        } else if item.confirmed {
            ShiftBadge(text: Text("appointments.status.confirmed"), tone: .success)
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
                .buttonStyle(.glassProminent)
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
        List {
            if let model {
                if let problem = model.problem {
                    ProblemBanner(error: problem).listRowBackground(Color.clear)
                }
                Section {
                    ForEach(model.list) { b in row(b) }
                    Button("barbers.add", systemImage: "person.badge.plus") {
                        name = ""
                        phone = ""
                        model.problem = nil
                        adding = true
                    }
                } footer: {
                    Text("barbers.intro")
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle(Text("barbers.title"))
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

    private func row(_ b: BarberOut) -> some View {
        HStack(spacing: Space.s3) {
            WorkerFace(name: b.name, photo: nil, size: 40, id: b.userId)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: b.name).font(.body.weight(.semibold))
                Text("barbers.upcoming \(b.upcoming)").font(.footnote).foregroundStyle(BrandColor.inkMuted)
                if !b.hasHours {
                    Text("barbers.noHours").font(.footnote).foregroundStyle(BrandColor.warning)
                }
            }
        }
        .swipeActions {
            Button("barbers.remove", role: .destructive) { removing = b }
        }
        .contextMenu {
            Button("barbers.remove", systemImage: "trash", role: .destructive) { removing = b }
        }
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
        List {
            Section {
                Picker("revenue.period", selection: $period) {
                    Text("revenue.today").tag(RevenuePeriod.today)
                    Text("revenue.week").tag(RevenuePeriod.week)
                    Text("revenue.month").tag(RevenuePeriod.month)
                }
                .pickerStyle(.segmented)
                .onChange(of: period) { _, next in Task { await model?.load(next) } }
            }
            .listRowBackground(Color.clear)
            if let problem = model?.problem {
                ProblemBanner(error: problem) { Task { await model?.load() } }.listRowBackground(Color.clear)
            }
            if let report = model?.report {
                if report.staff.isEmpty {
                    EmptyState(title: "revenue.emptyTitle", message: "revenue.emptyBody", symbol: "banknote")
                        .listRowBackground(Color.clear)
                } else {
                    Section {
                        HStack {
                            Text("revenue.total").font(.headline)
                            Spacer()
                            Text(verbatim: fmt.money(report.revenueAgorot)).font(.title2.weight(.bold)).monospacedDigit()
                        }
                    }
                    ForEach(report.staff) { s in person(s) }
                }
            } else if model?.problem == nil {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .navigationTitle(Text("revenue.title"))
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

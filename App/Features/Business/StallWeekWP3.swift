import EponaKit
import SwiftUI

// "Where are we today" → the fixed week: the weekly schedule (per day, which place and from when
// to when, saved as a whole), the saved places and "closed on holidays". The web's
// `stall/office/ScheduleEditor.tsx`, `StallScreen.tsx::PlacesCard` / `ChangesCard`, natively.

struct StallWeekScreen: View {
    @Environment(AppModel.self) private var app

    var body: some View { StallWeekHost(api: app.api) }
}

private struct StallWeekHost: View {
    @State private var model: StallWeekModel

    init(api: APIClient) { _model = State(initialValue: StallWeekModel(api: api)) }

    var body: some View { StallWeekView(model: model) }
}

struct StallWeekView: View {
    @Environment(\.fmt) private var fmt
    @Bindable var model: StallWeekModel
    @State private var confirmDiscard = false

    var body: some View {
        Form {
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }
                    .listRowBackground(Color.clear)
            }
            if model.setup == nil {
                if model.problem == nil {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 120)
                        .listRowBackground(Color.clear)
                }
            } else {
                placesLink
                if model.places.isEmpty {
                    Section {
                        Text("stallToday.week.noPlaces").foregroundStyle(BrandColor.inkMuted)
                    }
                } else {
                    ForEach(StallWeek.weekdays, id: \.self) { day in
                        daySection(day)
                    }
                    if model.overlap {
                        Section {
                            Label("stallToday.week.overlap", icon: "exclamationmark.triangle.fill")
                                .foregroundStyle(BrandColor.warning)
                        }
                    }
                }
                holidays
            }
        }
        .scrollContentBackground(.hidden)
        .background(Backdrop())
        .navigationTitle(Text("stallToday.week.title"))
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("stallToday.week.save") {
                    Task { await model.saveWeek() }
                }
                .disabled(!model.canSave)
            }
            if model.dirty {
                ToolbarItem(placement: .cancellationAction) {
                    Button("stallToday.week.discard", role: .destructive) { confirmDiscard = true }
                }
            }
        }
        .confirmationDialog(Text("stallToday.week.discardTitle"), isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("stallToday.week.discardConfirm", role: .destructive) { model.discard() }
            Button("action.cancel", role: .cancel) {}
        }
        .sensoryFeedback(.success, trigger: model.saved)
        .refreshable { await model.load() }
        .task { await model.load() }
    }

    private var placesLink: some View {
        Section {
            NavigationLink {
                StallPlacesView(model: model)
            } label: {
                HStack {
                    Label("stallToday.places.title", icon: "mappin.and.ellipse")
                    Spacer()
                    Text(String(model.places.count)).monospacedDigit().foregroundStyle(BrandColor.inkMuted)
                }
            }
        } footer: {
            Text("stallToday.week.body")
        }
    }

    @ViewBuilder
    private func daySection(_ day: Int) -> some View {
        let slots = StallWeek.slots(on: day, model.slots)
        Section {
            if slots.isEmpty {
                Text("stallToday.week.closedDay").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
            }
            ForEach(slots) { slot in
                StallSlotRow(slot: slot, places: model.places) { model.update($0) }
                    .swipeActions(edge: .trailing) {
                        Button("stallToday.week.remove", systemImage: "trash", role: .destructive) {
                            model.remove(slot.id)
                        }
                    }
            }
            Button("stallToday.week.add", systemImage: "plus") { model.add(weekday: day) }
                .disabled(model.slots.count >= StallWeek.maxSlots)
        } header: {
            Text(verbatim: StandTime.weekdayName(day, locale: fmt.locale))
        }
    }

    @ViewBuilder
    private var holidays: some View {
        if let setup = model.setup {
            Section {
                Toggle(isOn: Binding(
                    get: { setup.closedOnHolidays ?? false },
                    set: { value in Task { await model.setClosedOnHolidays(value) } }
                )) {
                    Text("stallToday.holidays.label")
                }
                .disabled(model.busy)
                ForEach((setup.holidays ?? []).prefix(6), id: \.date) { h in
                    HStack {
                        Text(verbatim: fmt.locale == .en ? h.nameEn : h.nameHe)
                        Spacer()
                        Text(verbatim: weekdayDate(h.date)).font(.caption).foregroundStyle(BrandColor.inkMuted)
                        if h.closed {
                            ToneBadge(text: Text("stallToday.holidays.closed"), tone: .warning)
                        }
                    }
                    .font(.subheadline)
                }
            } header: {
                Text("stallToday.holidays.title")
            } footer: {
                Text("stallToday.holidays.body")
            }
        }
    }

    private func weekdayDate(_ day: LocalDate) -> String {
        let date = JerusalemTime.start(of: day)
        let f = DateFormatter()
        f.locale = Locale(identifier: fmt.locale == .en ? "en_IL" : "he_IL")
        f.timeZone = JerusalemTime.zone
        f.setLocalizedDateFormatFromTemplate("EEEdMMM")
        return f.string(from: date)
    }
}

/// One weekly opening: place, from, to (an end at or before the start runs past midnight).
struct StallSlotRow: View {
    let slot: StallDraftSlot
    let places: [PlaceOut]
    let onChange: (StallDraftSlot) -> Void

    private var overnight: Bool { StallWeek.isOvernight(start: slot.start, end: slot.end) }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Picker("stallToday.week.place", selection: placeBinding) {
                if slot.placeId == nil {
                    Text("stallToday.week.pickPlace").tag(UUID?.none)
                }
                ForEach(places, id: \.self) { p in
                    if let id = p.id { Text(verbatim: p.name).tag(UUID?.some(id)) }
                }
            }
            HStack(spacing: Space.s3) {
                DatePicker("stallToday.from", selection: time(start: true), displayedComponents: .hourAndMinute)
                DatePicker("stallToday.to", selection: time(start: false), displayedComponents: .hourAndMinute)
            }
            .font(.subheadline)
            .environment(\.timeZone, JerusalemTime.zone)
            if overnight {
                Label("stallToday.week.overnight", icon: "moon.stars")
                    .font(.caption)
                    .foregroundStyle(BrandColor.inkMuted)
            }
            if slot.placeId == nil {
                Text("stallToday.week.needPlace").font(.caption).foregroundStyle(BrandColor.danger)
            } else if slot.start == slot.end {
                Text("stallToday.week.sameTimes").font(.caption).foregroundStyle(BrandColor.danger)
            }
        }
        .padding(.vertical, Space.s1)
    }

    private var placeBinding: Binding<UUID?> {
        Binding<UUID?>(
            get: { slot.placeId },
            set: { value in
                var next = slot
                next.placeId = value
                onChange(next)
            }
        )
    }

    private func time(start: Bool) -> Binding<Date> {
        Binding<Date>(
            get: { StandTime.date(StallWeek.minutes(start ? slot.start : slot.end)) },
            set: { date in
                var next = slot
                let text = StallWeek.hhmm(StandTime.minutes(date, closing: false))
                if start { next.start = text } else { next.end = text }
                onChange(next)
            }
        )
    }
}

// MARK: places

/// The stall's saved places: add, edit (name, address, note), remove; "check on Waze" opens the
/// place's own link.
struct StallPlacesView: View {
    @Bindable var model: StallWeekModel
    @State private var editing: PlaceEdit?
    @State private var removing: PlaceOut?
    @Environment(\.openURL) private var openURL

    struct PlaceEdit: Identifiable {
        let place: PlaceOut?
        var id: String { place?.id?.uuidString ?? "new" }
    }

    var body: some View {
        List {
            if let problem = model.problem {
                ProblemBanner(error: problem).listRowBackground(Color.clear)
            }
            Section {
                if model.places.isEmpty {
                    EmptyState(title: "stallToday.places.emptyTitle", message: "stallToday.places.empty", symbol: "mappin.slash")
                        .listRowBackground(Color.clear)
                }
                ForEach(model.places, id: \.self) { p in
                    Button { editing = PlaceEdit(place: p) } label: { row(p) }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .trailing) {
                            Button("stallToday.places.remove", systemImage: "trash", role: .destructive) { removing = p }
                        }
                        .contextMenu {
                            Button("stallToday.places.edit", systemImage: "pencil") { editing = PlaceEdit(place: p) }
                            if let waze = p.wazeUrl.flatMap(URL.init(string:)) {
                                Button("stallToday.places.check", systemImage: "car") { openURL(waze) }
                            }
                            Button("stallToday.places.remove", systemImage: "trash", role: .destructive) { removing = p }
                        }
                }
            } footer: {
                Text("stallToday.places.body")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Backdrop())
        .navigationTitle(Text("stallToday.places.title"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("stallToday.places.add", systemImage: "plus") { editing = PlaceEdit(place: nil) }
            }
        }
        .sheet(item: $editing) { edit in
            StallPlaceSheet(model: model, place: edit.place)
        }
        .confirmationDialog(Text("stallToday.places.removeTitle \(removing?.name ?? "")"),
                            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible) {
            Button("stallToday.places.removeConfirm", role: .destructive) {
                guard let p = removing else { return }
                removing = nil
                Task { await model.deletePlace(p) }
            }
            Button("action.cancel", role: .cancel) { removing = nil }
        } message: {
            Text("stallToday.places.removeBody")
        }
    }

    private func row(_ p: PlaceOut) -> some View {
        HStack(spacing: Space.s3) {
            AccentChip(symbol: "mappin", color: AccentHue.sky.color, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: p.name).font(.body.weight(.semibold)).foregroundStyle(BrandColor.ink)
                let extra = [p.address, p.note].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                if !extra.isEmpty {
                    Text(verbatim: extra).font(.footnote).foregroundStyle(BrandColor.inkMuted).lineLimit(2)
                }
            }
            Spacer(minLength: Space.s2)
            Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(BrandColor.inkMuted)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 52)
        .contentShape(.rect)
    }
}

struct StallPlaceSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: StallWeekModel
    let place: PlaceOut?
    @State private var name: String
    @State private var address: String
    @State private var note: String

    init(model: StallWeekModel, place: PlaceOut?) {
        self.model = model
        self.place = place
        _name = State(initialValue: place?.name ?? "")
        _address = State(initialValue: place?.address ?? "")
        _note = State(initialValue: place?.note ?? "")
    }

    private var valid: Bool {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return !n.isEmpty && n.count <= 80 && address.count <= 200 && note.count <= 200
    }

    var body: some View {
        NavigationStack {
            Form {
                if let problem = model.problem {
                    ProblemBanner(error: problem).listRowBackground(Color.clear)
                }
                Section {
                    TextField("stallToday.places.name", text: $name, prompt: Text("stallToday.places.namePlaceholder"))
                    TextField("stallToday.places.address", text: $address)
                        .textContentType(.fullStreetAddress)
                } footer: {
                    Text("stallToday.places.addressHint")
                }
                Section {
                    TextField("stallToday.places.note", text: $note, prompt: Text("stallToday.places.notePlaceholder"))
                }
            }
            .siteGround()
            .navigationTitle(place == nil ? Text("stallToday.places.add") : Text("stallToday.places.edit"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.close", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("stallToday.places.save") {
                        Task {
                            if await model.savePlace(place, name: name, address: address, note: note) { dismiss() }
                        }
                    }
                    .disabled(!valid || model.busy)
                }
            }
            .onAppear { model.problem = nil }
        }
        .presentationDetents([.medium, .large])
    }
}

/// The saved places on their own (from "where are we today").
struct StallPlacesScreen: View {
    @Environment(AppModel.self) private var app

    var body: some View { StallPlacesHost(api: app.api) }
}

private struct StallPlacesHost: View {
    @State private var model: StallWeekModel

    init(api: APIClient) { _model = State(initialValue: StallWeekModel(api: api)) }

    var body: some View {
        StallPlacesView(model: model)
            .refreshable { await model.load() }
            .task { await model.load() }
    }
}

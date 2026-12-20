import EponaKit
import MapKit
import SwiftUI

// The stand sheet's opening hours, map point (MapKit pin or a built-in city), short code,
// presence radius and managers: the web's `BranchesManager.tsx::BranchSheet`, natively.

/// Minutes after midnight ↔ a time of day for the hour/minute pickers, in Israel's zone.
enum StandTime {
    static var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = JerusalemTime.zone
        return cal
    }

    static func date(_ minutes: Int) -> Date {
        let start = calendar.startOfDay(for: Date())
        return start.addingTimeInterval(TimeInterval(max(0, min(1440, minutes)) * 60))
    }

    static func minutes(_ date: Date, closing: Bool) -> Int {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return StandHours.minutes(hour: c.hour ?? 0, minute: c.minute ?? 0, closing: closing)
    }

    static func weekdayName(_ index: Int, locale: AppLocale) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Locale(identifier: locale == .en ? "en_IL" : "he_IL")
        let names = cal.weekdaySymbols
        return names.indices.contains(index) ? names[index] : ""
    }
}

/// Opening hours: one window per weekday, closed days switched off, "copy Sunday".
struct StandHoursSection: View {
    @Environment(\.fmt) private var fmt
    @Binding var week: [StandDayHours]

    var body: some View {
        Section {
            ForEach(Array(week.indices), id: \.self) { day in
                dayRow(day)
            }
            Button("stand.hours.copySunday", systemImage: "doc.on.doc") {
                week = StandHours.copySunday(week)
            }
        } header: {
            Text("stand.hours.title")
        } footer: {
            if week.contains(where: { !$0.isValid }) {
                Text("stand.hours.invalid").foregroundStyle(BrandColor.danger)
            } else {
                Text("stand.hours.hint")
            }
        }
    }

    @ViewBuilder
    private func dayRow(_ day: Int) -> some View {
        let open = Binding<Bool>(
            get: { week.indices.contains(day) ? !week[day].closed : false },
            set: { value in if week.indices.contains(day) { week[day].closed = !value } }
        )
        VStack(alignment: .leading, spacing: Space.s2) {
            Toggle(isOn: open) {
                Text(verbatim: StandTime.weekdayName(day, locale: fmt.locale)).font(.body.weight(.semibold))
            }
            if open.wrappedValue {
                HStack(spacing: Space.s3) {
                    DatePicker("stand.hours.opens", selection: time(day, closing: false), displayedComponents: .hourAndMinute)
                    DatePicker("stand.hours.closes", selection: time(day, closing: true), displayedComponents: .hourAndMinute)
                }
                .font(.subheadline)
                .environment(\.timeZone, JerusalemTime.zone)
            } else {
                Text("stand.hours.closedDay").font(.footnote).foregroundStyle(BrandColor.inkMuted)
            }
        }
        .padding(.vertical, Space.s1)
    }

    private func time(_ day: Int, closing: Bool) -> Binding<Date> {
        Binding<Date>(
            get: {
                guard week.indices.contains(day) else { return StandTime.date(0) }
                return StandTime.date(closing ? week[day].end : week[day].start)
            },
            set: { date in
                guard week.indices.contains(day) else { return }
                let m = StandTime.minutes(date, closing: closing)
                if closing { week[day].end = m } else { week[day].start = m }
            }
        )
    }
}

/// The stand's place: a built-in city (its centre) or a pin dropped on the map (tap), typed
/// coordinates, the short code and an own presence radius. No location of the person is used.
struct StandPlaceSection: View {
    @Environment(Theme.self) private var theme
    @Environment(\.fmt) private var fmt
    @Binding var draft: StandPlaceDraft
    let cities: [CityOut]
    @State private var camera: MapCameraPosition = .automatic
    @State private var latText = ""
    @State private var lngText = ""

    /// Israel's middle, for a stand without a point yet.
    private static let israel = CLLocationCoordinate2D(latitude: 31.6, longitude: 34.9)

    private var city: CityOut? { cities.first { $0.key == draft.cityKey } }

    /// Where the marker sits: the pin, or the picked city's centre.
    private var point: CLLocationCoordinate2D? {
        switch draft.mode {
        case .pin:
            guard let lat = draft.lat, let lng = draft.lng else { return nil }
            return CLLocationCoordinate2D(latitude: lat, longitude: lng)
        case .city:
            guard let city else { return nil }
            return CLLocationCoordinate2D(latitude: city.lat, longitude: city.lng)
        }
    }

    var body: some View {
        Section {
            Picker("stand.place.mode", selection: $draft.mode) {
                Text("stand.place.byCity").tag(StandPlaceMode.city)
                Text("stand.place.byPin").tag(StandPlaceMode.pin)
            }
            .pickerStyle(.segmented)
            if draft.mode == .city {
                Picker("stand.place.city", selection: $draft.cityKey) {
                    Text("stand.place.noCity").tag("")
                    ForEach(cities) { c in
                        Text(verbatim: fmt.locale == .en ? c.en : c.he).tag(c.key)
                    }
                }
            }
            map
                .frame(height: 240)
                .clipShape(.rect(cornerRadius: Radius.md))
                .listRowInsets(EdgeInsets(top: Space.s2, leading: Space.s2, bottom: Space.s2, trailing: Space.s2))
            if draft.mode == .pin {
                HStack(spacing: Space.s3) {
                    TextField("stand.place.lat", text: $latText)
                        .keyboardType(.decimalPad)
                        .ltrInput(.leading)
                        .onSubmit { readTyped() }
                    TextField("stand.place.lng", text: $lngText)
                        .keyboardType(.decimalPad)
                        .ltrInput(.leading)
                        .onSubmit { readTyped() }
                }
                .environment(\.layoutDirection, .leftToRight)
                .monospacedDigit()
                if let lat = draft.lat, let lng = draft.lng, !StandPlaceDraft.inIsrael(lat: lat, lng: lng) {
                    Text("stand.place.outside").font(.footnote).foregroundStyle(BrandColor.danger)
                }
                if draft.lat != nil {
                    Button("stand.place.clearPin", systemImage: "mappin.slash", role: .destructive) {
                        draft.lat = nil
                        draft.lng = nil
                    }
                }
            }
            TextField("stand.place.code", text: $draft.code)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
            Toggle("stand.place.ownRadius", isOn: $draft.ownRadius)
            if draft.ownRadius {
                VStack(alignment: .leading, spacing: Space.s1) {
                    Text("stand.place.radius \(draft.radius)").font(.subheadline).monospacedDigit()
                    Slider(value: radius, in: 50...1000, step: 10) {
                        Text("stand.place.radiusLabel")
                    }
                }
            }
        } header: {
            Text("stand.place.title")
        } footer: {
            Text(draft.mode == .pin ? LocalizedStringKey("stand.place.pinHint") : LocalizedStringKey("stand.place.cityHint"))
        }
        .onAppear {
            syncTyped()
            recentre()
        }
        .onChange(of: draft.cityKey) { recentre() }
        .onChange(of: draft.mode) { recentre() }
        .onChange(of: latText) { readTyped() }
        .onChange(of: lngText) { readTyped() }
    }

    private var map: some View {
        MapReader { proxy in
            Map(position: $camera) {
                if let point {
                    Marker("stand.place.marker", systemImage: "storefront", coordinate: point)
                        .tint(theme.accent)
                    if draft.ownRadius {
                        MapCircle(center: point, radius: CLLocationDistance(draft.radius))
                            .foregroundStyle(theme.accent.opacity(0.18))
                            .stroke(theme.accent, lineWidth: 1)
                    }
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .onTapGesture { location in
                guard let c = proxy.convert(location, from: .local) else { return }
                draft.mode = .pin
                draft.lat = (c.latitude * 1_000_000).rounded() / 1_000_000
                draft.lng = (c.longitude * 1_000_000).rounded() / 1_000_000
                syncTyped()
            }
            .accessibilityLabel(Text("stand.place.mapLabel"))
        }
    }

    private var radius: Binding<Double> {
        Binding<Double>(
            get: { Double(draft.radius) },
            set: { draft.radius = Int($0.rounded()) }
        )
    }

    private func recentre() {
        let centre = point ?? Self.israel
        let meters: CLLocationDistance = point == nil ? 250_000 : (draft.mode == .city ? 6_000 : 1_200)
        camera = .region(MKCoordinateRegion(center: centre, latitudinalMeters: meters, longitudinalMeters: meters))
    }

    private func syncTyped() {
        latText = draft.lat.map { String(format: "%.6f", $0) } ?? ""
        lngText = draft.lng.map { String(format: "%.6f", $0) } ?? ""
    }

    /// Typed coordinates (a comma works as the decimal point too).
    private func readTyped() {
        let lat = Double(latText.replacingOccurrences(of: ",", with: "."))
        let lng = Double(lngText.replacingOccurrences(of: ",", with: "."))
        if latText.isEmpty && lngText.isEmpty {
            draft.lat = nil
            draft.lng = nil
        } else if let lat, let lng, abs((draft.lat ?? 999) - lat) > 0.000_001 || abs((draft.lng ?? 999) - lng) > 0.000_001 {
            draft.lat = lat
            draft.lng = lng
        }
    }
}

/// The stand's managers: who gets its alerts and sees only it (the web's checkboxes).
struct StandManagersSection: View {
    let members: [MemberOptionOut]
    @Binding var selected: Set<UUID>

    var body: some View {
        Section {
            if members.isEmpty {
                Text("stand.managers.none").foregroundStyle(BrandColor.inkMuted)
            }
            ForEach(members) { m in
                Toggle(isOn: Binding(
                    get: { selected.contains(m.userId) },
                    set: { on in
                        if on { selected.insert(m.userId) } else { selected.remove(m.userId) }
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: m.name)
                        Text(StandRoleCopy.role(m.role)).font(.caption).foregroundStyle(BrandColor.inkMuted)
                    }
                }
            }
        } header: {
            Text("stand.managers.title")
        } footer: {
            Text("stand.managers.hint")
        }
    }
}

enum StandRoleCopy {
    static func role(_ key: String) -> LocalizedStringResource {
        switch key {
        case "owner": "stand.role.owner"
        case "manager", "branch_manager": "stand.role.manager"
        case "shift_manager": "stand.role.shiftManager"
        case "supply": "stand.role.supply"
        case "finance": "stand.role.finance"
        default: "stand.role.staff"
        }
    }
}

import EponaKit
import SwiftUI

// "ימים ושעות פעילות" (the web's `components/stall-ops/ActiveHours.tsx`, `GET/PUT
// /v1/stall-ops/active-hours`): the days and hours the business works. Automatic SMS to staff go
// out only inside them (and up to an hour before an opening); with none set nothing is texted,
// and the screen says so. `ops:manage` changes them; others read.

struct ActiveHoursScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.locale) private var locale
    @State private var saved: ActiveHoursOut?
    @State private var rows: [ActiveDayRow] = []
    @State private var problem: Error?
    @State private var busy = false
    @State private var notice = false

    private var canEdit: Bool { app.session.capabilities.manageOps }
    private var bad: [Int] { ActiveHoursLogic.badDays(rows) }

    var body: some View {
        SitePage(title: Text("activeHours.title"), subtitle: "activeHours.subtitle") { SiteSections {
            if let problem {
                ProblemBanner(error: APIError.from(problem)) { Task { await load() } }
                    .sitePlain()
            }
            if notice {
                NoticeBanner(text: "activeHours.saved")
                    .sitePlain()
                    .task {
                        try? await Task.sleep(for: .seconds(3))
                        notice = false
                    }
            }
            if let saved {
                Section {
                    ActiveHoursState(hours: saved)
                }
                if canEdit {
                    Section("activeHours.presets") {
                        WrapRow(spacing: Space.s2) {
                            ForEach(ActiveHoursPreset.allCases, id: \.self) { preset in
                                Button {
                                    rows = ActiveHoursLogic.apply(preset, to: rows)
                                } label: {
                                    Text(Self.presetTitle(preset))
                                }
                                .buttonStyle(.brandSecondary)
                            }
                        }
                    }
                }
                Section {
                    ForEach($rows) { $row in
                        dayRow($row)
                    }
                } footer: {
                    Text("activeHours.how \(saved.leadMinutes)")
                }
                if !canEdit {
                    Section { Text("activeHours.ownerOnly").foregroundStyle(BrandColor.inkMuted) }
                }
            }
        } }
        .overlay { if saved == nil && problem == nil { ProgressView() } }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if saved != nil && canEdit {
                SettingsSaveBar(busy: busy, enabled: !busy && bad.isEmpty && dirty) {
                    Task { await save() }
                }
            }
        }
        .task { await load() }
    }

    private var dirty: Bool {
        guard let saved else { return false }
        return ActiveHoursLogic.ranges(rows) != saved.ranges
    }

    @ViewBuilder
    private func dayRow(_ row: Binding<ActiveDayRow>) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Toggle(isOn: row.on) { Text(Self.dayName(row.wrappedValue.day)) }
                .disabled(!canEdit)
            if row.wrappedValue.on {
                HStack {
                    DatePicker("activeHours.from", selection: minutes(row.start), displayedComponents: .hourAndMinute)
                    DatePicker("activeHours.to", selection: minutes(row.end), displayedComponents: .hourAndMinute)
                }
                .font(.subheadline)
                .disabled(!canEdit)
                if bad.contains(row.wrappedValue.day) {
                    Label("activeHours.badTimes", icon: "exclamationmark.circle")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(BrandColor.danger)
                }
            }
        }
        .padding(.vertical, Space.s1)
    }

    /// Minutes from midnight ↔ a time of day in Israel (the picker shows only the time).
    private func minutes(_ value: Binding<Int>) -> Binding<Date> {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Jerusalem") ?? .current
        let midnight = calendar.startOfDay(for: Date())
        return Binding(
            get: { midnight.addingTimeInterval(TimeInterval(min(value.wrappedValue, 1439) * 60)) },
            set: { date in
                let parts = calendar.dateComponents([.hour, .minute], from: date)
                let m = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
                // 00:00 as a closing time means the end of the day.
                value.wrappedValue = m == 0 && value.wrappedValue > 0 ? 1440 : m
            }
        )
    }

    private func load() async {
        do {
            let out = try await app.api.send(API.getActiveHours())
            saved = out
            rows = ActiveHoursLogic.rows(out.ranges)
            problem = nil
        } catch {
            if saved == nil { problem = error }
        }
    }

    private func save() async {
        busy = true
        defer { busy = false }
        do {
            let out = try await app.api.send(API.setActiveHours(ActiveHoursIn(ranges: ActiveHoursLogic.ranges(rows))))
            saved = out
            rows = ActiveHoursLogic.rows(out.ranges)
            problem = nil
            notice = true
        } catch {
            problem = error
        }
    }

    static func dayName(_ day: Int) -> LocalizedStringKey {
        switch day {
        case 0: "activeHours.day.0"
        case 1: "activeHours.day.1"
        case 2: "activeHours.day.2"
        case 3: "activeHours.day.3"
        case 4: "activeHours.day.4"
        case 5: "activeHours.day.5"
        default: "activeHours.day.6"
        }
    }

    static func presetTitle(_ preset: ActiveHoursPreset) -> LocalizedStringKey {
        switch preset {
        case .everyDay: "activeHours.preset.everyDay"
        case .weekdays: "activeHours.preset.weekdays"
        case .fridayOnly: "activeHours.preset.fridayOnly"
        case .none: "activeHours.preset.none"
        }
    }
}

/// The line on top: not set (no SMS at all), or whether texts go out right now.
struct ActiveHoursState: View {
    let hours: ActiveHoursOut

    var body: some View {
        if hours.isSet {
            Label(hours.textsNow ? "activeHours.stateOn" : "activeHours.stateOff", systemImage: "clock")
                .font(.subheadline)
                .foregroundStyle(BrandColor.inkMuted)
        } else {
            Label("activeHours.notSet", icon: "bell.slash")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(BrandColor.ink)
        }
    }
}

/// On the owner's home while no business hours are set: no SMS go out until they are.
struct ActiveHoursBanner: View {
    @Environment(AppModel.self) private var app
    @State private var hours: ActiveHoursOut?

    var body: some View {
        Group {
            if let hours, !hours.isSet {
                NavigationLink {
                    ActiveHoursScreen()
                } label: {
                    VStack(alignment: .leading, spacing: Space.s1) {
                        HStack(alignment: .firstTextBaseline, spacing: Space.s2) {
                            BrandIcon("bell.slash")
                            Text("activeHours.banner").fixedSize(horizontal: false, vertical: true)
                        }
                        Text("activeHours.bannerAction")
                            .font(.sansBold(15, relativeTo: .subheadline))
                            .foregroundStyle(BrandColor.meadowStrong)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .font(.sansSemibold(15, relativeTo: .subheadline))
                    .foregroundStyle(BrandColor.ink)
                    .padding(Space.s3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background {
                        RoundedRectangle(cornerRadius: Radius.md).fill(BrandColor.surfaceRaised)
                        RoundedRectangle(cornerRadius: Radius.md).fill(BrandColor.warning.opacity(0.18))
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .task {
            guard app.session.capabilities.manageOps else { return }
            hours = try? await app.api.send(API.getActiveHours())
        }
    }
}

import EponaKit
import SwiftUI

/// The site's `TeamDayCalendar`: one day with the hours down the side and a column per person, each
/// thing in it as a block by its start and its length. The hours stay put while the people scroll.
struct DayGrid: View {
    let people: [StaffCalendarOut]
    let day: LocalDate
    let open: (CalendarItemOut, UUID) -> Void
    @State private var width: CGFloat = 0

    private static let hour: CGFloat = 80
    private static let head: CGFloat = 44

    var body: some View {
        let hours = AppointmentLogic.hours(people, on: day)
        let column = max(100, width / CGFloat(max(people.count, 1)))
        HStack(alignment: .top, spacing: 0) {
            gutter(hours)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(Array(people.enumerated()), id: \.element.id) { index, person in
                        self.column(person, tone: DayTone.person(index), hours: hours, width: column)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        }
        .background(BrandColor.surfaceRaised)
        .clipShape(.rect(cornerRadius: Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
        // Blocks are as tall as their time, so the words in them grow only a little.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private func gutter(_ hours: ClosedRange<Int>) -> some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: Self.head)
            ForEach(Array(hours.dropLast()), id: \.self) { h in
                Text(verbatim: h == hours.lowerBound ? "" : JerusalemTime.clock(minutes: h * 60))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(BrandColor.inkMuted)
                    .offset(y: -6)
                    .frame(width: 52, height: Self.hour, alignment: .top)
            }
        }
        // Fixed: the empty corner above the hours would take half the width.
        .frame(width: 52)
        .accessibilityHidden(true)
    }

    private func column(_ person: StaffCalendarOut, tone: DayTone, hours: ClosedRange<Int>, width: CGFloat) -> some View {
        VStack(spacing: 0) {
            Text(verbatim: person.name)
                .font(.sansBold(15, relativeTo: .subheadline)).foregroundStyle(BrandColor.ink)
                .lineLimit(1).minimumScaleFactor(0.8)
                .padding(.horizontal, Space.s2)
                .frame(width: width, height: Self.head)
                .accessibilityAddTraits(.isHeader)
            ZStack(alignment: .topLeading) {
                VStack(spacing: 0) {
                    ForEach(Array(hours.dropLast()), id: \.self) { _ in
                        BrandColor.line.frame(height: 1)
                        Color.clear.frame(height: Self.hour - 1)
                    }
                }
                .accessibilityHidden(true)
                ForEach(AppointmentLogic.place(person.items, on: day, hours: hours)) { placed in
                    let lane = width / CGFloat(placed.lanes)
                    let height = CGFloat(placed.minutes) / 60 * Self.hour
                    Button { open(placed.item, person.userId) } label: {
                        DayBlock(item: placed.item, tone: placed.item.isAppointment ? tone : .neutral, height: height)
                    }
                    .buttonStyle(.plain)
                    .disabled(!placed.item.isAppointment)
                    .frame(width: max(0, lane - 4), height: max(20, height - 2))
                    .padding(.leading, CGFloat(placed.lane) * lane + 2)
                    .padding(.top, CGFloat(placed.top) / 60 * Self.hour)
                }
            }
            .frame(width: width, height: CGFloat(hours.count - 1) * Self.hour, alignment: .topLeading)
            .clipped()
        }
        .overlay(alignment: .leading) { BrandColor.line.frame(width: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: person.name))
    }
}

/// A colour per person, by their place in the team; time off and the rest stay grey.
private enum DayTone {
    case meadow, info, gallop, hay, neutral

    static func person(_ index: Int) -> DayTone { [.meadow, .info, .gallop, .hay][index % 4] }

    var edge: Color {
        switch self {
        case .meadow: BrandColor.meadow
        case .info: BrandColor.info
        case .gallop: BrandColor.gallop
        case .hay: BrandColor.gallopInk
        case .neutral: BrandColor.lineStrong
        }
    }

    var ground: Color {
        switch self {
        case .meadow: BrandColor.meadowSoft
        case .info: BrandColor.surfaceRaised.mix(with: BrandColor.info, by: 0.14)
        case .gallop: BrandColor.gallopSoft
        case .hay: BrandColor.hay
        case .neutral: BrandColor.surfaceSunken
        }
    }
}

/// One block: its time, who, what for; as many of them as its height has lines for.
private struct DayBlock: View {
    @Environment(\.fmt) private var fmt
    let item: CalendarItemOut
    let tone: DayTone
    let height: CGFloat

    var body: some View {
        Group {
            if height < 38 {
                HStack(spacing: 6) {
                    time(fmt.clock(item.startsAt)).layoutPriority(1)
                    who
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    time(Bidi.ltr(fmt.clock(item.startsAt) + "–" + fmt.clock(item.endsAt)))
                    who
                    if height >= 56, let what {
                        Text(verbatim: what).font(.sans(12, relativeTo: .caption)).foregroundStyle(BrandColor.inkMuted).lineLimit(1)
                    }
                }
                .padding(.top, 3)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .padding(.leading, 9)
        .padding(.trailing, 4)
        .background(tone.ground)
        .overlay(alignment: .leading) { tone.edge.frame(width: 3) }
        .clipShape(.rect(cornerRadius: Radius.sm))
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: [fmt.clock(item.startsAt) + "–" + fmt.clock(item.endsAt), name, item.service]
            .compactMap { $0 }.joined(separator: ", ")))
    }

    private var name: String { item.isTimeOff ? String(localized: "appointments.timeOff") : item.client }

    private var what: String? { item.isTimeOff ? item.title : item.service }

    private var who: some View {
        Text(verbatim: name).font(.sansBold(12, relativeTo: .caption)).foregroundStyle(BrandColor.ink).lineLimit(1)
    }

    private func time(_ text: String) -> some View {
        Text(verbatim: text).font(.system(size: 11, design: .monospaced)).foregroundStyle(BrandColor.inkMuted)
            .lineLimit(1).minimumScaleFactor(0.8)
    }
}

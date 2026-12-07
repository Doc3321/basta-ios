import EponaKit
import SwiftUI

// Stand presence on the managers' screens: the chip on the employees list and a worker's
// screen ("בדוכן", "יצא לפני 18 דק׳", "אין מיקום", "מיקום כבוי") and today's absences. Only
// whether someone is at their stand, never where they went: the absences carry a coarse
// distance word at most.

/// The chip; nothing when the business doesn't use stand presence.
struct PresenceChipView: View {
    let presence: EmployeePresenceOut?
    var now = Date()

    var body: some View {
        if let chip = PresenceChip.of(presence, now: now) {
            Label {
                text(chip)
            } icon: {
                Image(systemName: symbol(chip))
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(color(chip))
            .padding(.horizontal, Space.s2)
            .padding(.vertical, 2)
            .background(background(chip), in: .capsule)
            .accessibilityElement(children: .combine)
        }
    }

    private func text(_ chip: PresenceChip) -> Text {
        switch chip {
        case .atStand:
            return Text("presence.chip.atStand")
        case .away(let minutes):
            guard let minutes else { return Text("presence.chip.away") }
            switch AwaySpan.of(minutes: minutes) {
            case .minutes(let m): return Text("presence.chip.awayMin \(m)")
            case .hours(let h, let m): return Text("presence.chip.awayHours \(h) \(m)")
            }
        case .noLocation:
            return Text("presence.chip.noLocation")
        case .locationOff:
            return Text("presence.chip.off")
        }
    }

    private func symbol(_ chip: PresenceChip) -> String {
        switch chip {
        case .atStand: "mappin.circle.fill"
        case .away: "figure.walk"
        case .noLocation: "location"
        case .locationOff: "location.slash"
        }
    }

    private func color(_ chip: PresenceChip) -> Color {
        switch chip {
        case .atStand: BrandColor.meadow
        case .away: BrandColor.gallopInk
        case .noLocation, .locationOff: BrandColor.inkMuted
        }
    }

    private func background(_ chip: PresenceChip) -> Color {
        switch chip {
        case .atStand: BrandColor.meadowSoft
        case .away: BrandColor.gallopSoft
        case .noLocation, .locationOff: BrandColor.surfaceSunken
        }
    }
}

/// Today's times away from the stand: "10:42–11:05 · 23 דק׳", the ongoing one "מ־11:40 ·
/// עדיין מחוץ לדוכן"; a coarse distance word when the server sends a known one.
struct AbsencesTimeline: View {
    let absences: [PresenceAbsenceOut]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text("presence.absences.title").sectionTitle()
            if absences.isEmpty {
                Text("presence.absences.none").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
            } else {
                VStack(spacing: 0) {
                    ForEach(absences) { a in
                        row(a)
                        if a.id != absences.last?.id { Divider().padding(.leading, Space.s8) }
                    }
                }
                .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
                .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
            }
        }
    }

    private func row(_ a: PresenceAbsenceOut) -> some View {
        HStack(alignment: .top, spacing: Space.s3) {
            Circle()
                .fill(a.endedAt == nil ? BrandColor.gallop : BrandColor.lineStrong)
                .frame(width: 10, height: 10)
                .padding(.top, 5)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                if let end = a.endedAt {
                    Text(verbatim: Bidi.ltr("\(JerusalemTime.clock(a.startedAt))–\(JerusalemTime.clock(end))"))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                } else {
                    Text("presence.absences.ongoing \(Bidi.ltr(JerusalemTime.clock(a.startedAt)))")
                        .font(.subheadline.weight(.semibold))
                }
                if let bucket = Self.bucket(a.distanceBucket) {
                    Text(bucket).font(.caption).foregroundStyle(BrandColor.inkMuted)
                }
            }
            Spacer(minLength: Space.s2)
            if let minutes = a.minutes {
                Text("presence.absences.minutes \(minutes)")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(BrandColor.ink)
            }
        }
        .padding(Space.s3)
        .accessibilityElement(children: .combine)
    }

    /// Known distance words only; anything else stays off the screen.
    static func bucket(_ raw: String?) -> LocalizedStringResource? {
        guard let raw else { return nil }
        let key: LocalizedStringResource
        // The server's buckets: "<100", "100-300", "300-1000", ">1000" (metres).
        switch raw.lowercased() {
        case "near", "<100", "100-300": key = "presence.bucket.near"
        case "mid", "medium", "300-1000": key = "presence.bucket.mid"
        case "far", ">1000": key = "presence.bucket.far"
        default: return nil
        }
        return key
    }
}

/// "המלצה חכמה" and, for a pace suggestion, "ייגמר בעוד כ־40 דק׳".
/// "ייגמר בעוד כ־40 דק׳ (19:25)", with "צפי חלקי" for a low-confidence guess; nothing when the
/// product lasts to closing (`minutes` nil).
struct EtaLabel: View {
    @Environment(\.fmt) private var fmt
    let minutes: Int?
    var at: Date? = nil
    var confidence: EtaConfidence? = nil

    var body: some View {
        if let minutes, minutes > 0 {
            HStack(spacing: Space.s1) {
                Group {
                    switch RunsOut.of(minutes: minutes) {
                    case .minutes(let m): Text("control.pace.minutes \(m)")
                    case .hours(let h): Text("control.pace.hours \(h)")
                    }
                }
                .foregroundStyle(BrandColor.gallopInk)
                if let at {
                    Text(verbatim: "(\(fmt.clock(at)))")
                        .monospacedDigit()
                        .foregroundStyle(BrandColor.inkMuted)
                }
                if confidence == .low {
                    Text("control.eta.partial")
                        .foregroundStyle(BrandColor.inkMuted)
                        .padding(.horizontal, Space.s1)
                        .background(BrandColor.surfaceSunken, in: .capsule)
                }
            }
            .lineLimit(1)
            .accessibilityElement(children: .combine)
        } else if let minutes, minutes <= 0 {
            Text("control.eta.out").foregroundStyle(BrandColor.danger).lineLimit(1)
        }
    }
}

/// The expected revenue as a visible calculation, folded: one line per product "ורדים · 10 ×
/// ₪10 = ₪100", the totals at the bottom. Actual sales stay in their own tile.
struct ExpectedBreakdownView: View {
    @Environment(\.fmt) private var fmt
    let lines: [ExpectedLineOut]
    let unit: String

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        if !lines.isEmpty {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: Space.s1) {
                    ForEach(lines) { l in
                        HStack {
                            Text(l.name(locale: locale))
                                .foregroundStyle(BrandColor.inkMuted)
                                .lineLimit(1)
                            Spacer(minLength: Space.s2)
                            Text(verbatim: Bidi.ltr("\(l.units) × \(fmt.money(l.priceAgorot)) = \(fmt.money(l.totalAgorot))"))
                                .monospacedDigit()
                                .foregroundStyle(BrandColor.ink)
                        }
                        .font(.subheadline)
                    }
                    let sum = ExpectedBreakdown.totals(lines)
                    Divider()
                    Text("control.expectedTotal \(sum.units) \(unit) \(fmt.money(sum.totalAgorot))")
                        .font(.subheadline.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(BrandColor.ink)
                }
                .padding(.top, Space.s1)
            } label: {
                Text("control.expectedShow").font(.subheadline.weight(.semibold))
            }
            .padding(Space.s3)
            .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
            .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
        }
    }
}

/// A transfer suggestion, short: "הצעה", then what to do first ("העבר 3 גרברות ממחנה 80 ל-BIG"),
/// then one line of numbers (what's left there, when it runs out, what it adds). The server's
/// long sentence sits behind "למה?" (or is left out where the row opens a sheet that shows it).
struct TransferSuggestionSummaryView: View {
    @Environment(\.fmt) private var fmt
    let suggestion: StandTransferSuggestionOut
    /// "למה?" with the server's sentence. Off inside a tappable row (a disclosure can't sit in a button).
    var showWhy = true
    var titleFont: Font = .subheadline.weight(.semibold)
    @State private var whyOpen = false

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            Text("control.suggestion.kicker")
                .font(.caption.weight(.semibold))
                .foregroundStyle(BrandColor.inkMuted)
            title
                .font(titleFont)
                .foregroundStyle(BrandColor.ink)
                .fixedSize(horizontal: false, vertical: true)
            facts
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(BrandColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            let sentence = suggestion.sentence(locale: locale)
            if showWhy, !sentence.isEmpty {
                DisclosureGroup(isExpanded: $whyOpen) {
                    Text(verbatim: sentence)
                        .font(.footnote)
                        .foregroundStyle(BrandColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, Space.s1)
                } label: {
                    Text("control.suggestion.why")
                        .font(.footnote.weight(.semibold))
                        .frame(minHeight: 44, alignment: .leading)
                }
            }
        }
    }

    private var title: Text {
        let s = TransferSuggestionSummary(suggestion, locale: locale)
        let from = Place.name(.from, suggestion.fromName, locale: locale)
        let to = Place.name(.to, suggestion.toName, locale: locale)
        if let product = s.product {
            return Text("control.suggestion.one \(s.units) \(product) \(from) \(to)")
        }
        return Text("control.suggestion.many \(s.units) \(s.kinds) \(from) \(to)")
    }

    /// "נשארו 1 ב-BIG · ייגמר בעוד כ־40 דק׳ · עוד כ־₪180 היום": only the parts the server sent.
    private var facts: Text {
        var parts: [Text] = [Text("control.suggestion.left \(suggestion.toLeft) \(Place.name(.at, suggestion.toName, locale: locale))")]
        if let minutes = suggestion.paceMinutes { parts.append(pace(RunsOut.of(minutes: minutes))) }
        if let shekels = suggestion.extraShekels, shekels > 0 {
            parts.append(Text("earn.total \(fmt.money(shekels * 100))"))
        }
        return parts.dropFirst().reduce(parts[0]) { $0 + Text(verbatim: " · ") + $1 }
    }

    private func pace(_ r: RunsOut) -> Text {
        switch r {
        case .minutes(let m): Text("control.pace.minutes \(m)")
        case .hours(let h): Text("control.pace.hours \(h)")
        }
    }
}

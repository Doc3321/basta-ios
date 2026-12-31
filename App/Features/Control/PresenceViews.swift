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
                Circle().fill(located(chip) ? color(chip) : .clear)
                    .overlay(Circle().strokeBorder(color(chip), lineWidth: 1.5))
                    .frame(width: 8, height: 8)
            }
            .labelStyle(.titleAndIcon)
            .font(.sansSemibold(13, relativeTo: .caption))
            .foregroundStyle(color(chip))
            .padding(.horizontal, 10)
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

    /// Known to be in or out: a full dot, otherwise a hollow one.
    private func located(_ chip: PresenceChip) -> Bool {
        switch chip {
        case .atStand, .away: true
        case .noLocation, .locationOff: false
        }
    }

    private func color(_ chip: PresenceChip) -> Color {
        switch chip {
        case .atStand: BrandColor.success
        case .away: BrandColor.warning
        case .noLocation, .locationOff: BrandColor.inkMuted
        }
    }

    private func background(_ chip: PresenceChip) -> Color {
        switch chip {
        case .atStand: BrandColor.success.opacity(0.1)
        case .away: BrandColor.warning.opacity(0.1)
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
        if let minutes {
            let when = RunsOut.of(minutes: minutes)
            ViewThatFits(in: .horizontal) {
                line(when, clock: true)
                line(when, clock: false)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func line(_ when: RunsOut, clock: Bool) -> some View {
        HStack(spacing: Space.s1) {
            Group {
                if clock, when != .now, let at {
                    when.sentence + Text(verbatim: " (\(fmt.clock(at)))")
                } else {
                    when.sentence
                }
            }
            .monospacedDigit()
            .foregroundStyle(when == .now ? BrandColor.danger : BrandColor.warning)
            if when != .now, confidence == .low {
                Text("control.eta.partial")
                    .foregroundStyle(BrandColor.inkMuted)
                    .padding(.horizontal, 6)
                    .background(BrandColor.surfaceSunken, in: .capsule)
            }
        }
        .fontWeight(.semibold)
        .lineLimit(1)
    }
}

extension RunsOut {
    /// "ייגמר בעוד כ־25 דק׳" / "ייגמר בעוד כשעה" / "נגמר המלאי", in the site's words.
    var sentence: Text {
        switch self {
        case .now: Text("control.eta.out")
        case .minutes(let m): Text("home.runsOut \(String(localized: "home.when.minutes \(String(m))"))")
        case .hour: Text("home.runsOut \(String(localized: "home.when.hour"))")
        case .hours(let h):
            Text("home.runsOut \(String(localized: "home.when.hours \(NumberText.number(h, locale: .current))"))")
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

struct SmartTransferTags: View {
    let suggestion: StandTransferSuggestionOut

    var body: some View {
        HStack(spacing: Space.s2) {
            Label("control.smart", icon: "sparkles")
                .font(.caption.weight(.semibold))
                .foregroundStyle(BrandColor.meadow)
                .padding(.horizontal, Space.s2)
                .padding(.vertical, 2)
                .background(BrandColor.meadowSoft, in: .capsule)
            if let minutes = suggestion.paceMinutes {
                RunsOut.of(minutes: minutes).sentence
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(BrandColor.gallopInk)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }


}

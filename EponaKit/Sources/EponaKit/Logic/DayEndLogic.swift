import Foundation

/// End of Day presentation (the web's `components/control/day-end-logic.ts`, same rules): which
/// tone each line gets and the one-line headline. Every number and every state (`blocked`, the
/// checklist, the warnings) comes from the API; this only picks colours and words for them.
public enum DayEndLogic {
    public enum Headline: String, Sendable, Hashable {
        case closed, blocked, problem, check, clean
    }

    /// Green balanced, red short, orange over, grey not counted yet.
    public static func cashTone(_ status: String) -> Tone {
        switch status {
        case "ok": .success
        case "short": .danger
        case "over": .warning
        default: .neutral
        }
    }

    /// Receipts: verified green, waiting orange, suspicious red, not needed grey.
    public static func bucketTone(_ bucket: String) -> Tone {
        switch bucket {
        case "verified": .success
        case "pending", "review": .warning
        case "none": .neutral
        default: .danger
        }
    }

    /// Closed wins, then an open checklist line, then errors, then warnings, else clean.
    public static func headline(_ report: DayEndReportOut, closing: DayClosingOut?) -> Headline {
        if closing?.status == "closed" { return .closed }
        if report.blocked == true { return .blocked }
        if report.warnings.contains(where: { $0.severity == "error" }) { return .problem }
        return report.warnings.isEmpty ? .clean : .check
    }

    public static func headlineTone(_ h: Headline) -> Tone {
        switch h {
        case .problem, .blocked: .danger
        case .check: .warning
        case .closed, .clean: .success
        }
    }

    /// The checklist lines still open (never the info-only ones).
    public static func openChecks(_ report: DayEndReportOut) -> [DayEndCheckOut] {
        (report.checklist ?? []).filter { !$0.ok && $0.info != true }
    }

    public static func checkTone(_ c: DayEndCheckOut) -> Tone {
        if c.info == true { return .neutral }
        return c.ok ? .success : .danger
    }

    /// A past day in the history: a short till red, other issues orange, else green.
    public static func historyTone(_ c: DayClosingOut) -> Tone {
        if c.status == "reopened" { return .neutral }
        if c.discrepancyAgorot < 0 { return .danger }
        return c.discrepancies > 0 || c.unverified > 0 ? .warning : .success
    }

    /// Closing with warnings (and no open checklist line) sends `acknowledge_warnings`.
    public static func needsAcknowledge(_ report: DayEndReportOut) -> Bool { !report.warnings.isEmpty }

    /// The override reason the API accepts (3–300 characters, trimmed).
    public static func overrideValid(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.count >= 3 && t.count <= 300
    }

    /// A new idempotency key for one close attempt (the API's `client_uuid`, 8–64 characters).
    public static func newCloseKey() -> String {
        "day-" + UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "")
    }
}

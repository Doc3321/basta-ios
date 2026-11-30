import Foundation

// Shifts ("משמרות"): the screens' pure helpers, mirroring `components/shifts/shift-logic.ts`
// and the badges of `ShiftBoard.tsx` / `MyShifts.tsx`. Who may take what, overlaps and approval
// are the API's (`app/modules/shifts`); these only lay out the week and pick words and tones.

public enum ShiftTone: Sendable, Hashable { case neutral, success, warning, danger, info }

/// One day of the schedule, in day order.
public struct ShiftDay: Sendable, Hashable, Identifiable {
    public let day: LocalDate
    public let shifts: [StaffShiftOut]
    public var id: LocalDate { day }
}

public enum ShiftLogic {
    // MARK: times and days

    /// 480 → "08:00", 1440 → "24:00" (the end of the day).
    public static func hhmm(_ minute: Int) -> String {
        let m = max(0, min(1440, minute))
        return String(format: "%02d:%02d", m / 60, m % 60)
    }

    /// "08:00–14:00", isolated so the start stays first in Hebrew.
    public static func span(_ start: Int, _ end: Int) -> String {
        Bidi.ltr(hhmm(start) + "–" + hhmm(end))
    }

    /// "08:30" → 510; nil when it isn't a time. "24:00" is the end of the day.
    public static func minuteOf(_ text: String) -> Int? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, (1...2).contains(parts[0].count), parts[1].count == 2,
              let h = Int(parts[0]), let m = Int(parts[1]), m <= 59, h <= 24, !(h == 24 && m > 0)
        else { return nil }
        return h * 60 + m
    }

    /// Hours of a shift, one decimal: 480–840 → 6.
    public static func hours(_ start: Int, _ end: Int) -> Double {
        (Double(end - start) / 60 * 10).rounded() / 10
    }

    /// The Sunday that starts the week of `day`.
    public static func weekStart(_ day: LocalDate) -> LocalDate {
        JerusalemTime.week(containing: day).lowerBound
    }

    /// A new shift's day: the shown week's Sunday, or today once that Sunday has passed.
    public static func defaultDay(weekStart: LocalDate, today: LocalDate) -> LocalDate {
        weekStart < today ? today : weekStart
    }

    /// Start before end (the API checks the same, and at most 16 hours).
    public static func isValid(start: Int?, end: Int?) -> Bool {
        guard let start, let end else { return false }
        return (0...1439).contains(start) && (1...1440).contains(end) && end > start
    }

    /// The time picker's value for a minute: the Jerusalem clock on a fixed winter day, so a
    /// daylight-saving change never moves it.
    public static func pickerDate(minute: Int) -> Date {
        let m = max(0, min(1440, minute)) % 1440
        return JerusalemTime.start(of: pickerDay).addingTimeInterval(TimeInterval(m * 60))
    }

    /// The minute after midnight a picked time shows on the Jerusalem clock.
    public static func minute(of date: Date) -> Int {
        let c = JerusalemTime.calendar.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    /// An end picked at 00:00 means the end of the day (1440).
    public static func endMinute(picked: Int) -> Int { picked == 0 ? 1440 : picked }

    static let pickerDay = LocalDate(year: 2026, month: 1, day: 15)

    // MARK: the week

    /// Shifts still on the schedule (cancelled ones stay in the history only).
    public static func live(_ shifts: [StaffShiftOut]) -> [StaffShiftOut] {
        shifts.filter { $0.status == .scheduled }
    }

    /// Shifts grouped by day, in day order (each day keeps the API's order: start time).
    public static func byDay(_ shifts: [StaffShiftOut]) -> [ShiftDay] {
        var order: [LocalDate] = []
        var map: [LocalDate: [StaffShiftOut]] = [:]
        for s in shifts {
            if map[s.day] == nil { order.append(s.day) }
            map[s.day, default: []].append(s)
        }
        return order.sorted().map { ShiftDay(day: $0, shifts: map[$0] ?? []) }
    }

    /// The workers a manager can plan at a stand: those of that stand, and those without one.
    public static func workers(_ all: [ShiftWorkerOut], at branch: UUID?) -> [ShiftWorkerOut] {
        guard let branch else { return all }
        return all.filter { $0.branchIds.isEmpty || $0.branchIds.contains(branch) }
    }

    // MARK: the managers' badges

    public enum BoardStatus: Sendable, Hashable {
        /// A colleague asked to take it (their name), waiting for a manager.
        case claimed(String)
        /// Its worker put it on the market.
        case offered
        /// An open shift on the market.
        case open
        case confirmed
        /// Waiting for the worker to confirm.
        case waiting
    }

    public static func boardStatus(_ shift: StaffShiftOut) -> BoardStatus {
        if let sw = shift.swap, sw.status == .claimed { return .claimed(sw.toWorkerName ?? "") }
        if let sw = shift.swap, sw.status == .open { return shift.workerId == nil ? .open : .offered }
        if shift.confirmedAt != nil { return .confirmed }
        return .waiting
    }

    public static func tone(_ status: BoardStatus) -> ShiftTone {
        switch status {
        case .claimed: .warning
        case .offered, .open: .info
        case .confirmed: .success
        case .waiting: .neutral
        }
    }

    // MARK: the employee

    public enum MineStatus: Sendable, Hashable {
        /// A colleague asked to take it (their name), waiting for a manager.
        case claimed(String)
        case onMarket
        case confirmed
        case toConfirm
    }

    public static func mineStatus(_ shift: StaffShiftOut) -> MineStatus {
        if let sw = shift.swap {
            return sw.status == .claimed ? .claimed(sw.toWorkerName ?? "") : .onMarket
        }
        return shift.confirmedAt != nil ? .confirmed : .toConfirm
    }

    public static func tone(_ status: MineStatus) -> ShiftTone {
        switch status {
        case .claimed, .toConfirm: .warning
        case .onMarket: .info
        case .confirmed: .success
        }
    }

    /// "אישור משמרת": not yet confirmed and not on the market.
    public static func canConfirm(_ shift: StaffShiftOut) -> Bool {
        shift.confirmedAt == nil && shift.swap == nil
    }

    /// "ביטול המסירה": my hand-over is still live.
    public static func canWithdraw(_ shift: StaffShiftOut) -> Bool {
        shift.swap?.status == .open || shift.swap?.status == .claimed
    }

    /// "מסירה לשוק": not on the market yet.
    public static func canOffer(_ shift: StaffShiftOut) -> Bool { shift.swap == nil }

    /// "ההחלפות שלי": hand-overs someone took that are no longer open (waiting, approved,
    /// declined, cancelled).
    public static func decidedSwaps(_ swaps: [ShiftSwapOut]) -> [ShiftSwapOut] {
        swaps.filter { ($0.toWorkerName ?? "").isEmpty == false && $0.status != .open }
    }

    public static func tone(_ status: ShiftSwapStatus) -> ShiftTone {
        switch status {
        case .approved: .success
        case .rejected: .danger
        default: .warning
        }
    }
}

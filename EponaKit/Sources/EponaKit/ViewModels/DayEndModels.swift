import Foundation
import Observation

/// סגירת יום (the web's `DayEnd.tsx`): one day's report (today by default), day by day back
/// through the past, the closing checklist and the final close with a manager's override when a
/// line is open (`GET /v1/stall-ops/day-end`, `POST .../day-end/close`, `POST .../{id}/reopen`).
/// The close keeps one idempotency key per attempt, so a retry after a dropped connection lands on
/// the same close instead of a second one; it's never queued offline (the manager must see it
/// happen).
@MainActor
@Observable
public final class DayEndModel {
    public private(set) var day: LocalDate
    public private(set) var data: DayEndOut?
    public private(set) var loading = false
    public private(set) var busy = false
    public var problem: APIError?
    /// The close's own error, shown in its sheet.
    public var closeProblem: APIError?
    public var note = ""
    public var overrideReason = ""
    /// "היום נסגר ונשמר בהיסטוריה" / "היום נפתח מחדש", shown once.
    public var notice: Notice?

    public enum Notice: Sendable, Hashable { case closed, reopened }

    private let api: APIClient
    private let now: @Sendable () -> Date
    private var closeKey = DayEndLogic.newCloseKey()

    public init(api: APIClient, day: LocalDate? = nil, now: @escaping @Sendable () -> Date = { Date() }) {
        self.api = api
        self.now = now
        self.day = day ?? JerusalemTime.today(now: now())
    }

    public var today: LocalDate { JerusalemTime.today(now: now()) }
    public var isToday: Bool { day == today }
    public var canGoForward: Bool { day < today }

    public var headline: DayEndLogic.Headline? {
        guard let d = data else { return nil }
        return DayEndLogic.headline(d.report, closing: d.closing)
    }

    public func previousDay() async {
        day = JerusalemTime.adding(days: -1, to: day)
        data = nil
        await load()
    }

    public func nextDay() async {
        guard canGoForward else { return }
        day = JerusalemTime.adding(days: 1, to: day)
        data = nil
        await load()
    }

    public func load() async {
        loading = data == nil
        defer { loading = false }
        do {
            data = try await api.send(API.getDayEnd(day: day))
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    /// "סגור יום" (or the manager's "סגירה בכל זאת" when a checklist line is open).
    @discardableResult
    public func close() async -> Bool {
        guard let report = data?.report else { return false }
        let blocked = report.blocked == true
        if blocked && !DayEndLogic.overrideValid(overrideReason) { return false }
        busy = true
        defer { busy = false }
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            _ = try await api.send(API.closeDayEnd(DayCloseIn(
                acknowledgeWarnings: DayEndLogic.needsAcknowledge(report),
                clientUuid: closeKey,
                day: report.day,
                note: trimmedNote.isEmpty ? nil : trimmedNote,
                overrideReason: blocked ? overrideReason.trimmingCharacters(in: .whitespacesAndNewlines) : nil
            )))
            closeProblem = nil
            closeKey = DayEndLogic.newCloseKey()
            note = ""
            overrideReason = ""
            notice = .closed
            await load()
            return true
        } catch {
            // A dropped connection keeps the key: trying again returns the same close.
            closeProblem = APIError.from(error)
            return false
        }
    }

    @discardableResult
    public func reopen(reason: String) async -> Bool {
        guard let closing = data?.closing else { return false }
        busy = true
        defer { busy = false }
        do {
            _ = try await api.send(API.reopenDayEnd(closing.id, DayReopenIn(reason: reason.trimmingCharacters(in: .whitespacesAndNewlines))))
            closeProblem = nil
            notice = .reopened
            await load()
            return true
        } catch {
            closeProblem = APIError.from(error)
            return false
        }
    }
}

/// היסטוריית סגירות: every closed day, newest first.
@MainActor
@Observable
public final class DayEndHistoryModel {
    public private(set) var rows: [DayClosingOut]?
    public var problem: APIError?
    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        do {
            rows = try await api.send(API.listDayEndHistory())
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }
}

/// One closed day's full report, as frozen at the close; managers can reopen it from here.
@MainActor
@Observable
public final class DayEndClosingModel {
    public let closingID: UUID
    public private(set) var detail: DayClosingDetailOut?
    public private(set) var busy = false
    public var problem: APIError?
    private let api: APIClient

    public init(api: APIClient, closingID: UUID) {
        self.api = api
        self.closingID = closingID
    }

    public func load() async {
        do {
            detail = try await api.send(API.getDayEndClosing(closingID))
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    @discardableResult
    public func reopen(reason: String) async -> Bool {
        busy = true
        defer { busy = false }
        do {
            _ = try await api.send(API.reopenDayEnd(closingID, DayReopenIn(reason: reason.trimmingCharacters(in: .whitespacesAndNewlines))))
            await load()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}

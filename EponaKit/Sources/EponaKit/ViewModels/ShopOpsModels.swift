import Foundation
import Observation

// The shop's back-room screens (the web's `components/shop/Lists.tsx`, `Workers.tsx` and
// `stall/office/TemplatesCard.tsx`): every number is the API's; the app only picks the day or
// the period and words it.

/// The period picker of the web's shop reports (`ShopReports.tsx::periodRange`): today, the last
/// 7 days, the last 30 days, or chosen dates. Ends today in Asia/Jerusalem.
public enum ShopPeriod: String, CaseIterable, Sendable, Hashable {
    case day, week, month, custom

    public static func range(_ period: ShopPeriod, today: LocalDate, custom: (LocalDate, LocalDate)) -> (start: LocalDate, end: LocalDate) {
        switch period {
        case .custom: return (min(custom.0, custom.1), max(custom.0, custom.1))
        case .day: return (today, today)
        case .week: return (JerusalemTime.adding(days: -6, to: today), today)
        case .month: return (JerusalemTime.adding(days: -29, to: today), today)
        }
    }
}

public enum ShopOpsLogic {
    /// "09:00–11:00" (left-to-right isolated), or nil without a window.
    public static func window(start: Int?, end: Int?) -> String? {
        guard let start, let end else { return nil }
        return JerusalemTime.timeRange(startMinutes: start, endMinutes: end)
    }

    /// The run as plain text for the share sheet (the web's "שיתוף"): one block per order.
    public static func shareText(_ rows: [ShopDeliveryOut], cardLabel: String) -> String {
        rows.map { r in
            var lines = ["#\(r.number) \(window(start: r.windowStart, end: r.windowEnd) ?? "")".trimmingCharacters(in: .whitespaces)]
            lines.append([r.toName, PhoneText.format(r.toPhone)].filter { !$0.isEmpty }.joined(separator: " "))
            if !r.fullAddress.isEmpty { lines.append(r.fullAddress) }
            lines.append(r.items)
            if let card = r.cardMessage, !card.isEmpty { lines.append("\(cardLabel): \(card)") }
            return lines.joined(separator: "\n")
        }
        .joined(separator: "\n\n")
    }

    /// A fix needs an end time after the start and a reason (the API's `PosShiftFixIn`).
    public static func canFix(_ shift: PosShiftOut, closedAt: Date, note: String) -> Bool {
        closedAt > shift.openedAt && !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Cash counted shows as a tone: exact, short (danger) or over (warning).
    public static func differenceTone(_ agorot: Int?) -> Tone? {
        guard let agorot else { return nil }
        return agorot == 0 ? .success : (agorot < 0 ? .danger : .warning)
    }
}

/// "רשימת הכנה": how many of each product + options to prepare for a day, per slot and in total.
@MainActor
@Observable
public final class ProductionModel {
    public var day: LocalDate
    public var branch: UUID?
    public private(set) var production: ProductionOut?
    public private(set) var branches: [BranchOut] = []
    public private(set) var loading = false
    public var problem: APIError?

    private let api: APIClient
    private let locale: String

    /// Tomorrow by default, like the web (orders are prepared the day before).
    public init(api: APIClient, locale: String, now: Date = Date()) {
        self.api = api
        self.locale = locale
        day = JerusalemTime.adding(days: 1, to: JerusalemTime.today(now: now))
    }

    public var stands: [BranchOut] { branches.filter { ($0.active ?? true) && $0.archivedAt == nil } }
    public var queryKey: String { "\(day)|\(branch?.uuidString ?? "all")" }

    public func step(_ days: Int) { day = JerusalemTime.adding(days: days, to: day) }

    public func load() async {
        loading = true
        defer { loading = false }
        let asked = (day, branch)
        do {
            let out = try await api.send(API.getShopProduction(day: day, locale: locale, branch: branch))
            guard asked == (day, branch) else { return }
            production = out
            problem = nil
        } catch {
            guard asked == (day, branch) else { return }
            problem = APIError.from(error)
        }
    }

    public func loadBranches() async {
        if branches.isEmpty, let list = try? await api.send(API.listShopBranches()) { branches = list }
    }
}

/// "משלוחים": the day's delivery run by time window, optionally one courier's.
@MainActor
@Observable
public final class DeliveriesModel {
    public var day: LocalDate
    public var courier: UUID?
    public private(set) var rows: [ShopDeliveryOut] = []
    public private(set) var workers: [ShopWorkerOut] = []
    public private(set) var loaded = false
    public var problem: APIError?

    private let api: APIClient
    private let locale: String

    public init(api: APIClient, locale: String, now: Date = Date()) {
        self.api = api
        self.locale = locale
        day = JerusalemTime.adding(days: 1, to: JerusalemTime.today(now: now))
    }

    public var queryKey: String { "\(day)|\(courier?.uuidString ?? "all")" }
    public var couriers: [ShopWorkerOut] { workers.filter(\.active) }

    public func step(_ days: Int) { day = JerusalemTime.adding(days: days, to: day) }

    public func load() async {
        let asked = (day, courier)
        do {
            let out = try await api.send(API.getShopDeliveries(day: day, locale: locale, worker: courier))
            guard asked == (day, courier) else { return }
            rows = out
            problem = nil
        } catch {
            guard asked == (day, courier) else { return }
            problem = APIError.from(error)
        }
        loaded = true
    }

    public func loadWorkers() async {
        if workers.isEmpty, let list = try? await api.send(API.listShopWorkers()) { workers = list }
    }
}

/// "משמרות": who is on shift now, the period's shifts, and fixing a forgotten clock-out.
@MainActor
@Observable
public final class ShopShiftsModel {
    public var period: ShopPeriod = .week
    public var customStart: LocalDate
    public var customEnd: LocalDate
    public private(set) var shifts: [PosShiftOut]?
    public private(set) var onShift: [PosShiftOut] = []
    public private(set) var saving = false
    public var problem: APIError?
    public var fixProblem: APIError?

    private let api: APIClient
    private let now: @Sendable () -> Date

    public init(api: APIClient, now: @escaping @Sendable () -> Date = { Date() }) {
        self.api = api
        self.now = now
        let today = JerusalemTime.today(now: now())
        customStart = today
        customEnd = today
    }

    public var range: (start: LocalDate, end: LocalDate) {
        ShopPeriod.range(period, today: JerusalemTime.today(now: now()), custom: (customStart, customEnd))
    }

    public var queryKey: String { let r = range; return "\(r.start)|\(r.end)" }

    public func load() async {
        let r = range
        do {
            async let list = api.send(API.listShopShifts(start: r.start, end: r.end))
            async let live = api.send(API.listShiftsNow())
            shifts = try await list
            onShift = (try? await live) ?? []
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    /// Sends the fix; on success the shift is replaced in the list (and leaves "now" when closed).
    @discardableResult
    public func fix(_ shift: PosShiftOut, closedAt: Date, countedAgorot: Int?, note: String) async -> Bool {
        guard !saving else { return false }
        guard ShopOpsLogic.canFix(shift, closedAt: closedAt, note: note) else { return false }
        saving = true
        defer { saving = false }
        let body = PosShiftFixIn(closedAt: closedAt, note: String(note.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300)),
                                 countedCashAgorot: countedAgorot)
        do {
            let out = try await api.send(API.fixShopShift(shift.id, body))
            shifts = shifts?.map { $0.id == out.id ? out : $0 }
            onShift.removeAll { $0.id == out.id && out.closedAt != nil }
            fixProblem = nil
            return true
        } catch {
            fixProblem = APIError.from(error)
            return false
        }
    }
}

/// "טבלת מכירות" (owners) and the workers to open a report for.
@MainActor
@Observable
public final class WorkerBoardModel {
    public var period: ShopPeriod = .week
    public var customStart: LocalDate
    public var customEnd: LocalDate
    public private(set) var board: WorkerLeaderboardOut?
    public private(set) var workers: [ShopWorkerOut] = []
    public var problem: APIError?

    private let api: APIClient
    private let now: @Sendable () -> Date
    /// The leaderboard is the owner's only (the API's rule); others get the workers list.
    public let showBoard: Bool

    public init(api: APIClient, showBoard: Bool, now: @escaping @Sendable () -> Date = { Date() }) {
        self.api = api
        self.showBoard = showBoard
        self.now = now
        let today = JerusalemTime.today(now: now())
        customStart = today
        customEnd = today
    }

    public var range: (start: LocalDate, end: LocalDate) {
        ShopPeriod.range(period, today: JerusalemTime.today(now: now()), custom: (customStart, customEnd))
    }

    public var queryKey: String { let r = range; return "\(r.start)|\(r.end)" }

    /// Reads the workers again after one was added or edited (WP5's details form).
    public func reloadWorkers() async {
        if let list = try? await api.send(API.listShopWorkers()) {
            workers = list.filter { $0.archived != true }
        }
    }

    public func load() async {
        if workers.isEmpty, let list = try? await api.send(API.listShopWorkers()) {
            workers = list.filter { $0.archived != true }
        }
        guard showBoard else { return }
        let r = range
        let asked = (range.start, range.end)
        do {
            let out = try await api.send(API.getWorkerLeaderboard(start: r.start, end: r.end))
            guard asked == (range.start, range.end) else { return }
            board = out
            problem = nil
        } catch {
            guard asked == (range.start, range.end) else { return }
            problem = APIError.from(error)
        }
    }
}

/// One worker's period: sales, average, per hour, cash differences, voids, tips, estimates (not
/// payroll), by day, by product and their shifts.
@MainActor
@Observable
public final class WorkerReportModel {
    public let workerID: UUID
    public var period: ShopPeriod = .week
    public var customStart: LocalDate
    public var customEnd: LocalDate
    public private(set) var detail: WorkerDetailOut?
    public var problem: APIError?

    private let api: APIClient
    private let now: @Sendable () -> Date

    public init(api: APIClient, workerID: UUID, now: @escaping @Sendable () -> Date = { Date() }) {
        self.api = api
        self.workerID = workerID
        self.now = now
        let today = JerusalemTime.today(now: now())
        customStart = today
        customEnd = today
    }

    public var range: (start: LocalDate, end: LocalDate) {
        ShopPeriod.range(period, today: JerusalemTime.today(now: now()), custom: (customStart, customEnd))
    }

    public var queryKey: String { let r = range; return "\(r.start)|\(r.end)" }

    public func load() async {
        let r = range
        let asked = (range.start, range.end)
        do {
            let out = try await api.send(API.getWorkerReport(worker: workerID, start: r.start, end: r.end))
            guard asked == (range.start, range.end) else { return }
            detail = out
            problem = nil
        } catch {
            guard asked == (range.start, range.end) else { return }
            problem = APIError.from(error)
        }
    }
}

/// "מוצרים מוכנים": one tap adds a template to the shop, never with a price.
@MainActor
@Observable
public final class ShopTemplatesModel {
    public private(set) var templates: [ShopTemplateOut]?
    public private(set) var installing: String?
    /// The shop isn't on yet (409 `shop-unavailable`): nothing can be added until it is.
    public private(set) var unavailable = false
    /// The last template added (for the confirmation).
    public private(set) var added: ShopTemplateOut?
    public var problem: APIError?

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    /// This business type's own first, then the rest (the API's order within each).
    public var ordered: [ShopTemplateOut] {
        let list = templates ?? []
        return list.filter(\.recommended) + list.filter { !$0.recommended }
    }

    public func load() async {
        do {
            templates = try await api.send(API.listShopTemplates())
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    @discardableResult
    public func install(_ template: ShopTemplateOut) async -> Bool {
        guard installing == nil, !unavailable else { return false }
        installing = template.key
        defer { installing = nil }
        do {
            _ = try await api.send(API.installShopTemplate(key: template.key))
            added = template
            problem = nil
            return true
        } catch {
            let failure = APIError.from(error)
            if failure.problem?.type == "urn:epona:problem:shop-unavailable" {
                unavailable = true
            } else {
                problem = failure
            }
            return false
        }
    }
}

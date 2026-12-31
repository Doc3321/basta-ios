import Foundation
import Observation

/// "כמה סה״כ הנחות"'s periods, in Israel's calendar (mirrors the web's
/// `components/control/discounts-logic.ts`).
public enum DiscountPeriod: String, CaseIterable, Sendable, Hashable {
    case today, yesterday, week, month, custom
}

public enum DiscountsLogic {
    /// The longest period the API covers (days, inclusive).
    public static let maxRangeDays = 366

    /// The first and last day (inclusive) of a preset period ending today ("החודש" = since the
    /// 1st). `custom` keeps the given days.
    public static func range(
        _ period: DiscountPeriod, today: LocalDate, custom: (from: LocalDate, to: LocalDate)? = nil
    ) -> (from: LocalDate, to: LocalDate) {
        switch period {
        case .today: return (today, today)
        case .yesterday:
            let y = JerusalemTime.adding(days: -1, to: today)
            return (y, y)
        case .week: return (JerusalemTime.adding(days: -6, to: today), today)
        case .month: return (LocalDate(year: today.year, month: today.month, day: 1), today)
        case .custom: return custom ?? (today, today)
        }
    }

    /// Days from `from` to `to`, inclusive (0 when backwards).
    public static func days(from: LocalDate, to: LocalDate) -> Int {
        guard from <= to else { return 0 }
        let a = JerusalemTime.start(of: from), b = JerusalemTime.start(of: to)
        return Int((b.timeIntervalSince(a) / 86_400).rounded()) + 1
    }

    /// A period the API accepts: in order, up to a year.
    public static func valid(from: LocalDate, to: LocalDate) -> Bool {
        (1...maxRangeDays).contains(days(from: from, to: to))
    }

    /// A bar's share of the largest row, 0…1 (at least a sliver when non-zero).
    public static func bar(_ amount: Int, largest: Int) -> Double {
        guard amount > 0, largest > 0 else { return 0 }
        return max(0.02, Double(amount) / Double(largest))
    }
}

/// "כמה סה״כ הנחות" (`GET /v1/stall-ops/discounts/summary`, the web's `DiscountsReport.tsx`):
/// the period's discounts and where they went. Every number is the API's.
@MainActor
@Observable
public final class DiscountsModel {
    public var period: DiscountPeriod = .today
    public var customFrom: LocalDate
    public var customTo: LocalDate
    /// nil: every stand the person sees.
    public var branch: UUID?
    public private(set) var summary: DiscountsSummaryOut?
    public private(set) var branches: [BranchOut] = []
    public private(set) var loading = false
    public var problem: APIError?

    private let api: APIClient
    private let now: @Sendable () -> Date

    public init(api: APIClient, now: @escaping @Sendable () -> Date = { Date() }) {
        self.api = api
        self.now = now
        let today = JerusalemTime.today(now: now())
        customFrom = today
        customTo = today
    }

    public var range: (from: LocalDate, to: LocalDate) {
        DiscountsLogic.range(period, today: JerusalemTime.today(now: now()), custom: (customFrom, customTo))
    }

    public var rangeValid: Bool { DiscountsLogic.valid(from: range.from, to: range.to) }

    /// Changes whenever the screen should ask again.
    public var queryKey: String {
        let r = range
        return "\(r.from)/\(r.to)/\(branch?.uuidString ?? "")"
    }

    /// Active stands, not archived; the picker shows only when there is more than one.
    public var stands: [BranchOut] {
        branches.filter { ($0.active ?? true) && $0.archivedAt == nil }
    }

    public func load() async {
        guard rangeValid else { return }
        loading = summary == nil
        defer { loading = false }
        let r = range
        let asked = (range.from, range.to, branch)
        do {
            let out = try await api.send(API.getDiscountsSummary(from: r.from, to: r.to, branch: branch))
            guard asked == (range.from, range.to, branch) else { return }
            summary = out
            problem = nil
        } catch {
            guard asked == (range.from, range.to, branch) else { return }
            problem = APIError.from(error)
        }
    }

    public func loadBranches() async {
        if branches.isEmpty, let list = try? await api.send(API.listShopBranches()) { branches = list }
    }
}

import Foundation
import Observation

/// "Ask your business": a question in, an answer (template or AI, charged in AI credits on the
/// server) with an optional chart.
@MainActor
@Observable
public final class AskModel {
    public private(set) var history: [AskOut] = []
    public private(set) var asking = false
    public var draft = ""
    public var problem: APIError?
    private let api: APIClient
    private let locale: @MainActor () -> AppLocale

    public init(api: APIClient, locale: @escaping @MainActor () -> AppLocale) {
        self.api = api
        self.locale = locale
    }

    /// Starter questions shown before the first one (keys into the string catalog).
    public static let suggestions = ["ask.suggest.today", "ask.suggest.best", "ask.suggest.friday", "ask.suggest.slow"]

    public func load() async {
        do {
            history = try await api.send(API.listBusinessAsks())
        } catch {
            problem = APIError.from(error)
        }
    }

    public var canAsk: Bool {
        let q = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        return !asking && (2...500).contains(q.count)
    }

    /// Sends `draft` (or `text`). The newest answer goes first.
    @discardableResult
    public func ask(_ text: String? = nil) async -> AskOut? {
        let question = (text ?? draft).trimmingCharacters(in: .whitespacesAndNewlines)
        guard (2...500).contains(question.count), !asking else { return nil }
        asking = true
        problem = nil
        defer { asking = false }
        do {
            let answer = try await api.send(API.askBusiness(AskIn(question: question, locale: locale().rawValue)))
            history.insert(answer, at: 0)
            draft = ""
            return answer
        } catch {
            problem = APIError.from(error)
            return nil
        }
    }

    /// 402 `credits-exhausted`: the screen offers the credits page on the web.
    public var outOfCredits: Bool { problem?.problem?.key == "credits-exhausted" }
}

/// Tomorrow's forecast per product and the supplier order sheet built from it.
@MainActor
@Observable
public final class ForecastModel {
    public private(set) var forecast: ForecastOut?
    public private(set) var plan: PurchasePlanOut?
    /// Next week's order (independent of the chosen day).
    public private(set) var order: OrderRecommendationOut?
    public var day: LocalDate
    public var problem: APIError?
    private let api: APIClient
    private let locale: @MainActor () -> AppLocale

    public init(api: APIClient, locale: @escaping @MainActor () -> AppLocale, now: Date = Date()) {
        self.api = api
        self.locale = locale
        day = JerusalemTime.adding(days: 1, to: JerusalemTime.today(now: now))
    }

    public func load() async {
        let forecastCall = API.getForecast(day: day)
        let planCall = API.getPurchasePlan(day: day, days: 1, locale: locale().rawValue)
        let orderCall = API.getOrderRecommendation(locale: locale().rawValue)
        let api = self.api
        async let f = api.send(forecastCall)
        async let p = api.send(planCall)
        async let o = api.send(orderCall)
        do {
            forecast = try await f
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
        plan = try? await p
        order = try? await o
    }

    /// The order lines worth showing: something to order or a change, most first (the API's
    /// numbers, only reordered).
    public var orderLines: [OrderProductOut] {
        (order?.products ?? [])
            .filter { $0.recommended > 0 || ($0.delta ?? 0) != 0 }
            .sorted { ($0.recommended, abs($0.delta ?? 0)) > ($1.recommended, abs($1.delta ?? 0)) }
    }

    /// The text the share sheet sends: every supplier's sheet, as the API wrote it.
    public var shareText: String {
        (plan?.suppliers ?? []).map(\.shareText).joined(separator: "\n\n")
    }
}

/// The evening briefing (owners: `settings:manage`).
@MainActor
@Observable
public final class BriefingModel {
    public private(set) var briefings: [BriefingOut] = []
    public private(set) var sending = false
    public var problem: APIError?
    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public var latest: BriefingOut? { briefings.max { $0.createdAt < $1.createdAt } }

    public func load() async {
        do {
            briefings = try await api.send(API.listBriefings())
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    public func sendNow() async {
        sending = true
        defer { sending = false }
        do {
            let b = try await api.send(API.sendBriefingNow())
            briefings.removeAll { $0.id == b.id }
            briefings.insert(b, at: 0)
        } catch {
            problem = APIError.from(error)
        }
    }
}

/// Reports for a period, with Swift Charts on screen.
@MainActor
@Observable
public final class ReportsModel {
    public enum Period: Int, CaseIterable, Sendable { case week = 7, month = 28, quarter = 90 }

    public var period: Period = .week
    public private(set) var report: ShopReportOut?
    public var problem: APIError?
    private let api: APIClient
    private let now: @Sendable () -> Date

    public init(api: APIClient, now: @escaping @Sendable () -> Date = { Date() }) {
        self.api = api
        self.now = now
    }

    public var range: (start: LocalDate, end: LocalDate) {
        let end = JerusalemTime.today(now: now())
        return (JerusalemTime.adding(days: -(period.rawValue - 1), to: end), end)
    }

    public func load() async {
        let r = range
        let asked = (range.start, range.end)
        do {
            let out = try await api.send(API.getShopReport(start: r.start, end: r.end))
            guard asked == (range.start, range.end) else { return }
            report = out
            problem = nil
        } catch {
            guard asked == (range.start, range.end) else { return }
            problem = APIError.from(error)
        }
    }
}

import Foundation
import Observation

/// "דיווחי מלאי" (the web's `/ops/stock-reports`, `supply:manage`): the employees' waste,
/// returns and short deliveries by status, each approved ("להוריד מהמלאי") or rejected with an
/// optional note. Nothing here moves stock by itself: the API applies the approved quantity.
@MainActor
@Observable
public final class StockReportsModel {
    public var status: StallReviewStatus = .pending
    public private(set) var reports: [StockReportOut]?
    /// Reports waiting for a decision (the Stock tab's and More's badge).
    public private(set) var pendingCount = 0
    public var problem: APIError?
    /// Per report: the note typed, a decision in flight, the decision's problem.
    public var notes: [UUID: String] = [:]
    public private(set) var deciding: UUID?
    public private(set) var rowProblems: [UUID: APIError] = [:]
    /// The last decision, for a short banner ("אושר. המלאי עודכן").
    public var decided: Bool?

    private let api: APIClient

    public init(api: APIClient) {
        self.api = api
    }

    public func load() async {
        let asked = status
        do {
            let list = try await api.send(API.listStockReports(status: status))
            guard asked == status else { return }
            reports = list
            if status == .pending { pendingCount = list.count }
            problem = nil
        } catch {
            guard asked == status else { return }
            problem = APIError.from(error)
        }
    }

    /// Only the badge (no list change).
    public func loadPendingCount() async {
        if let list = try? await api.send(API.listStockReports(status: .pending)) { pendingCount = list.count }
    }

    @discardableResult
    public func decide(_ report: StockReportOut, approve: Bool) async -> Bool {
        guard deciding == nil else { return false }
        deciding = report.id
        defer { deciding = nil }
        let note = (notes[report.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            _ = try await api.send(API.decideStockReport(report.id, StockReportDecisionIn(
                approve: approve, note: note.isEmpty ? nil : String(note.prefix(300)))))
            rowProblems[report.id] = nil
            notes[report.id] = nil
            decided = approve
            await load()
            if status != .pending { await loadPendingCount() }
            return true
        } catch {
            let problem = APIError.from(error)
            rowProblems[report.id] = problem
            // Decided elsewhere meanwhile: the list shows where it stands now.
            if problem.problem?.key == "stock-report-decided" { await load() }
            return false
        }
    }
}

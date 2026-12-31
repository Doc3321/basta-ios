import Foundation
import Observation

/// Chain control center: today across the stands, refreshed every 30 seconds while visible
/// (the web's `/chain` polls at the same rate).
@MainActor
@Observable
public final class ChainTodayModel {
    public enum Sort: String, CaseIterable, Sendable { case sales, change, name, alerts }

    public private(set) var today: TodayOut?
    public private(set) var loading = false
    public var problem: APIError?
    public var sort: Sort = .sales

    private let api: APIClient
    public init(api: APIClient) { self.api = api }

    public func load() async {
        loading = today == nil
        defer { loading = false }
        do {
            today = try await api.send(API.getChainToday())
            problem = nil
        } catch {
            // Keep the last numbers on screen; the banner says they're stale.
            problem = APIError.from(error)
        }
    }

    /// Runs until the task is cancelled (`.task` on the screen cancels it when it disappears).
    public func live(every interval: Duration = .seconds(30)) async {
        while !Task.isCancelled {
            await load()
            try? await Task.sleep(for: interval)
        }
    }

    public var branches: [BranchTodayOut] {
        let all = today?.branches ?? []
        switch sort {
        case .sales: return all.sorted { $0.salesAgorot > $1.salesAgorot }
        case .name: return all.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .alerts: return all.sorted { ($0.alerts, $0.salesAgorot) > ($1.alerts, $1.salesAgorot) }
        case .change:
            func ratio(_ b: BranchTodayOut) -> Double {
                b.lastWeekAgorot > 0 ? Double(b.salesAgorot) / Double(b.lastWeekAgorot) : 1
            }
            return all.sorted { ratio($0) > ratio($1) }
        }
    }

    /// Stands with a point on the map.
    public var mapped: [BranchTodayOut] {
        (today?.branches ?? []).filter { $0.lat != nil && $0.lng != nil }
    }

    public var openAlerts: [AlertOut] { (today?.alerts ?? []).filter { !$0.resolved } }

    public func markRead(_ alert: AlertOut) async {
        update(alert.id) { $0.read = true }
        do { _ = try await api.send(API.readChainAlert(alert.id)) } catch { problem = APIError.from(error) }
    }

    public func resolve(_ alert: AlertOut) async {
        let before = today
        update(alert.id) {
            $0.read = true
            $0.resolved = true
        }
        do {
            _ = try await api.send(API.resolveChainAlert(alert.id))
        } catch {
            today = before
            problem = APIError.from(error)
        }
    }

    private func update(_ id: UUID, _ change: (inout AlertOut) -> Void) {
        guard var t = today, let i = t.alerts.firstIndex(where: { $0.id == id }) else { return }
        change(&t.alerts[i])
        today = t
    }
}

/// One stand: live today, rank, hourly, workers, shifts and its alerts.
@MainActor
@Observable
public final class StandDetailModel {
    public let branchID: UUID
    public private(set) var detail: BranchDetailOut?
    public var problem: APIError?
    private let api: APIClient

    public init(api: APIClient, branchID: UUID) {
        self.api = api
        self.branchID = branchID
    }

    public func load() async {
        do {
            detail = try await api.send(API.getChainBranch(branchID))
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }
}

/// Every alert, with read / handled / mark all.
@MainActor
@Observable
public final class AlertsModel {
    public private(set) var alerts: [AlertOut] = []
    public private(set) var unread = 0
    public var openOnly = true
    public var problem: APIError?
    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        let asked = openOnly
        do {
            let out = try await api.send(API.listChainAlerts(openOnly: openOnly))
            guard asked == openOnly else { return }
            alerts = out.alerts
            unread = out.unread
            problem = nil
        } catch {
            guard asked == openOnly else { return }
            problem = APIError.from(error)
        }
    }

    public func markRead(_ alert: AlertOut) async {
        guard let i = alerts.firstIndex(where: { $0.id == alert.id }), !alerts[i].read else { return }
        alerts[i].read = true
        unread = max(0, unread - 1)
        do { _ = try await api.send(API.readChainAlert(alert.id)) } catch { problem = APIError.from(error) }
    }

    public func resolve(_ alert: AlertOut) async {
        let before = alerts
        if let i = alerts.firstIndex(where: { $0.id == alert.id }) {
            if !alerts[i].read { unread = max(0, unread - 1) }
            alerts[i].read = true
            alerts[i].resolved = true
            if openOnly { alerts.remove(at: i) }
        }
        do {
            _ = try await api.send(API.resolveChainAlert(alert.id))
        } catch {
            alerts = before
            problem = APIError.from(error)
        }
    }

    public func readAll() async {
        for i in alerts.indices { alerts[i].read = true }
        unread = 0
        do { _ = try await api.send(API.readAllChainAlerts()) } catch { problem = APIError.from(error) }
    }
}

/// The businesses this account owns or manages, today, for the switcher.
@MainActor
@Observable
public final class PortfolioModel {
    public private(set) var portfolio: PortfolioOut?
    public var problem: APIError?
    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        do {
            portfolio = try await api.send(API.getPortfolio())
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }
}

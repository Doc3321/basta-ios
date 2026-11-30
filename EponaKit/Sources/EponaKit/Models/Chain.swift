import Foundation

// Chain control center (`app/modules/chain/router.py`, `docs/runbooks/chain.md`).

/// spec: TodayOut
public struct TodayOut: Codable, Sendable, Hashable {
    public var alerts: [AlertOut]
    public let asOf: Date
    public let branches: [BranchTodayOut]
    /// Which sales channels the business has (online off: the online tiles stay hidden).
    public let channels: ChannelsOut?
    public let day: LocalDate
    /// The demo chain is loaded (owners get the "נתוני דוגמה" chip).
    public var demoLoaded: Bool? = nil
    public let hourly: [HourPointOut]
    public let scoped: Bool
    public let totals: TodayTotalsOut

    enum CodingKeys: String, CodingKey, CaseIterable {
        case alerts
        case asOf = "as_of"
        case branches, channels, day
        case demoLoaded = "demo_loaded"
        case hourly, scoped, totals
    }

    /// Online selling is on (absent: on, as the API's default).
    public var showsOnline: Bool { channels?.online ?? true }
}

/// spec: ChannelsOut
public struct ChannelsOut: Codable, Sendable, Hashable {
    public let online: Bool?

    enum CodingKeys: String, CodingKey, CaseIterable { case online }
}

/// spec: AlertOut
public struct AlertOut: Codable, Sendable, Hashable, Identifiable {
    public let branchId: UUID?
    public let branchName: String?
    public let createdAt: Date
    public let day: LocalDate
    public let facts: [String: JSONValue]
    public let id: UUID
    public var read: Bool
    public var resolved: Bool
    public let rule: String
    public let severity: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchId = "branch_id"
        case branchName = "branch_name"
        case createdAt = "created_at"
        case day, facts, id, read, resolved, rule, severity
    }
}

/// spec: BranchTodayOut
public struct BranchTodayOut: Codable, Sendable, Hashable, Identifiable {
    public let active: Bool
    public let alerts: Int
    public let cashDifferenceAgorot: Int?
    public let city: String?
    public let id: UUID
    public let lastWeekAgorot: Int
    public let lat: Double?
    public let lng: Double?
    public let lowStock: [StockAlertOut]
    public let name: String
    public let onShift: [String]
    public let onlineAgorot: Int
    public let openNow: Bool
    public let openShifts: Int
    public let ordersWaiting: Int
    public let salesAgorot: Int
    public let soldOut: [String]
    public let transactions: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case active, alerts
        case cashDifferenceAgorot = "cash_difference_agorot"
        case city, id
        case lastWeekAgorot = "last_week_agorot"
        case lat, lng
        case lowStock = "low_stock"
        case name
        case onShift = "on_shift"
        case onlineAgorot = "online_agorot"
        case openNow = "open_now"
        case openShifts = "open_shifts"
        case ordersWaiting = "orders_waiting"
        case salesAgorot = "sales_agorot"
        case soldOut = "sold_out"
        case transactions
    }
}

/// spec: StockAlertOut
public struct StockAlertOut: Codable, Sendable, Hashable {
    public let left: Int?
    public let product: String

    enum CodingKeys: String, CodingKey, CaseIterable { case left, product }
}

/// spec: HourPointOut
public struct HourPointOut: Codable, Sendable, Hashable {
    public let hour: Int
    public let lastWeekAgorot: Int
    public let todayAgorot: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case hour
        case lastWeekAgorot = "last_week_agorot"
        case todayAgorot = "today_agorot"
    }
}

/// spec: TodayTotalsOut
public struct TodayTotalsOut: Codable, Sendable, Hashable {
    public let alertsOpen: Int
    public let branchesOpen: Int
    public let branchesTotal: Int
    public let cashIssues: Int
    public let lastWeekAgorot: Int
    public let lowStock: Int
    public let onlineAgorot: Int
    public let openShifts: Int
    public let ordersWaiting: Int
    public let salesAgorot: Int
    public let soldOut: Int
    public let transactions: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case alertsOpen = "alerts_open"
        case branchesOpen = "branches_open"
        case branchesTotal = "branches_total"
        case cashIssues = "cash_issues"
        case lastWeekAgorot = "last_week_agorot"
        case lowStock = "low_stock"
        case onlineAgorot = "online_agorot"
        case openShifts = "open_shifts"
        case ordersWaiting = "orders_waiting"
        case salesAgorot = "sales_agorot"
        case soldOut = "sold_out"
        case transactions
    }
}

/// spec: BranchesOut
public struct BranchesOut: Codable, Sendable, Hashable {
    public let branches: [ChainBranchOut]
    public let canManage: Bool
    /// Who can be made a stand's manager (the stand sheet's managers list).
    public var members: [MemberOptionOut]? = nil

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branches
        case canManage = "can_manage"
        case members
    }
}

/// spec: ChainBranchOut
public struct ChainBranchOut: Codable, Sendable, Hashable, Identifiable {
    public let active: Bool
    public let address: String?
    public let city: String?
    public let code: String?
    public let id: UUID
    public let isDefault: Bool
    public let lat: Double?
    public let lng: Double?
    public let managers: [ManagerOut]
    public let name: String
    public let openNow: Bool
    public let phone: String?
    /// The stand sheet's place and hours (WP3): a built-in city, opening hours by weekday
    /// ({"0": [[480, 1200]]}), its own presence radius, archived when deleted with history.
    public var archivedAt: Date? = nil
    public var cityKey: String? = nil
    public var hours: [String: JSONValue]? = nil
    public var position: Int? = nil
    public var presenceRadiusM: Int? = nil

    enum CodingKeys: String, CodingKey, CaseIterable {
        case active, address
        case archivedAt = "archived_at"
        case city
        case cityKey = "city_key"
        case code, hours, id
        case isDefault = "is_default"
        case lat, lng, managers, name
        case openNow = "open_now"
        case phone, position
        case presenceRadiusM = "presence_radius_m"
    }
}

/// spec: ManagerOut
public struct ManagerOut: Codable, Sendable, Hashable {
    public let name: String
    public let userId: UUID

    enum CodingKeys: String, CodingKey, CaseIterable {
        case name
        case userId = "user_id"
    }
}

/// spec: BranchDetailOut
public struct BranchDetailOut: Codable, Sendable, Hashable {
    public var alerts: [AlertOut]
    public let branch: ChainBranchOut
    public let channels: ChannelsOut?
    public let daily: [DayPointOut]
    public let hourly: [HourAvgOut]
    public let of: Int
    public let rank: Int
    public let shifts: [ShiftOut]
    public let stats: BranchStatsOut
    public let today: BranchTodayOut
    public let topProducts: [ProductCountOut]
    public let workers: [WorkerFigureOut]

    public var showsOnline: Bool { channels?.online ?? true }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case alerts, branch, channels, daily, hourly, of, rank, shifts, stats, today
        case topProducts = "top_products"
        case workers
    }
}

/// spec: DayPointOut
public struct DayPointOut: Codable, Sendable, Hashable {
    public let day: LocalDate
    public let onlineAgorot: Int
    public let stallAgorot: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case day
        case onlineAgorot = "online_agorot"
        case stallAgorot = "stall_agorot"
    }
}

/// spec: HourAvgOut
public struct HourAvgOut: Codable, Sendable, Hashable {
    public let agorot: Int
    public let hour: Int

    enum CodingKeys: String, CodingKey, CaseIterable { case agorot, hour }
}

/// spec: ShiftOut
public struct ShiftOut: Codable, Sendable, Hashable, Identifiable {
    public let closedAt: Date?
    public let differenceAgorot: Int?
    public let id: UUID
    public let openedAt: Date
    public let person: String
    public let sales: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case closedAt = "closed_at"
        case differenceAgorot = "difference_agorot"
        case id
        case openedAt = "opened_at"
        case person, sales
    }
}

/// spec: BranchStatsOut
public struct BranchStatsOut: Codable, Sendable, Hashable, Identifiable {
    public let active: Bool
    public let avgBasketAgorot: Int
    public let city: String?
    public let id: UUID
    public let name: String
    public let onlineAgorot: Int
    public let openHours: Double
    public let perOpenHourAgorot: Int?
    public let previousAgorot: Int
    public let salesAgorot: Int
    public let stallAgorot: Int
    public let topProducts: [ProductCountOut]
    public let transactions: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case active
        case avgBasketAgorot = "avg_basket_agorot"
        case city, id, name
        case onlineAgorot = "online_agorot"
        case openHours = "open_hours"
        case perOpenHourAgorot = "per_open_hour_agorot"
        case previousAgorot = "previous_agorot"
        case salesAgorot = "sales_agorot"
        case stallAgorot = "stall_agorot"
        case topProducts = "top_products"
        case transactions
    }
}

/// spec: ProductCountOut
public struct ProductCountOut: Codable, Sendable, Hashable {
    public let agorot: Int
    public let name: String
    public let quantity: Int

    enum CodingKeys: String, CodingKey, CaseIterable { case agorot, name, quantity }
}

/// spec: WorkerFigureOut
public struct WorkerFigureOut: Codable, Sendable, Hashable {
    public let name: String
    public let revenueAgorot: Int
    public let sales: Int
    public let voids: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case name
        case revenueAgorot = "revenue_agorot"
        case sales, voids
    }
}

/// spec: AlertsOut
public struct AlertsOut: Codable, Sendable, Hashable {
    public var alerts: [AlertOut]
    public var unread: Int

    enum CodingKeys: String, CodingKey, CaseIterable { case alerts, unread }
}

/// spec: PortfolioOut
public struct PortfolioOut: Codable, Sendable, Hashable {
    public let businesses: [PortfolioBusinessOut]
    public let hidden: Int
    public let ordersToday: Int
    public let salesTodayAgorot: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case businesses, hidden
        case ordersToday = "orders_today"
        case salesTodayAgorot = "sales_today_agorot"
    }
}

/// spec: PortfolioBusinessOut
public struct PortfolioBusinessOut: Codable, Sendable, Hashable, Identifiable {
    public let active: Bool
    public let alertsOpen: Int
    public let branches: Int
    public let hasLogo: Bool
    public let id: UUID
    public let name: String
    public let openShifts: Int
    public let ordersToday: Int
    public let ordersWaiting: Int
    public let primaryColor: String
    public let role: String
    public let salesLastWeekAgorot: Int
    public let salesTodayAgorot: Int
    public let slug: String
    public let unlimited: Bool

    enum CodingKeys: String, CodingKey, CaseIterable {
        case active
        case alertsOpen = "alerts_open"
        case branches
        case hasLogo = "has_logo"
        case id, name
        case openShifts = "open_shifts"
        case ordersToday = "orders_today"
        case ordersWaiting = "orders_waiting"
        case primaryColor = "primary_color"
        case role
        case salesLastWeekAgorot = "sales_last_week_agorot"
        case salesTodayAgorot = "sales_today_agorot"
        case slug, unlimited
    }
}

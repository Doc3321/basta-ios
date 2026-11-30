import Foundation

// Competitions between stand workers (`app/modules/competitions/router.py`): the owner sets a
// target, a prize and the metric; standings are live; employees see their own card
// (`/v1/station/competitions`). Money metrics score in agorot.

public enum CompetitionMetric: String, OpenEnum, CaseIterable {
    case sales, units, combos
    case zeroMissingDays = "zero_missing_days"
    case avgBasket = "avg_basket"
    case unknown
    public static var unknownValue: CompetitionMetric { .unknown }

    public static let listed: [CompetitionMetric] = [.sales, .units, .combos, .zeroMissingDays, .avgBasket]
}

public enum CompetitionPeriod: String, OpenEnum, CaseIterable {
    case day, week, month, custom
    case unknown
    public static var unknownValue: CompetitionPeriod { .unknown }

    public static let listed: [CompetitionPeriod] = [.day, .week, .month, .custom]
}

public enum CompetitionScope: String, OpenEnum, CaseIterable {
    case all, branches, teams
    case unknown
    public static var unknownValue: CompetitionScope { .unknown }

    public static let listed: [CompetitionScope] = [.all, .branches, .teams]
}

public enum CompetitionNameMode: String, OpenEnum, CaseIterable {
    case named, initial
    case unknown
    public static var unknownValue: CompetitionNameMode { .unknown }
}

/// The kind of competition: who leads at the end, the first to reach the target, everyone's own
/// target, or a checkable draw among those who made it.
public enum CompetitionMode: String, OpenEnum, CaseIterable {
    case leaderboard, race, personal, random
    case unknown
    public static var unknownValue: CompetitionMode { .unknown }

    public static let listed: [CompetitionMode] = [.leaderboard, .race, .personal, .random]
}

public enum CompetitionStatus: String, OpenEnum, CaseIterable {
    case active, finished, cancelled, upcoming
    case unknown
    public static var unknownValue: CompetitionStatus { .unknown }
}

/// spec: CompetitionIn
public struct CompetitionIn: Codable, Sendable, Hashable {
    public var branchIds: [UUID]?
    public var dailyGoal: Int?
    /// The local time it ends on the last day (minutes after midnight); nil: the day's end.
    public var endMinute: Int?
    public var endsOn: LocalDate?
    public var metric: CompetitionMetric?
    /// leaderboard (default) · race · personal · random. race and personal need a `target`.
    public var mode: CompetitionMode?
    public var name: String
    public var nameMode: CompetitionNameMode?
    public var perHour: Bool?
    public var period: CompetitionPeriod?
    /// First place's prize (older clients); `prizes` wins when sent.
    public var prize: String?
    /// Cash bonuses in agorot: per place (leaderboard), else the first is each winner's bonus.
    public var prizeAmounts: [Int]?
    /// The prizes for 1st, 2nd and 3rd place (empty for none).
    public var prizes: [String]?
    public var productId: UUID?
    public var productKind: String?
    public var scope: CompetitionScope?
    public var startsOn: LocalDate?
    public var target: Int?
    public var whatsapp: Bool?

    /// A new weekly sales competition between everyone.
    public init(name: String = "") {
        self.name = name
        metric = .sales
        mode = .leaderboard
        period = .week
        scope = .all
        nameMode = .named
        perHour = false
        whatsapp = false
        branchIds = []
    }

    /// An existing competition as `PUT` takes it.
    public init(competition c: CompetitionOut) {
        branchIds = c.branchIds
        dailyGoal = c.dailyGoal
        endMinute = c.endMinute
        endsOn = c.endsOn
        metric = c.metric
        mode = CompetitionLogic.mode(c)
        name = c.name
        nameMode = c.nameMode
        perHour = c.perHour
        period = c.period
        prize = c.prize
        prizeAmounts = c.prizeAmounts ?? []
        prizes = CompetitionLogic.prizes(c)
        productId = c.productId
        productKind = c.productKind
        scope = c.scope
        startsOn = c.startsOn
        target = c.target
        whatsapp = c.whatsapp
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchIds = "branch_ids"
        case dailyGoal = "daily_goal"
        case endMinute = "end_minute"
        case endsOn = "ends_on"
        case metric, mode, name
        case nameMode = "name_mode"
        case perHour = "per_hour"
        case period, prize
        case prizeAmounts = "prize_amounts"
        case prizes
        case productId = "product_id"
        case productKind = "product_kind"
        case scope
        case startsOn = "starts_on"
        case target, whatsapp
    }

    /// `end_minute` is always sent (null = the day's end), so an edit can clear it.
    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(branchIds, forKey: .branchIds)
        try c.encodeIfPresent(dailyGoal, forKey: .dailyGoal)
        if let endMinute { try c.encode(endMinute, forKey: .endMinute) } else { try c.encodeNil(forKey: .endMinute) }
        try c.encodeIfPresent(endsOn, forKey: .endsOn)
        try c.encodeIfPresent(metric, forKey: .metric)
        try c.encodeIfPresent(mode, forKey: .mode)
        try c.encode(name, forKey: .name)
        try c.encodeIfPresent(nameMode, forKey: .nameMode)
        try c.encodeIfPresent(perHour, forKey: .perHour)
        try c.encodeIfPresent(period, forKey: .period)
        try c.encodeIfPresent(prize, forKey: .prize)
        try c.encodeIfPresent(prizeAmounts, forKey: .prizeAmounts)
        try c.encodeIfPresent(prizes, forKey: .prizes)
        try c.encodeIfPresent(productId, forKey: .productId)
        try c.encodeIfPresent(productKind, forKey: .productKind)
        try c.encodeIfPresent(scope, forKey: .scope)
        try c.encodeIfPresent(startsOn, forKey: .startsOn)
        try c.encodeIfPresent(target, forKey: .target)
        try c.encodeIfPresent(whatsapp, forKey: .whatsapp)
    }
}

/// spec: CompetitionOut
public struct CompetitionOut: Codable, Sendable, Hashable, Identifiable {
    public let branchIds: [UUID]
    public let dailyGoal: Int?
    public let daysLeft: Int
    /// The local time it ends on the last day (minutes after midnight); nil: the day's end.
    public let endMinute: Int?
    public let endsOn: LocalDate
    public let finishedAt: Date?
    public let id: UUID
    public let metric: CompetitionMetric
    /// Minutes until the end when it ends today and has an end time (nil otherwise).
    public let minutesLeft: Int?
    /// nil from older servers: a leaderboard.
    public let mode: CompetitionMode?
    public let name: String
    public let nameMode: CompetitionNameMode
    public let perHour: Bool
    public let period: CompetitionPeriod
    /// First place's prize (= `prizes[0]`).
    public let prize: String?
    /// Cash bonuses in agorot: per place (leaderboard), else the first is each winner's bonus.
    public let prizeAmounts: [Int]?
    /// [1st, 2nd, 3rd] place prizes (empty strings for none).
    public let prizes: [String]?
    public let productId: UUID?
    public let productKind: String?
    public let scope: CompetitionScope
    public let startsOn: LocalDate
    public let status: CompetitionStatus
    public let target: Int?
    public let whatsapp: Bool
    /// `{"names": [...]}` once finished.
    public let winner: [String: JSONValue]?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branchIds = "branch_ids"
        case dailyGoal = "daily_goal"
        case daysLeft = "days_left"
        case endMinute = "end_minute"
        case endsOn = "ends_on"
        case finishedAt = "finished_at"
        case id, metric
        case minutesLeft = "minutes_left"
        case mode, name
        case nameMode = "name_mode"
        case perHour = "per_hour"
        case period, prize
        case prizeAmounts = "prize_amounts"
        case prizes
        case productId = "product_id"
        case productKind = "product_kind"
        case scope
        case startsOn = "starts_on"
        case status, target, whatsapp, winner
    }

    /// The winners' names once finished (empty: no winner).
    public var winnerNames: [String] {
        guard case .array(let names)? = winner?["names"] else { return [] }
        return names.compactMap(\.string)
    }
}

/// spec: StandingRow
public struct StandingRow: Codable, Sendable, Hashable, Identifiable {
    public let gapToNext: Double?
    public let hours: Double
    public let key: String
    public let me: Bool?
    public let name: String
    /// This place's prize (places 1–3, when the owner set one and the place has a score).
    public let prize: String?
    /// Toward the target, 0…1 (nil without a target).
    public let progress: Double?
    public let rank: Int
    public let raw: Int
    public let score: Double
    /// Days ("2026-10-04") that earned a stamp on the punch card.
    public let stamps: [String]
    public let streak: Int

    public var id: String { key }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case gapToNext = "gap_to_next"
        case hours, key, me, name, prize, progress, rank, raw, score, stamps, streak
    }
}

/// spec: StandingsOut
public struct StandingsOut: Codable, Sendable, Hashable {
    public let competition: CompetitionOut
    public let days: [LocalDate]
    public let rows: [StandingRow]

    enum CodingKeys: String, CodingKey, CaseIterable { case competition, days, rows }
}

public enum CompetitionNoticeKind: String, OpenEnum, CaseIterable {
    case overtaken, target, winner
    /// I just took first place; I'm close behind the one above (`need`, `above`, `rank`); the
    /// last 30 minutes (`left`).
    case lead, close, ending
    case unknown
    public static var unknownValue: CompetitionNoticeKind { .unknown }
}

/// spec: CompetitionNoticeOut
public struct CompetitionNoticeOut: Codable, Sendable, Hashable {
    public let createdAt: Date
    public let facts: [String: JSONValue]
    public let kind: CompetitionNoticeKind

    enum CodingKeys: String, CodingKey, CaseIterable {
        case createdAt = "created_at"
        case facts, kind
    }
}

/// spec: StationCompetitionOut
public struct StationCompetitionOut: Codable, Sendable, Hashable, Identifiable {
    /// The participant one place above me (who I'm chasing).
    public let above: StandingRow?
    public let competition: CompetitionOut
    public let days: [LocalDate]
    public let me: StandingRow?
    public let notices: [CompetitionNoticeOut]?
    public let participants: Int
    public let top: [StandingRow]

    public var id: UUID { competition.id }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case above, competition, days, me, notices, participants, top
    }

    /// Who overtook me lately, if anyone.
    public var overtakenBy: String? {
        notices?.first { $0.kind == .overtaken }?.facts["by"]?.string
    }
}

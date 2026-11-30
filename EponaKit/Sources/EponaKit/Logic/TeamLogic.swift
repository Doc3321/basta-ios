import Foundation

// The team feed ("קהילת הצוות"): the screens' pure helpers, mirroring the web's
// `components/team/TeamFeed.tsx`. Who may pin or remove what is the API's (`can_pin`,
// `can_delete` on every post and reply); these only order, count and word.

public enum TeamLogic {
    /// The quick reactions in the web's order.
    public static let reactions: [TeamReaction] = [.clap, .heart, .fire, .muscle, .flower]

    public static func emoji(_ reaction: TeamReaction) -> String {
        switch reaction {
        case .clap: "👏"
        case .heart: "❤️"
        case .fire: "🔥"
        case .muscle: "💪"
        case .flower: "🌸"
        case .unknown: "•"
        }
    }

    /// The optimistic toggle: the count moves at once, the server's answer settles it.
    public static func toggled(_ current: TeamReactionsOut, _ reaction: TeamReaction) -> TeamReactionsOut {
        let was = current.myReactions.contains(reaction)
        var counts = current.reactions
        counts[reaction.rawValue] = max(0, (counts[reaction.rawValue] ?? 0) + (was ? -1 : 1))
        let mine = was ? current.myReactions.filter { $0 != reaction } : current.myReactions + [reaction]
        return TeamReactionsOut(reactions: counts, myReactions: mine)
    }

    /// The first page (fresh on every refresh) followed by the older pages already loaded,
    /// without a post twice.
    public static func merge(_ first: [TeamPostOut], older: [TeamPostOut]) -> [TeamPostOut] {
        let seen = Set(first.map(\.id))
        return first + older.filter { !seen.contains($0.id) }
    }

    /// Replies not shown yet ("כל N התגובות").
    public static func hiddenComments(_ post: TeamPostOut, shown: Int) -> Int {
        max(0, post.commentsCount - shown)
    }

    /// Owners, managers and the system's posts carry a badge; workers and people who left don't.
    public static func showsRoleBadge(_ role: TeamRole) -> Bool {
        role == .owner || role == .manager || role == .system
    }

    public static let maxPost = 1000
    public static let maxComment = 500

    /// A post needs words, and a shout-out a colleague.
    public static func canPost(kind: TeamPostKind, body: String, to colleague: UUID?) -> Bool {
        let words = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, words.count <= maxPost else { return false }
        return kind != .shoutout || colleague != nil
    }

    public static func canReply(_ body: String) -> Bool {
        let words = body.trimmingCharacters(in: .whitespacesAndNewlines)
        return !words.isEmpty && words.count <= maxComment
    }

    /// How long ago, the way the feed says it: now, minutes, hours, days, then the date.
    public enum Age: Sendable, Hashable {
        case now
        case minutes(Int)
        case hours(Int)
        case days(Int)
        case date
    }

    public static func age(_ date: Date, now: Date = Date()) -> Age {
        let minutes = Int(now.timeIntervalSince(date) / 60)
        if minutes < 1 { return .now }
        if minutes < 60 { return .minutes(minutes) }
        if minutes < 24 * 60 { return .hours(minutes / 60) }
        if minutes < 7 * 24 * 60 { return .days(minutes / (24 * 60)) }
        return .date
    }
}

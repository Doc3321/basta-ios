import Foundation

// The team feed ("קהילת הצוות", `app/modules/team`, the web's `components/team`): one plain-text
// feed per business for its workers, managers and owners, seen by stand scope. Posts,
// shout-outs to a colleague, replies and fixed reactions; owners and `staff:manage` pin and
// remove anything, authors remove their own. Bodies are plain text, always shown as text.

public enum TeamRole: String, OpenEnum, CaseIterable {
    case owner, manager, worker, system, gone
    case unknown
    public static var unknownValue: TeamRole { .unknown }
}

public enum TeamPostKind: String, OpenEnum, CaseIterable {
    case post, shoutout, system
    case unknown
    public static var unknownValue: TeamPostKind { .unknown }
}

/// The fixed quick reactions (`team/schemas.py::REACTIONS`).
public enum TeamReaction: String, OpenEnum, CaseIterable {
    case clap, heart, fire, muscle, flower
    case unknown
    public static var unknownValue: TeamReaction { .unknown }
}

/// spec: TeamPersonOut
public struct TeamPersonOut: Codable, Sendable, Hashable {
    public let name: String
    public let role: TeamRole
    /// Nil for the system's posts and for people who left.
    public let userId: UUID?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case name, role
        case userId = "user_id"
    }
}

/// spec: TeamBranchOut
public struct TeamBranchOut: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public let name: String

    enum CodingKeys: String, CodingKey, CaseIterable { case id, name }
}

/// spec: TeamCommentOut
public struct TeamCommentOut: Codable, Sendable, Hashable, Identifiable {
    public let author: TeamPersonOut
    public let body: String
    public let canDelete: Bool
    public let createdAt: Date
    public let id: UUID

    enum CodingKeys: String, CodingKey, CaseIterable {
        case author, body, id
        case canDelete = "can_delete"
        case createdAt = "created_at"
    }
}

/// One post (the latest replies included; `comments_count` says how many in all).
/// spec: TeamPostOut
public struct TeamPostOut: Codable, Sendable, Hashable, Identifiable {
    public let author: TeamPersonOut
    public let body: String
    /// Nil: the whole team.
    public let branchId: UUID?
    public let branchName: String?
    public let canDelete: Bool
    public let canPin: Bool
    public let comments: [TeamCommentOut]
    public let commentsCount: Int
    public let createdAt: Date
    public let id: UUID
    public let kind: TeamPostKind
    public let myReactions: [TeamReaction]
    public let pinned: Bool
    public let reactions: [String: Int]
    /// The colleague a shout-out is for.
    public let shout: TeamPersonOut?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case author, body, comments, id, kind, pinned, reactions, shout
        case branchId = "branch_id"
        case branchName = "branch_name"
        case canDelete = "can_delete"
        case canPin = "can_pin"
        case commentsCount = "comments_count"
        case createdAt = "created_at"
        case myReactions = "my_reactions"
    }
}

/// `GET /v1/team/feed`: pinned posts first (first page), then the newest; `next_before` pages back.
/// spec: TeamFeedOut
public struct TeamFeedOut: Codable, Sendable, Hashable {
    /// The stands a post can be for (the viewer's own).
    public let branches: [TeamBranchOut]
    public let canModerate: Bool
    public let nextBefore: String?
    public let posts: [TeamPostOut]

    enum CodingKeys: String, CodingKey, CaseIterable {
        case branches, posts
        case canModerate = "can_moderate"
        case nextBefore = "next_before"
    }
}

/// A post's reactions after a toggle.
/// spec: TeamReactionsOut
public struct TeamReactionsOut: Codable, Sendable, Hashable {
    public let myReactions: [TeamReaction]
    public let reactions: [String: Int]

    public init(reactions: [String: Int], myReactions: [TeamReaction]) {
        self.reactions = reactions
        self.myReactions = myReactions
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case reactions
        case myReactions = "my_reactions"
    }
}

/// A new post or shout-out (201, idempotent by `client_uuid`).
/// spec: TeamPostIn
public struct TeamPostIn: Codable, Sendable, Hashable {
    public let body: String
    /// Nil: the whole team.
    public let branchId: UUID?
    public let clientUuid: String
    /// `post` | `shoutout`.
    public let kind: TeamPostKind?
    public let shoutUserId: UUID?

    public init(clientUuid: String, body: String, kind: TeamPostKind, branchId: UUID?, shoutUserId: UUID?) {
        self.clientUuid = clientUuid
        self.body = body
        self.kind = kind
        self.branchId = branchId
        self.shoutUserId = shoutUserId
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case body, kind
        case branchId = "branch_id"
        case clientUuid = "client_uuid"
        case shoutUserId = "shout_user_id"
    }
}

/// A reply (201, idempotent by `client_uuid`).
/// spec: TeamCommentIn
public struct TeamCommentIn: Codable, Sendable, Hashable {
    public let body: String
    public let clientUuid: String

    public init(clientUuid: String, body: String) {
        self.clientUuid = clientUuid
        self.body = body
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case body
        case clientUuid = "client_uuid"
    }
}

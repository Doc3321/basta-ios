import Foundation

extension API {
    // MARK: the team feed ("קהילת הצוות", `app/modules/team`, `Models/Team.swift`)

    /// Pinned posts first (on the first page), then the newest; `before` pages back.
    public static func getTeamFeed(before: String? = nil) -> Endpoint<TeamFeedOut> {
        .init(.get, "/v1/team/feed", query: [q("before", before)].compactMap { $0 })
    }

    /// Colleagues to give a shout-out to (names and roles only).
    public static func listTeamPeople() -> Endpoint<[TeamPersonOut]> { .init(.get, "/v1/team/people") }

    /// A post or a shout-out (201, idempotent by `client_uuid`).
    public static func createTeamPost(_ body: TeamPostIn) -> Endpoint<TeamPostOut> {
        .json(.post, "/v1/team/posts", body)
    }

    /// The author removes their own; owners and `staff:manage` remove any (audited).
    public static func deleteTeamPost(_ post: UUID) -> Endpoint<NoContent> {
        .init(.delete, "/v1/team/posts/\(id(post))")
    }

    /// Pins or unpins (owners and `staff:manage`).
    public static func pinTeamPost(_ post: UUID) -> Endpoint<TeamPostOut> {
        .init(.post, "/v1/team/posts/\(id(post))/pin")
    }

    /// Turns my reaction on or off.
    public static func toggleTeamReaction(_ post: UUID, _ reaction: TeamReaction) -> Endpoint<TeamReactionsOut> {
        .init(.put, "/v1/team/posts/\(id(post))/reactions/\(reaction.rawValue)")
    }

    /// Every reply of a post (the feed carries the latest few).
    public static func listTeamComments(_ post: UUID) -> Endpoint<[TeamCommentOut]> {
        .init(.get, "/v1/team/posts/\(id(post))/comments")
    }

    /// A reply (201, idempotent by `client_uuid`).
    public static func createTeamComment(_ post: UUID, _ body: TeamCommentIn) -> Endpoint<TeamCommentOut> {
        .json(.post, "/v1/team/posts/\(id(post))/comments", body)
    }

    public static func deleteTeamComment(_ comment: UUID) -> Endpoint<NoContent> {
        .init(.delete, "/v1/team/comments/\(id(comment))")
    }
}

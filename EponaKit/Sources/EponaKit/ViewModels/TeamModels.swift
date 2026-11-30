import Foundation
import Observation

// "קהילת הצוות" (`/team` for owners and managers, `/station/team` for employees; one API,
// `/v1/team`): the feed with older pages, the composer (a post or a shout-out, for the whole team
// or one stand), reactions, pin / remove where the API says so, and replies.

@MainActor
@Observable
public final class TeamFeedModel {
    public private(set) var feed: TeamFeedOut?
    /// Older pages loaded with "פוסטים קודמים".
    public private(set) var older: [TeamPostOut] = []
    public private(set) var loadingMore = false
    public var problem: APIError?
    /// Posts with a write in flight (pin, remove).
    public private(set) var busy: Set<UUID> = []

    /// Reactions as tapped (optimistic, then the server's answer) until the next refresh.
    private var reactionOverrides: [UUID: TeamReactionsOut] = [:]
    /// Every reply of the posts opened with "כל N התגובות".
    private var allComments: [UUID: [TeamCommentOut]] = [:]
    /// The reply drafts per post, each with its own idempotency key.
    public var replies: [UUID: String] = [:]
    private var replyUUIDs: [UUID: String] = [:]
    public private(set) var replying: Set<UUID> = []

    private var paged = false
    private var pagedCursor: String?

    // MARK: the composer

    public var kind: TeamPostKind = .post
    public var body = ""
    /// Nil: the whole team.
    public var branch: UUID?
    /// The colleague of a shout-out.
    public var colleague: UUID?
    public private(set) var people: [TeamPersonOut]?
    public private(set) var posting = false
    public var postProblem: APIError?
    /// Bumped after each post ("פורסם לצוות").
    public private(set) var posted = 0
    private var postUUID = ClientUUID.make("tp")

    private let api: APIClient

    public init(api: APIClient) {
        self.api = api
    }

    public var posts: [TeamPostOut] { feed.map { TeamLogic.merge($0.posts, older: older) } ?? [] }

    /// The cursor for "פוסטים קודמים" (nil: nothing older).
    public var nextCursor: String? { paged ? pagedCursor : feed?.nextBefore }

    public func reactions(for post: TeamPostOut) -> TeamReactionsOut {
        reactionOverrides[post.id] ?? TeamReactionsOut(reactions: post.reactions, myReactions: post.myReactions)
    }

    public func comments(for post: TeamPostOut) -> [TeamCommentOut] {
        allComments[post.id] ?? post.comments
    }

    public func showsAllComments(_ post: TeamPostOut) -> Bool { allComments[post.id] != nil }

    public func load() async {
        do {
            feed = try await api.send(API.getTeamFeed())
            reactionOverrides = [:]
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    public func loadMore() async {
        guard let cursor = nextCursor, !loadingMore else { return }
        loadingMore = true
        defer { loadingMore = false }
        do {
            let page = try await api.send(API.getTeamFeed(before: cursor))
            older += page.posts
            pagedCursor = page.nextBefore
            paged = true
        } catch {
            problem = APIError.from(error)
        }
    }

    // MARK: posting

    public func loadPeople() async {
        guard people == nil else { return }
        people = try? await api.send(API.listTeamPeople())
    }

    public var canPost: Bool { !posting && TeamLogic.canPost(kind: kind, body: body, to: colleague) }

    @discardableResult
    public func post() async -> Bool {
        guard canPost else { return false }
        posting = true
        postProblem = nil
        defer { posting = false }
        let shout = kind == .shoutout
        do {
            _ = try await api.send(API.createTeamPost(TeamPostIn(
                clientUuid: postUUID, body: body.trimmingCharacters(in: .whitespacesAndNewlines),
                kind: shout ? .shoutout : .post, branchId: branch, shoutUserId: shout ? colleague : nil)))
        } catch {
            postProblem = APIError.from(error)
            return false
        }
        body = ""
        colleague = nil
        postUUID = ClientUUID.make("tp")
        posted += 1
        await load()
        return true
    }

    // MARK: on a post

    public func react(_ post: TeamPostOut, _ reaction: TeamReaction) async {
        reactionOverrides[post.id] = TeamLogic.toggled(reactions(for: post), reaction)
        if let out = try? await api.send(API.toggleTeamReaction(post.id, reaction)) {
            reactionOverrides[post.id] = out
        }
    }

    public func pin(_ post: TeamPostOut) async {
        busy.insert(post.id)
        defer { busy.remove(post.id) }
        do {
            _ = try await api.send(API.pinTeamPost(post.id))
            await load()
        } catch {
            problem = APIError.from(error)
        }
    }

    @discardableResult
    public func remove(_ post: TeamPostOut) async -> Bool {
        busy.insert(post.id)
        defer { busy.remove(post.id) }
        do {
            _ = try await api.send(API.deleteTeamPost(post.id))
        } catch {
            problem = APIError.from(error)
            return false
        }
        older.removeAll { $0.id == post.id }
        await load()
        return true
    }

    // MARK: replies

    public func showAllComments(_ post: TeamPostOut) async {
        do {
            allComments[post.id] = try await api.send(API.listTeamComments(post.id))
        } catch {
            problem = APIError.from(error)
        }
    }

    public func canReply(_ post: TeamPostOut) -> Bool {
        !replying.contains(post.id) && TeamLogic.canReply(replies[post.id] ?? "")
    }

    public func reply(_ post: TeamPostOut) async {
        guard canReply(post) else { return }
        let text = (replies[post.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let key = replyUUIDs[post.id] ?? ClientUUID.make("tc")
        replyUUIDs[post.id] = key
        replying.insert(post.id)
        defer { replying.remove(post.id) }
        do {
            _ = try await api.send(API.createTeamComment(post.id, TeamCommentIn(clientUuid: key, body: text)))
        } catch {
            problem = APIError.from(error)
            return
        }
        replies[post.id] = ""
        replyUUIDs[post.id] = nil
        if showsAllComments(post) { await showAllComments(post) }
        await load()
    }

    public func removeComment(_ comment: TeamCommentOut, on post: TeamPostOut) async {
        do {
            _ = try await api.send(API.deleteTeamComment(comment.id))
        } catch {
            problem = APIError.from(error)
            return
        }
        if showsAllComments(post) { await showAllComments(post) }
        await load()
    }
}

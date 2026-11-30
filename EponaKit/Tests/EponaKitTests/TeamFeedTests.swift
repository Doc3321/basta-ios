import Foundation
import Testing
@testable import EponaKit

/// The team feed: reactions move at once and settle on the server's answer, pages merge without
/// duplicates, a shout-out needs a colleague, and every write keeps its `client_uuid`.
struct TeamLogicTests {
    @Test func toggleMovesTheCountAndMine() {
        let start = TeamReactionsOut(reactions: ["clap": 2], myReactions: [])
        let on = TeamLogic.toggled(start, .clap)
        #expect(on.reactions["clap"] == 3 && on.myReactions == [.clap])
        let off = TeamLogic.toggled(on, .clap)
        #expect(off.reactions["clap"] == 2 && off.myReactions.isEmpty)
        let never = TeamLogic.toggled(TeamReactionsOut(reactions: [:], myReactions: [.fire]), .fire)
        #expect(never.reactions["fire"] == 0)
    }

    @Test func pagesMergeWithoutDuplicates() throws {
        let a = try TeamSampleFeed.post(id: 1), b = try TeamSampleFeed.post(id: 2), c = try TeamSampleFeed.post(id: 3)
        #expect(TeamLogic.merge([a, b], older: [b, c]).map(\.id) == [a.id, b.id, c.id])
    }

    @Test func postingRules() {
        let colleague = UUID()
        #expect(TeamLogic.canPost(kind: .post, body: " בוקר טוב ", to: nil))
        #expect(!TeamLogic.canPost(kind: .post, body: "   ", to: nil))
        #expect(!TeamLogic.canPost(kind: .shoutout, body: "כל הכבוד", to: nil))
        #expect(TeamLogic.canPost(kind: .shoutout, body: "כל הכבוד", to: colleague))
        #expect(!TeamLogic.canPost(kind: .post, body: String(repeating: "א", count: 1001), to: nil))
        #expect(TeamLogic.canReply("תודה") && !TeamLogic.canReply(" "))
        #expect(TeamLogic.showsRoleBadge(.owner) && !TeamLogic.showsRoleBadge(.worker) && !TeamLogic.showsRoleBadge(.gone))
    }

    @Test func ageReadsLikeTheFeed() {
        let now = fixedNow
        #expect(TeamLogic.age(now.addingTimeInterval(-20), now: now) == .now)
        #expect(TeamLogic.age(now.addingTimeInterval(-5 * 60), now: now) == .minutes(5))
        #expect(TeamLogic.age(now.addingTimeInterval(-3 * 3600), now: now) == .hours(3))
        #expect(TeamLogic.age(now.addingTimeInterval(-2 * 86400), now: now) == .days(2))
        #expect(TeamLogic.age(now.addingTimeInterval(-9 * 86400), now: now) == .date)
    }
}

@MainActor
struct TeamFeedModelTests {
    @Test func loadsPagesBack() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/team/feed", .json(200, TeamSampleFeed.feed(ids: [1, 2], next: "c1")),
             .json(200, TeamSampleFeed.feed(ids: [3], next: nil)))
        let model = TeamFeedModel(api: makeClient(t))
        await model.load()
        #expect(model.posts.count == 2 && model.nextCursor == "c1")
        await model.loadMore()
        #expect(t.requests(to: "/v1/team/feed").last?.url?.query == "before=c1")
        #expect(model.posts.count == 3 && model.nextCursor == nil)
    }

    @Test func aShoutOutSendsTheColleagueAndKeepsItsKey() async throws {
        let t = MockTransport()
        t.on("POST", "/v1/team/posts", problem(503, "busy"), .json(201, try TeamSampleFeed.postJSON(id: 9)))
        t.on("GET", "/v1/team/feed", .json(200, TeamSampleFeed.feed(ids: [9], next: nil)))
        let model = TeamFeedModel(api: makeClient(t))
        let colleague = UUID()
        model.kind = .shoutout
        model.body = "  כל הכבוד על היום  "
        #expect(!model.canPost)
        model.colleague = colleague
        #expect(await model.post() == false)
        #expect(await model.post())
        let sent = t.requests(to: "/v1/team/posts").map(json)
        #expect(sent.count == 2)
        #expect(sent[0]["client_uuid"] as? String == sent[1]["client_uuid"] as? String)
        #expect(sent[1]["kind"] as? String == "shoutout")
        #expect(sent[1]["body"] as? String == "כל הכבוד על היום")
        #expect(sent[1]["shout_user_id"] as? String == colleague.uuidString)
        #expect(model.body.isEmpty && model.colleague == nil && model.posted == 1)
    }

    @Test func reactionsAreOptimisticThenTheServers() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/team/feed", .json(200, TeamSampleFeed.feed(ids: [1], next: nil)))
        let post = try TeamSampleFeed.post(id: 1)
        t.on("PUT", "/v1/team/posts/\(post.id.uuidString.lowercased())/reactions/heart",
             .json(200, #"{"reactions":{"heart":7},"my_reactions":["heart"]}"#))
        let model = TeamFeedModel(api: makeClient(t))
        await model.load()
        await model.react(post, .heart)
        #expect(model.reactions(for: post).reactions["heart"] == 7)
        #expect(model.reactions(for: post).myReactions == [.heart])
    }

    @Test func repliesPinAndRemove() async throws {
        let t = MockTransport()
        let post = try TeamSampleFeed.post(id: 1)
        let pid = post.id.uuidString.lowercased()
        t.on("GET", "/v1/team/feed", .json(200, TeamSampleFeed.feed(ids: [1], next: nil)))
        t.on("POST", "/v1/team/posts/\(pid)/comments", .json(201, TeamSampleFeed.comment))
        t.on("GET", "/v1/team/posts/\(pid)/comments", .json(200, "[\(TeamSampleFeed.comment)]"))
        t.on("POST", "/v1/team/posts/\(pid)/pin", .json(200, try TeamSampleFeed.postJSON(id: 1)))
        t.on("DELETE", "/v1/team/posts/\(pid)", .json(204, ""))
        let model = TeamFeedModel(api: makeClient(t))
        await model.load()
        model.replies[post.id] = "מעולה"
        await model.reply(post)
        let body = json(try #require(t.requests(to: "/v1/team/posts/\(pid)/comments").first))
        #expect(body["body"] as? String == "מעולה")
        #expect(ClientUUID.isValid(body["client_uuid"] as? String ?? ""))
        #expect(model.replies[post.id] == "")
        await model.showAllComments(post)
        #expect(model.showsAllComments(post) && model.comments(for: post).count == 1)
        await model.pin(post)
        #expect(t.requests(to: "/v1/team/posts/\(pid)/pin").count == 1)
        #expect(await model.remove(post))
        #expect(t.requests(to: "/v1/team/posts/\(pid)").first?.httpMethod == "DELETE")
    }
}

enum TeamSampleFeed {
    static func id(_ n: Int) -> String { String(format: "6f1d1c1e-0000-4000-8000-0000000007%02d", n) }

    static func postJSON(id n: Int) throws -> String {
        #"""
        {"author":{"name":"דנה","role":"owner","user_id":"6f1d1c1e-0000-4000-8000-0000000000aa"},
         "body":"בוקר טוב לצוות","branch_id":null,"branch_name":null,"can_delete":true,"can_pin":true,
         "comments":[],"comments_count":0,"created_at":"2026-10-04T06:00:00Z","id":"\#(id(n))",
         "kind":"post","my_reactions":[],"pinned":false,"reactions":{"clap":2},"shout":null}
        """#
    }

    static func post(id n: Int) throws -> TeamPostOut {
        try APICoding.decoder().decode(TeamPostOut.self, from: Data(try postJSON(id: n).utf8))
    }

    static func feed(ids: [Int], next: String?) -> String {
        let posts = ids.map { (try? postJSON(id: $0)) ?? "" }.joined(separator: ",")
        let cursor = next.map { "\"\($0)\"" } ?? "null"
        return #"{"branches":[],"can_moderate":true,"next_before":\#(cursor),"posts":[\#(posts)]}"#
    }

    static let comment = #"""
    {"author":{"name":"יוסי","role":"worker","user_id":null},"body":"מעולה","can_delete":true,
     "created_at":"2026-10-04T06:10:00Z","id":"6f1d1c1e-0000-4000-8000-000000000801"}
    """#
}

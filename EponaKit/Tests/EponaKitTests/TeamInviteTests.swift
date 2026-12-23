import Foundation
import Testing
@testable import EponaKit

@Suite("Team invite: pasting a list, row marks, invite actions, avatar colours")
struct TeamInviteLogicTests {
    @Test func plainLinesKeepTheNameAndTheDigits() {
        let people = TeamPaste.parse("""
        ראובן כהן 0521234567
        שמעון לוי - 052-765-4321
        0541112222 לוי

        1. דנה +972 50-123-4567
        """)
        #expect(people == [
            TeamPastePerson(name: "ראובן כהן", phone: "0521234567"),
            TeamPastePerson(name: "שמעון לוי", phone: "0527654321"),
            TeamPastePerson(name: "לוי", phone: "0541112222"),
            TeamPastePerson(name: "דנה", phone: "+972501234567"),
        ])
    }

    @Test func csvWithAHeaderAndNameColumns() {
        let people = TeamPaste.parse("שם,טלפון\r\nראובן,0521234567\n\"Dana\";\"Levi\";\"054-111-2222\"\nיוסי\t050 123 4567\n")
        #expect(people == [
            TeamPastePerson(name: "ראובן", phone: "0521234567"),
            TeamPastePerson(name: "Dana Levi", phone: "0541112222"),
            TeamPastePerson(name: "יוסי", phone: "0501234567"),
        ])
    }

    @Test func whatsappDirectionMarksAreIgnoredAndShortNumbersAreNotPhones() {
        let people = TeamPaste.parse("\u{2068}מאיה\u{2069} \u{200E}052\u{00A0}123 4567\u{200E}\nדוכן 3\n   \n")
        #expect(people == [
            TeamPastePerson(name: "מאיה", phone: "0521234567"),
            TeamPastePerson(name: "דוכן 3", phone: ""),
        ])
    }

    @Test func localProblemsBeforeTheServer() {
        #expect(TeamInviteRules.localProblem(name: " ", phone: "0521234567") == .nameRequired)
        #expect(TeamInviteRules.localProblem(name: "דנה", phone: "05212") == .phoneInvalid)
        #expect(TeamInviteRules.localProblem(name: "דנה", phone: "052-123-4567") == nil)
        #expect(TeamInviteRules.isBlank(name: " ", phone: ""))
        #expect(TeamInviteRules.clampUses(0) == 1)
        #expect(TeamInviteRules.clampUses(80) == 50)
    }

    @Test func rowMarksAndProblemSlugs() {
        #expect(TeamInviteRules.mark(.new) == .ok)
        #expect(TeamInviteRules.mark(.existing) == .ok)
        #expect(TeamInviteRules.mark(.error) == .warning)
        #expect(TeamInviteRules.mark(.unknown) == .warning)
        let flagged = BatchCheckRowOut(index: 0, name: "דנה", phoneHint: nil, status: .new, problem: "plan-limit")
        #expect(TeamInviteRules.mark(flagged) == .warning)
        #expect(TeamInviteRules.problem("phone-owner") == .phoneOwner)
        #expect(TeamInviteRules.problem("something-else") == nil)
        #expect(TeamInviteRules.problem(nil) == nil)
        #expect(TeamInviteProblem.allCases.map(\.rawValue) == [
            "phone-invalid", "phone-duplicate", "phone-owner", "login-linked", "name-required",
            "branch-not-allowed", "plan-limit",
        ])
    }

    @Test func inviteActionsFollowItsStatus() throws {
        let invites = try APICoding.decoder().decode([BatchInviteOut].self, from: Data(TeamSample.list.utf8))
        #expect(invites.map(\.status) == [.expired, .active, .unknown])
        #expect(invites[0].url == nil && invites[0].shareText == nil)
        #expect(TeamInviteRules.canRenewLink(invites[1]))
        #expect(!TeamInviteRules.canRenewLink(invites[0]))
        #expect(TeamInviteRules.canRevoke(invites[1]))
        #expect(!TeamInviteRules.canRevoke(invites[0]))
        #expect(TeamInviteRules.joined(invites[1]) == 1)
        #expect(invites[1].people.first?.status == .joined)
        #expect(TeamInviteRules.ordered(invites).first?.id == invites[1].id)
        #expect(TeamInviteRules.tone(.active) == .info)
        #expect(TeamInviteRules.tone(.revoked) == .neutral)
        #expect(TeamInviteRules.tone(BatchPersonStatus.joined) == .success)
        #expect(TeamInviteRules.tone(BatchPersonStatus.pending) == .neutral)
    }

    @Test func avatarHueIsStableAndSpread() {
        let id = UUID(uuidString: "7B000000-0000-4000-8000-0000000000A2")!
        #expect(AccentHash.hue(for: id) == AccentHash.hue(for: "7b000000-0000-4000-8000-0000000000a2"))
        #expect(AccentHash.fnv1a(Array("a".utf8)) == 0xaf63_dc4c_8601_ec8c)
        #expect(AccentHash.index(for: "anything", count: 0) == 0)
        var seen = Set<AccentHue>()
        for n in 0..<40 {
            seen.insert(AccentHash.hue(for: String(format: "6f1d1c1e-0000-4000-8000-%012ld", n)))
        }
        #expect(seen.count == AccentHue.allCases.count)
        // The web's `personTint` gives the same answers (`tints.ts`).
        #expect(AccentHash.hue(for: "a") == .sun)  // 97 % 5
        #expect(AccentHash.hue(for: "ab") == .meadow)  // (97 * 31 + 98) % 5
    }
}

@MainActor
@Suite("Team invite model")
struct TeamInviteModelTests {
    @Test func pasteFillsBlankRowsAndStopsAtFifty() {
        let model = TeamInviteModel(api: makeClient(MockTransport()))
        #expect(model.paste("ראובן 0521234567\nשמעון 0527654321") == 2)
        #expect(model.rows.map(\.name) == ["ראובן", "שמעון"])
        #expect(model.uses == 2)
        let many = (0..<60).map { "עובד 05200000\(String(format: "%02ld", $0))" }.joined(separator: "\n")
        #expect(model.paste(many) == 48)
        #expect(model.rows.count == 50)
        #expect(model.overflow == 12)
        #expect(!model.canAddRow)
    }

    @Test func checkMapsRowsByIndexAndAnEditAsksAgain() async throws {
        let t = MockTransport()
        t.on("POST", "/v1/stall-ops/invites/batch/check", .json(200, """
        {"ok":false,"rows":[{"index":0,"name":"ראובן","phone_hint":"•••4567","status":"new","problem":null},
                            {"index":1,"name":"שמעון","phone_hint":null,"status":"error","problem":"phone-duplicate"}]}
        """))
        let model = TeamInviteModel(api: makeClient(t))
        model.rows = [
            TeamInviteDraft(name: "ראובן", phone: "052-123-4567"),
            TeamInviteDraft(),
            TeamInviteDraft(name: "שמעון", phone: "0521234567", bundle: .branchManager),
        ]
        model.usesOverride = 5
        await model.runCheck(locale: "he")
        let body = json(try #require(t.requests(to: "/v1/stall-ops/invites/batch/check").first))
        let people = try #require(body["people"] as? [[String: Any]])
        #expect(people.count == 2)  // the blank row is left out
        #expect(people[0]["phone"] as? String == "0521234567")
        #expect(people[1]["bundle"] as? String == "branch_manager")
        #expect(body["max_uses"] as? Int == 5)
        #expect(body["expires_in_days"] as? Int == 7)
        #expect(body["locale"] as? String == "he")
        #expect(model.checked(model.rows[0].id)?.status == .new)
        #expect(model.checked(model.rows[2].id)?.problem == "phone-duplicate")
        #expect(model.warnings == 1)
        #expect(!model.canCreate)
        model.rows[2].phone = "0527654321"
        #expect(!model.checkIsCurrent)
        #expect(model.checked(model.rows[0].id) == nil)
    }

    @Test func createKeepsTheLinkAndRevokeReloads() async throws {
        let t = MockTransport()
        t.on("POST", "/v1/stall-ops/invites/batch/check", .json(200, #"{"ok":true,"rows":[{"index":0,"name":"דנה","phone_hint":null,"status":"new","problem":null}]}"#))
        t.on("POST", "/v1/stall-ops/invites/batch", .json(201, TeamSample.created))
        t.on("GET", "/v1/stall-ops/invites/batch", .json(200, "[]"))
        t.on("DELETE", "/v1/stall-ops/invites/batch/6f1d1c1e-0000-4000-8000-0000000000b1", .json(204, ""))
        let model = TeamInviteModel(api: makeClient(t))
        model.rows = [TeamInviteDraft(name: "דנה", phone: "0521234567")]
        await model.runCheck(locale: "en")
        #expect(model.canCreate)
        let out = try #require(await model.create(locale: "en"))
        #expect(out.url == "https://app.eponaapp.com/join/team/abc")
        #expect(model.created?.shareText?.isEmpty == false)
        #expect(model.invites.count == 1)
        #expect(await model.revoke(out.id))
        #expect(model.created == nil)
        #expect(model.invites.isEmpty)
    }
}

enum TeamSample {
    static let created = """
    {"id":"6f1d1c1e-0000-4000-8000-0000000000b1","url":"https://app.eponaapp.com/join/team/abc",
     "share_text":"Join the team: https://app.eponaapp.com/join/team/abc","expires_at":"2026-10-11T06:30:00Z",
     "max_uses":1,"used":0,"status":"active",
     "people":[{"worker_id":"6f1d1c1e-0000-4000-8000-0000000000c1","name":"דנה","number":129,"phone_hint":"•••4567","status":"pending"}]}
    """

    static let list = """
    [{"id":"6f1d1c1e-0000-4000-8000-0000000000b2","url":null,"share_text":null,"expires_at":"2026-10-01T06:30:00Z",
      "max_uses":3,"used":3,"status":"expired","people":[]},
     {"id":"6f1d1c1e-0000-4000-8000-0000000000b3","url":null,"share_text":null,"expires_at":"2026-10-12T06:30:00Z",
      "max_uses":4,"used":1,"status":"active",
      "people":[{"worker_id":"6f1d1c1e-0000-4000-8000-0000000000c2","name":"ראובן","number":null,"phone_hint":null,"status":"joined"},
                {"worker_id":"6f1d1c1e-0000-4000-8000-0000000000c3","name":"שמעון","number":131,"phone_hint":"•••1111","status":"pending"}]},
     {"id":"6f1d1c1e-0000-4000-8000-0000000000b4","url":null,"share_text":null,"expires_at":"2026-10-05T06:30:00Z",
      "max_uses":2,"used":0,"status":"paused","people":[]}]
    """
}

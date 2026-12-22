import Foundation
import Testing
@testable import EponaKit

// The transfer alert card (`TransferAlert`, `ControlCenterModel.markDone`):
// which suggestion a bell entry is about, what "בוצע" sends, both stands before and after.
enum TransferAlertSample {
    static let gerbera = ControlSample.gerbera
    static let rose = "7b000000-0000-4000-8000-0000000000a2"

    /// A bundled suggestion: two products from מחנה 80 to BIG.
    static let control = """
    {"day":"2026-10-04","as_of":"2026-10-04T09:30:00Z","forecast_agorot":0,"recorded_agorot":0,"held_agorot":0,
     "sales_count":0,"bunches_left":0,"bunches_supplied":0,"workers_active":0,"workers_total":0,
     "discounts_agorot":0,"discounts_count":0,
     "till":{"cash_agorot":0,"bit_agorot":0,"paybox_agorot":0,"card_agorot":0,"other_agorot":0,"cash_expected_agorot":0,"held_agorot":0,"held_count":0},
     "stands":[],"actions":[],
     "suggestions":[
      {"product_id":"\(gerbera)","product_he":"גרברות","product_en":"Gerberas","photo_url":null,
       "from_branch_id":"\(ControlSample.camp)","from_name":"מחנה 80","to_branch_id":"\(ControlSample.big)","to_name":"BIG","quantity":3,"to_left":1,"from_left":7,
       "sentence_he":"ב-BIG נשארה יחידה אחת של גרברות.","sentence_en":"BIG has one Gerberas left.",
       "lines":[
        {"product_id":"\(gerbera)","name_he":"גרברות","name_en":"Gerberas","photo_url":null,"quantity":3,"max_quantity":4,"source_left":7,"receiver_left":0},
        {"product_id":"\(rose)","name_he":"ורדים אדומים ארוכים במיוחד","name_en":"Extra long red roses","photo_url":null,"quantity":2,"max_quantity":2,"source_left":2,"receiver_left":5}]}],
     "pending_transfers":[],
     "thresholds":{"green_pct":40,"red_pct":15,"red_units":3,"unit_he":"זרים","unit_en":"bunches"},
     "scoped":false}
    """

    static let notifications = """
    {"items":[
      {"body_en":null,"body_he":null,"created_at":"2026-10-04T09:31:00Z","id":"6f1d1c1e-0000-4000-8000-0000000000a1","kind":"transfer_suggestion","read":false,"severity":"info","title_en":"Transfer suggestion: מחנה 80 → BIG","title_he":"המלצת העברה: מחנה 80 ← BIG","url":"/ops/transfers"},
      {"body_en":null,"body_he":null,"created_at":"2026-10-04T09:30:00Z","id":"6f1d1c1e-0000-4000-8000-0000000000a2","kind":"transfer_suggestion","read":false,"severity":"info","title_en":"Transfer suggestion: גן שמואל → BIG","title_he":"המלצת העברה: גן שמואל ← BIG","url":"/ops/transfers"},
      {"body_en":null,"body_he":null,"created_at":"2026-10-04T09:00:00Z","id":"6f1d1c1e-0000-4000-8000-0000000000a3","kind":"alert","read":false,"severity":"warning","title_en":"מחנה 80 BIG","title_he":"מחנה 80 BIG","url":"/exports"}
     ],"unread":3}
    """
}

@MainActor
struct TransferAlertTests {
    private func loaded(_ t: MockTransport) async throws -> (ControlCenterModel, StandTransferSuggestionOut) {
        t.on("GET", "/v1/stall-ops/control", .json(200, TransferAlertSample.control))
        let model = ControlCenterModel(api: makeClient(t))
        await model.load()
        return (model, try #require(model.control?.suggestions.first))
    }

    @Test func aBellEntryPicksTheSuggestionNamingBothStands() async throws {
        let (_, s) = try await loaded(MockTransport())
        let items = try decode(NotificationsOut.self, TransferAlertSample.notifications).items
        #expect(TransferAlert.matches("המלצת העברה: מחנה 80 ← BIG", s))
        #expect(!TransferAlert.matches("המלצת העברה: גן שמואל ← BIG", s))
        #expect(TransferAlert.pick(items, suggestions: [s]) == s)
        // Only `/ops/transfers` entries count, and closed ones are skipped.
        #expect(TransferAlert.notifications(for: s, in: items).map(\.uuidString) == ["6F1D1C1E-0000-4000-8000-0000000000A1"])
        #expect(TransferAlert.pick(items, suggestions: [s], closed: [items[0].id]) == nil)
    }

    @Test func beforeAndAfterMoveEachTypeBetweenTheStands() async throws {
        let (_, s) = try await loaded(MockTransport())
        let before = TransferAlert.before(s)
        #expect(before.map(\.from) == [7, 2])
        #expect(before.map(\.to) == [0, 5])
        #expect(before.allSatisfy { $0.fromDelta == 0 && $0.toDelta == 0 })
        let after = TransferAlert.after(s)
        #expect(after.map(\.from) == [4, 0])
        #expect(after.map(\.to) == [3, 7])
        #expect(after.map(\.fromDelta) == [-3, -2])
        #expect(after.map(\.toDelta) == [3, 2])
    }

    @Test func doneSendsEveryLineAsAlreadyMovedAndKeepsTheUUIDs() async throws {
        let t = MockTransport()
        let (model, s) = try await loaded(t)
        let other = ControlSample.transfer("accepted")
            .replacingOccurrences(of: ControlSample.gerbera, with: TransferAlertSample.rose)
            .replacingOccurrences(of: "7f700000-0000-4000-8000-000000000001", with: "7f700000-0000-4000-8000-000000000002")
        t.on("POST", "/v1/stall-ops/transfers/batch", problem(409, "transfer-short"), .json(201, "[\(ControlSample.transfer("accepted")),\(other)]"))
        let uuids = TransferAlert.clientUUIDs(s)
        #expect(uuids.count == 2)
        #expect(!(await model.markDone(s, clientUUIDs: uuids)))
        #expect(await model.markDone(s, clientUUIDs: uuids))
        let sent = t.requests(to: "/v1/stall-ops/transfers/batch").map(json)
        #expect(sent.count == 2)
        for body in sent {
            #expect(body["done"] as? Bool == true)
            #expect((body["from_branch_id"] as? String)?.lowercased() == ControlSample.camp)
            let lines = try #require(body["lines"] as? [[String: Any]])
            #expect(lines.map { $0["quantity"] as? Int } == [3, 2])
        }
        let first = (sent[0]["lines"] as? [[String: Any]])?.map { $0["client_uuid"] as? String }
        let retry = (sent[1]["lines"] as? [[String: Any]])?.map { $0["client_uuid"] as? String }
        #expect(first == retry)
        #expect(model.arrivedTransfers.count == 2)
    }
}

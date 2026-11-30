import CryptoKit
import Foundation
import Testing
@testable import EponaKit

// The big red alert (`GET /v1/ops/notifications/urgent`): which alert shows, "1 מתוך N", next,
// dismiss, one haptic per new alert; and the till's fresh photo links.

private func alert(_ n: Int) -> String {
    """
    {"id":"0a000000-0000-4000-8000-00000000000\(n)","alert_type":"station_stock_red",
     "title_he":"נגמרים ורדים \(n)","title_en":"Roses running out \(n)",
     "body_he":"נשארו 2 מתוך 40","body_en":null,"branch":"דוכן הכרמל",
     "url":"/ops/transfers","created_at":"2026-10-04T06:20:00Z",
     "products":[{"product_id":"7b000000-0000-4000-8000-000000000001","name_he":"ורדים","name_en":"",
                  "photo_url":null,"price_agorot":4990,"left":2,"supplied":40}]}
    """
}

private func urgent(_ ns: Int...) -> String {
    #"{"items":["# + ns.map { alert($0) }.joined(separator: ",") + "]}"
}

private func decode(_ ns: Int...) throws -> [UrgentAlertOut] {
    let body = #"{"items":["# + ns.map { alert($0) }.joined(separator: ",") + "]}"
    return try APICoding.decoder().decode(UrgentOut.self, from: Data(body.utf8)).items
}

private func uuid(_ n: Int) -> UUID { UUID(uuidString: "0a000000-0000-4000-8000-00000000000\(n)")! }

@Suite("Urgent alert deck")
struct UrgentDeckTests {
    @Test func emptyShowsNothing() {
        let deck = UrgentDeck()
        #expect(deck.current == nil)
        #expect(deck.position == 0)
        #expect(!deck.hasMore)
    }

    @Test func nextCyclesAndCounts() throws {
        var deck = UrgentDeck()
        let fresh = deck.update(try decode(1, 2, 3))
        #expect(fresh)
        #expect(deck.current?.id == uuid(1))
        #expect(deck.position == 1 && deck.total == 3 && deck.hasMore)
        deck.next()
        deck.next()
        #expect(deck.current?.id == uuid(3))
        #expect(deck.position == 3)
        deck.next()
        #expect(deck.current?.id == uuid(1))
    }

    @Test func aPollKeepsTheAlertOnScreen() throws {
        var deck = UrgentDeck()
        deck.update(try decode(1, 2))
        deck.next()
        #expect(deck.current?.id == uuid(2))
        // A new alert arrives first in the list: the banner doesn't jump.
        let arrived = deck.update(try decode(3, 1, 2))
        #expect(arrived)
        #expect(deck.current?.id == uuid(2))
        #expect(deck.position == 3)
        // Read elsewhere: back to the first.
        let again = deck.update(try decode(3, 1))
        #expect(!again)
        #expect(deck.current?.id == uuid(3))
    }

    @Test func oneHapticPerNewAlert() throws {
        var deck = UrgentDeck()
        deck.update(try decode(1))
        #expect(deck.arrivals == 1)
        deck.update(try decode(1))
        #expect(deck.arrivals == 1)
        deck.update(try decode(1, 2))
        #expect(deck.arrivals == 2)
        deck.update([])
        deck.update(try decode(2))
        #expect(deck.arrivals == 2)
    }

    @Test func removeShowsTheOneAfter() throws {
        var deck = UrgentDeck()
        deck.update(try decode(1, 2, 3))
        deck.next()
        deck.remove(uuid(2))
        #expect(deck.current?.id == uuid(3))
        deck.remove(uuid(3))
        #expect(deck.current?.id == uuid(1))
        deck.remove(uuid(1))
        #expect(deck.current == nil)
    }

    @Test func removeBeforeKeepsTheCurrent() throws {
        var deck = UrgentDeck()
        deck.update(try decode(1, 2, 3))
        deck.next()
        deck.next()
        deck.remove(uuid(1))
        #expect(deck.current?.id == uuid(3))
        #expect(deck.position == 2)
    }

    @Test func localizedFallsBackToHebrew() throws {
        let a = try #require(try decode(1).first)
        #expect(a.title(.en) == "Roses running out 1")
        #expect(a.body(.en) == "נשארו 2 מתוך 40")
        #expect(a.products.first?.name(.en) == "ורדים")
        #expect(a.products.first?.left == 2)
    }
}

@MainActor
@Suite("Urgent alerts model")
struct UrgentAlertsModelTests {
    @Test func dismissMarksReadAndLeaves() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/ops/notifications/urgent", .json(200, urgent(1, 2)))
        t.on("POST", "/v1/ops/notifications/\(uuid(1).uuidString.lowercased())/read", .json(204, ""))
        let model = UrgentAlertsModel(api: makeClient(t))
        await model.load()
        let first = try #require(model.current)
        #expect(await model.dismiss(first))
        #expect(model.current?.id == uuid(2))
        #expect(model.deck.total == 1)
    }

    @Test func refusedDismissKeepsTheAlert() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/ops/notifications/urgent", .json(200, urgent(1)))
        let model = UrgentAlertsModel(api: makeClient(t))
        await model.load()
        let first = try #require(model.current)
        #expect(await model.dismiss(first) == false)
        #expect(model.current?.id == uuid(1))
        #expect(model.problem != nil)
    }
}

/// An urgent alert carrying the live transfer (`UrgentAlertOut.transfer`).
private let transferAlert = """
{"items":[{"id":"0a000000-0000-4000-8000-000000000009","alert_type":"station_stock_red","kind":"critical",
 "title_he":"ב-BIG נגמרו גרברות","title_en":"BIG is out of gerberas","body_he":null,"body_en":null,
 "branch":"BIG","url":"/ops","created_at":"2026-10-04T06:20:00Z","products":[],
 "transfer":{"from_branch_id":"\(ControlSample.camp)","from_name":"מחנה 80","to_branch_id":"\(ControlSample.big)",
  "to_name":"BIG","headline_he":"קח 3 זרים ממחנה 80 והעבר ל-BIG","headline_en":"Take 3 bunches from מחנה 80 to BIG",
  "reason":"red","reason_he":"ב-BIG נגמר המלאי של גרברות.","reason_en":"BIG is out of gerberas.","runs_out_in_min":null,
  "unit_he":"זרים","unit_en":"bunches","extra_units":3,"extra_revenue_agorot":9000,"extra_shekels":90,"can_approve":true,
  "lines":[{"product_id":"\(ControlSample.gerbera)","name_he":"גרברות","name_en":"Gerberas","photo_url":null,"price_agorot":3000,
            "quantity":3,"from_left_now":7,"to_left_now":0,"from_left_after":4,"to_left_after":3}],
  "approve":{"from_branch_id":"\(ControlSample.camp)","to_branch_id":"\(ControlSample.big)","done":false,
             "lines":[{"client_uuid":"5c0f5d1e3b7a4f0e9a517d0c2b8e6a11","product_id":"\(ControlSample.gerbera)","quantity":3}]}}}]}
"""

@MainActor
@Suite("Urgent transfer card")
struct UrgentTransferTests {
    @Test func beforeAfterAndTheBatchBody() throws {
        let alert = try #require(try APICoding.decoder().decode(UrgentOut.self, from: Data(transferAlert.utf8)).items.first)
        let tx = try #require(alert.transfer)
        #expect(alert.isCritical)
        #expect(UrgentTransferLogic.itemsLine(tx, locale: .he) == "3 גרברות")
        let before = UrgentTransferLogic.before(tx)
        #expect(before.map(\.from) == [7] && before.map(\.to) == [0])
        let after = UrgentTransferLogic.after(tx)
        #expect(after.map(\.from) == [4] && after.map(\.to) == [3])
        #expect(after.map(\.fromDelta) == [-3] && after.map(\.toDelta) == [3])
        let body = UrgentTransferLogic.batch(tx)
        #expect(body.done == false)
        #expect(body.lines.map(\.clientUuid) == ["5c0f5d1e3b7a4f0e9a517d0c2b8e6a11"])
        var deck = UrgentDeck()
        deck.update([alert])
        let found = deck.focus(from: UUID(uuidString: ControlSample.camp)!, to: UUID(uuidString: ControlSample.big)!)
        #expect(found)
        let reversed = deck.focus(from: UUID(uuidString: ControlSample.big)!, to: UUID(uuidString: ControlSample.camp)!)
        #expect(!reversed)
    }

    @Test func sendThenConfirmArrival() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/ops/notifications/urgent", .json(200, transferAlert))
        t.on("POST", "/v1/stall-ops/transfers/batch", .json(201, "[\(ControlSample.transfer("pending"))]"))
        t.on("POST", "/v1/ops/notifications/0a000000-0000-4000-8000-000000000009/read", .json(204, ""))
        t.on("POST", "/v1/stall-ops/transfers/7f700000-0000-4000-8000-000000000001/complete",
             .json(200, ControlSample.transfer("accepted")))
        let model = UrgentAlertsModel(api: makeClient(t))
        await model.load()
        let alert = try #require(model.current)
        #expect(await model.send(alert))
        let sent = t.requests(to: "/v1/stall-ops/transfers/batch").map(json)
        #expect(sent.first?["done"] as? Bool == false)
        #expect(model.current == nil)
        #expect(model.result?.state == .pending)
        await model.confirmArrival()
        #expect(model.result?.state == .arrived)
        model.closeResult()
        #expect(model.result == nil)
    }
}

@MainActor
@Suite("Till photo links")
struct TillPhotoRefreshTests {
    @Test func aFailedPhotoRefetchesTheCatalogAtMostTwiceAMinute() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/shop/branches", .json(200, Sample.branches))
        t.on("GET", "/v1/pos/catalog", .json(200, Sample.catalog))
        t.on("GET", "/v1/pos/workers", .json(200, "[]"))
        t.on("GET", "/v1/pos/shifts/current", .json(200, "null"))
        let queue = OfflineQueue(storage: MemoryQueueStorage(), cipher: QueueCipher(key: SymmetricKey(size: .bits256)))
        let pos = PosModel(api: makeClient(t), queue: queue, store: MemorySecureStore(), locale: { .he }, now: { fixedNow })
        await pos.load()
        let before = t.requests(to: "/v1/pos/catalog").count
        #expect(await pos.photoFailed())
        #expect(t.requests(to: "/v1/pos/catalog").count == before + 1)
        // The same instant (the clock is fixed): throttled.
        #expect(await pos.photoFailed() == false)
        #expect(t.requests(to: "/v1/pos/catalog").count == before + 1)
        #expect(pos.catalog != nil)
    }
}

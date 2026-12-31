import CryptoKit
import Foundation
import Testing
@testable import EponaKit

// "בקשת מלאי" (`/v1/station/restock`): several products in one request, the same key on a retry
// after going offline, and the sourcing plan the server answers with.

@Suite("Restock request")
@MainActor
struct RestockTests {
    private let stand = "7c000000-0000-4000-8000-000000000001"
    private let rose = UUID(uuidString: "00000000-0000-4000-8000-00000000000b")!
    private let tulip = UUID(uuidString: "00000000-0000-4000-8000-00000000000c")!

    private var options: String {
        """
        {"branch_id": "\(stand)", "branch_name": "דוכן נתניה", "products": [
          {"product_id": "\(rose.uuidString.lowercased())", "name_he": "ורד", "name_en": "Rose", "photo_url": null,
           "price_agorot": 1500, "category": null, "held": 0, "sold_today": 14,
           "nearby_branch_name": "דוכן חדרה", "nearby_km": 12.5, "nearby_spare": 8},
          {"product_id": "\(tulip.uuidString.lowercased())", "name_he": "טוליפ", "name_en": "Tulip", "photo_url": null,
           "price_agorot": 1200, "category": "פרחים", "held": 3, "sold_today": 2}
        ]}
        """
    }

    private var result: String {
        """
        {"from_stands": 8, "from_outside": 12, "requests": [{
          "id": "5a000000-0000-4000-8000-000000000001", "product_id": "\(rose.uuidString.lowercased())", "product_name": "ורד",
          "quantity": 20, "approved_quantity": null, "received_quantity": null, "status": "pending", "note": null,
          "decision_note": null, "worker_id": "6f1d0c4e-2b7a-4d8e-9a1b-3c5d7e9f1a2b", "worker_name": "דנה",
          "branch_id": "\(stand)", "branch_name": "דוכן נתניה", "source_branch_id": null, "day": "2026-11-14",
          "created_at": "2026-11-14T08:00:00Z", "decided_at": null, "received_at": null, "external_quantity": 12,
          "transfers": [{"branch_id": "7c000000-0000-4000-8000-000000000002", "branch_name": "דוכן חדרה", "km": 12.5,
                         "quantity": 8, "transfer_id": "5b000000-0000-4000-8000-000000000001"}]}]}
        """
    }

    private func queue() -> OfflineQueue {
        OfflineQueue(storage: MemoryQueueStorage(), cipher: QueueCipher(key: SymmetricKey(size: .bits256)))
    }

    @Test func quantitiesAreClampedAndOrdered() async {
        let t = MockTransport()
        t.on("GET", "/v1/station/restock", .json(200, options))
        let model = RestockModel(api: makeClient(t), queue: queue())
        await model.load()
        #expect(model.options?.products.count == 2)
        #expect(!model.canSend)
        model.change(tulip, by: 5)
        model.set(rose, 5000)
        #expect(model.quantity(rose) == RestockModel.maxQuantity)
        #expect(model.lines.map(\.productId) == [rose, tulip])
        model.change(tulip, by: -9)
        #expect(model.quantity(tulip) == 0)
        #expect(model.lines.count == 1)
        #expect(RestockModel.clamp(-3) == 0)
        // Ran out today, then the least left, then never held.
        let row = { (name: String, held: Int, sold: Int) in
            RestockProductOut(productId: UUID(), nameHe: name, nameEn: name, held: held, soldToday: sold)
        }
        #expect(RestockModel.ordered([row("a", 0, 0), row("b", 9, 1), row("c", 2, 0), row("d", 0, 3)]).map(\.nameHe) == ["d", "c", "b", "a"])
    }

    @Test func sendsOnceAndKeepsTheKeyOffline() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/station/restock", .json(200, options))
        let q = queue()
        let model = RestockModel(api: makeClient(t), queue: q)
        await model.load()
        model.set(rose, 20)
        model.note = "  לפני הצהריים  "

        t.setOffline(true)
        #expect(await model.send())
        #expect(model.queued)
        #expect(!model.canSend)
        let queued = try #require(await q.all.first)
        #expect(queued.kind == .supply)

        // A new request after the queued one gets a new key; the queued one replays with its own.
        model.reset()
        t.setOffline(false)
        t.on("POST", "/v1/station/restock", .json(201, result))
        model.set(rose, 20)
        #expect(await model.send())
        let body = json(try #require(t.requests(to: "/v1/station/restock").last { $0.httpMethod == "POST" }))
        #expect((body["branch_id"] as? String)?.lowercased() == stand)
        #expect((body["lines"] as? [[String: Any]])?.first?["quantity"] as? Int == 20)
        #expect(body["note"] == nil)
        #expect(body["client_uuid"] as? String != queued.id)
        let out = try #require(model.result)
        #expect(out.fromStands == 8 && out.fromOutside == 12)
        #expect(out.requests.first?.transfers?.first?.branchName == "דוכן חדרה")
        #expect(out.requests.first?.externalQuantity == 12)
        #expect(!model.canSend)
    }

    @Test func noteIsTrimmed() async throws {
        let t = MockTransport()
        t.on("GET", "/v1/station/restock", .json(200, options))
        t.on("POST", "/v1/station/restock", .json(201, result))
        let model = RestockModel(api: makeClient(t), queue: queue())
        await model.load()
        model.set(tulip, 2)
        model.note = "  דחוף  "
        #expect(await model.send())
        let body = json(try #require(t.requests(to: "/v1/station/restock").last { $0.httpMethod == "POST" }))
        #expect(body["note"] as? String == "דחוף")
    }

    @Test func deepLinkOpensRestock() {
        #expect(DeepLink.route(forWebPath: "/station/restock") == .restock)
        #expect(DeepLink.route(forWebPath: "/station/restock").presentation == .push)
    }
}

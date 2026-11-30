import Foundation
@testable import EponaKit

/// A canned API: answers by "METHOD /path" (FIFO per route), records every request, and can play
/// "no network".
final class MockTransport: HTTPTransport, @unchecked Sendable {
    enum Reply {
        case json(Int, String)
        case offline
    }

    private let lock = NSLock()
    private var routes: [String: [Reply]] = [:]
    private var _requests: [URLRequest] = []
    var offline = false

    func on(_ method: String, _ path: String, _ replies: Reply...) {
        lock.withLock { routes["\(method) \(path)", default: []].append(contentsOf: replies) }
    }

    func setOffline(_ value: Bool) { lock.withLock { offline = value } }

    var requests: [URLRequest] { lock.withLock { _requests } }

    func requests(to path: String) -> [URLRequest] {
        requests.filter { $0.url?.path == "/api" + path }
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let reply: Reply? = lock.withLock {
            _requests.append(request)
            if offline { return .offline }
            let path = String((request.url?.path ?? "").dropFirst("/api".count))
            let key = "\(request.httpMethod ?? "GET") \(path)"
            guard var queue = routes[key], !queue.isEmpty else { return nil }
            let first = queue.removeFirst()
            // The last reply repeats (polling screens).
            routes[key] = queue.isEmpty ? [first] : queue
            return first
        }
        switch reply {
        case .offline:
            throw URLError(.notConnectedToInternet)
        case .json(let status, let body):
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            return (Data(body.utf8), response)
        case nil:
            let response = HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!
            return (Data(#"{"type":"urn:epona:problem:not-found","title":"Not found","status":404}"#.utf8), response)
        }
    }
}

func makeClient(_ transport: MockTransport) -> APIClient {
    APIClient(environment: .production, transport: transport)
}

func json(_ request: URLRequest) -> [String: Any] {
    guard let body = request.httpBody,
          let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
    else { return [:] }
    return obj
}

func problem(_ status: Int, _ key: String) -> MockTransport.Reply {
    .json(status, #"{"type":"urn:epona:problem:\#(key)","title":"x","status":\#(status)}"#)
}

/// A fixed instant: 2026-10-04 09:30 in Jerusalem (06:30Z, IDT).
let fixedNow = APIDateTime.parse("2026-10-04T06:30:00Z")!

enum Sample {
    static let ownerMe = """
    {"business":{"id":"6f1d1c1e-0000-4000-8000-000000000001","name":"פרחי השרון","permissions":["chain:read","chain:manage","shop:read","shop:manage","pos:sell","ai:use","settings:manage"],"role":"owner","slug":"flowers"},
     "businesses":[{"id":"6f1d1c1e-0000-4000-8000-000000000001","name":"פרחי השרון","role":"owner","slug":"flowers"},
                   {"id":"6f1d1c1e-0000-4000-8000-000000000002","name":"מאפיית שבת","role":"owner","slug":"bakery"}],
     "mfa":"ok",
     "user":{"email":"dana@example.com","id":"6f1d1c1e-0000-4000-8000-0000000000aa","is_platform_admin":false,"locale":"he","mfa_enabled":true,"mfa_methods":["app","sms"],"mfa_phone_hint":"•••• 4567","name":"דנה"}}
    """

    static func me(mfa: String) -> String {
        ownerMe.replacingOccurrences(of: #""mfa":"ok""#, with: #""mfa":"\#(mfa)""#)
    }

    static let catalog = """
    {"categories":[{"id":"7a000000-0000-4000-8000-000000000001","name_he":"זרים","name_en":"Bouquets"}],
     "day":"2026-10-04",
     "items":[
      {"category_id":"7a000000-0000-4000-8000-000000000001","name_en":"Roses","name_he":"ורדים","options":[
         {"key":"size","name_he":"גודל","required":true,"choices":[{"key":"s","name_he":"קטן","delta_agorot":0},{"key":"l","name_he":"גדול","delta_agorot":2000}]}],
       "photo_url":null,"price_agorot":4500,"product_id":"7b000000-0000-4000-8000-000000000001","remaining":12},
      {"category_id":null,"name_en":"Card","name_he":"כרטיס ברכה","options":[],"photo_url":null,"price_agorot":500,"product_id":"7b000000-0000-4000-8000-000000000002","remaining":null}
     ]}
    """

    static let sale = """
    {"branch_id":"7c000000-0000-4000-8000-000000000001","client_uuid":"sale-x","day":"2026-10-04","discount_agorot":0,"id":"7d000000-0000-4000-8000-000000000001","items":[],"member_id":null,"method":"cash","reward_used":false,"rewards_earned":1,"shift_id":null,"sold_at":"2026-10-04T06:30:00Z","tip_agorot":0,"total_agorot":5000,"voided":false,"worker_id":null}
    """

    static let branches = """
    [{"id":"7c000000-0000-4000-8000-000000000001","name":"הסניף הראשי","is_default":true,"manager_ids":[]}]
    """

    static func order(status: String, number: Int = 12, fulfilment: String = "pickup") -> String {
        """
        {"address":null,"branch_id":"7c000000-0000-4000-8000-000000000001","card_message":null,"city":null,"client_id":null,"courier_worker_id":null,
         "created_at":"2026-10-04T05:00:00.123456Z","customer_name":"יעל","customer_phone":"+972541234567","delivery_fee_agorot":0,"discount_agorot":0,"editable":true,
         "fulfil_date":"2026-10-04","fulfilment":"\(fulfilment)","gift":false,"id":"7e000000-0000-4000-8000-0000000000\(String(format: "%02d", number))",
         "instruments":[],"items":[{"free_quantity":0,"id":"7f000000-0000-4000-8000-000000000001","line_total_agorot":9000,"name":"ורדים","options":[],"options_label_en":"","options_label_he":"","product_id":null,"quantity":2,"unit_price_agorot":4500}],
         "location_address":null,"location_id":null,"location_name_en":null,"location_name_he":null,"marketing_opt_in":false,"notes":null,"number":\(number),
         "payment_method":null,"payment_mode":"later","payment_status":"unpaid","recipient_name":null,"recipient_phone":null,"reward_used":false,"slot_id":null,
         "source":"online","staff_note":null,"status":"\(status)","subtotal_agorot":9000,"timeline":[],"token":"t","total_agorot":9000,"window_end":660,"window_start":600,"zone_id":null,"zone_name_en":null,"zone_name_he":null}
        """
    }
}

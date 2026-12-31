import Foundation
import Observation

/// Payment proof at the till (`docs/runbooks/payment-proof.md`): for the methods the business
/// requires, the till asks for a photo of the customer's confirmation (or of the cash) right
/// after the sale. The photo goes up as raw bytes for the sale's `client_uuid`; with no answer it
/// waits in its own encrypted queue (`proof-queue.sealed`, AES-GCM like the till's) so a large
/// photo never holds up the sales behind it. The background check's result shows as a badge.
@MainActor
@Observable
public final class PaymentProofModel {
    public private(set) var rules: PosProofRulesOut?
    /// The badge per sale (`client_uuid`) this device sent a photo for today.
    public private(set) var badges: [String: ProofBadge] = [:]
    /// The check's last answer per sale (status + reasons), for the till's three checks.
    public private(set) var statuses: [String: ProofStatusOut] = [:]
    public private(set) var pending = 0
    public var problem: APIError?

    private let api: APIClient
    private let queue: OfflineQueue

    public init(api: APIClient, queue: OfflineQueue) {
        self.api = api
        self.queue = queue
    }

    public static func queueID(_ saleUUID: String) -> String { "proof-\(saleUUID)" }

    public func loadRules() async {
        do { rules = try await api.send(API.getPosProofRules()) } catch { /* keep the last rules; the API checks anyway */ }
        await flush()
    }

    public func needsPhoto(_ method: PayMethod, totalAgorot: Int) -> Bool {
        ProofRules.photoRequired(method: method, totalAgorot: totalAgorot, rules: rules)
    }

    /// Sends (or queues) the photo for a sale and returns its badge.
    @discardableResult
    public func attach(
        saleUUID: String, jpeg: Data, source: String = "camera", capturedAt: Date?,
        location: (lat: Double, lng: Double, accuracy: Double)? = nil, branch: UUID? = nil
    ) async -> ProofBadge {
        let endpoint = API.uploadPaymentProof(
            saleUUID: saleUUID, jpeg: jpeg, source: source, capturedAt: capturedAt, location: location, branch: branch)
        let badge: ProofBadge
        switch await Writes.sendOrQueue(api, queue, endpoint, id: Self.queueID(saleUUID), kind: .photo, summary: "proof") {
        case .sent(let status):
            badge = ProofBadge(status.status)
            statuses[saleUUID] = status
        case .queued:
            badge = .queued
        case .refused(let error):
            problem = error
            badge = .refused
        }
        badges[saleUUID] = badge
        pending = await queue.pendingCount
        return badge
    }

    /// The background check's current verdict for a sale.
    @discardableResult
    public func refresh(_ saleUUID: String) async -> ProofBadge? {
        guard badges[saleUUID] != .queued else { return .queued }
        do {
            let status = try await api.send(API.getPosPaymentProof(saleUUID: saleUUID))
            let badge = ProofBadge(status.status)
            badges[saleUUID] = badge
            statuses[saleUUID] = status
            return badge
        } catch {
            return badges[saleUUID]
        }
    }

    /// ✅ the amount matches ✅ no duplicate ✅ the payment was approved, as far as the check got
    /// (all pending while the photo waits in the queue).
    public func checks(_ saleUUID: String) -> ProofChecks {
        ProofChecks.of(badges[saleUUID] == .queued ? nil : statuses[saleUUID])
    }

    /// The check flagged it: the sale is held ("העסקה לא נסגרה. נשלחה התראה למנהל.").
    public func held(_ saleUUID: String) -> Bool { badges[saleUUID] == .flagged }

    /// Polls until the check finishes (or `attempts` run out): the till's badge updates live.
    public func watch(_ saleUUID: String, every interval: Duration = .seconds(2), attempts: Int = 60) async {
        for _ in 0..<attempts {
            if let badge = badges[saleUUID], badge.isFinal { return }
            try? await Task.sleep(for: interval)
            if Task.isCancelled { return }
            if badges[saleUUID] == .queued { await flush() }
            await refresh(saleUUID)
        }
    }

    /// Sends what's waiting; photos that went up move from "queued" to "checking".
    public func flush() async {
        _ = await queue.flush(using: api)
        let kept = await queue.all
        for (sale, badge) in badges where badge == .queued {
            let photo = kept.first { $0.id == Self.queueID(sale) }
            if photo == nil {
                badges[sale] = .checking
            } else if photo?.failure != nil {
                // The server won't take it: the till asks for another photo instead of "waiting".
                badges[sale] = .refused
            }
        }
        pending = await queue.pendingCount
    }
}

/// Pay by QR (`docs/runbooks/payments-israel.md`): the amount is locked on the server, the till
/// shows the PSP page as a QR, the customer pays on their own phone and the till turns "paid"
/// when the PSP's webhook lands (polled every two seconds). No photo is needed.
@MainActor
@Observable
public final class QrCheckoutModel {
    public private(set) var checkout: QrCheckoutOut?
    public private(set) var busy = false
    public var problem: APIError?

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public var status: QrStatus? { checkout?.status }
    public var paid: Bool { checkout?.status == .paid }
    public var payURL: URL? { checkout.flatMap { URL(string: $0.payUrl) } }

    /// Opens the checkout for the cart (idempotent per `client_uuid`).
    public func start(items: [QrItemIn], branch: UUID?, shift: String?, clientUUID: String = ClientUUID.make("sale")) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            checkout = try await api.send(API.createPosQrCheckout(
                QrCheckoutIn(clientUuid: clientUUID, items: items, branchId: branch, shiftUuid: shift)))
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    public func refresh() async {
        guard let id = checkout?.id else { return }
        if let fresh = try? await api.send(API.getPosQrCheckout(id)) { checkout = fresh }
    }

    /// Polls while the checkout is pending.
    public func watch(every interval: Duration = .seconds(2)) async {
        while checkout?.status == .pending, !Task.isCancelled {
            try? await Task.sleep(for: interval)
            if Task.isCancelled { return }
            await refresh()
        }
    }

    /// The customer changed their mind. A payment that still arrives is recorded (the money
    /// came in), as the API does.
    public func cancel() async {
        guard let id = checkout?.id, checkout?.status == .pending else { return }
        do {
            checkout = try await api.send(API.cancelPosQrCheckout(id))
        } catch {
            problem = APIError.from(error)
        }
    }
}

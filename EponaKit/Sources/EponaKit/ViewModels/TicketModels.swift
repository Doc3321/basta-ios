import Foundation
import Observation

// Requests ("בקשות", `app/modules/tickets`, the web's `components/tickets`): the managers'
// inbox, the employee's own list, one request's thread with its actions, and "פתח בקשה".

/// Which side of the requests the screen is: the managers' (`/v1/tickets`) or the employee's
/// (`/v1/station/tickets`).
public enum TicketArea: Sendable, Hashable { case office, station }

/// The inbox (managers) or my requests (employees), with the badge count.
@MainActor
@Observable
public final class TicketListModel {
    public let area: TicketArea
    public private(set) var data: TicketsOut?
    public var problem: APIError?
    public var filter: TicketLogic.InboxFilter = .active
    public var branch: UUID?
    public var kind: TicketKind?

    private let api: APIClient

    public init(api: APIClient, area: TicketArea) {
        self.api = api
        self.area = area
    }

    public func load() async {
        let endpoint = area == .office
            ? API.listTickets(status: filter.status, assignedToMe: filter.assignedToMe, branch: branch, kind: kind)
            : API.listMyTickets()
        let asked = (filter, branch, kind)
        do {
            let out = try await api.send(endpoint)
            guard asked == (filter, branch, kind) else { return }
            data = out
            problem = nil
        } catch {
            guard asked == (filter, branch, kind) else { return }
            problem = APIError.from(error)
        }
    }
}

/// The unread badge (requests with news the person hasn't opened).
@MainActor
@Observable
public final class TicketBadgeModel {
    public private(set) var unread = 0
    private let api: APIClient
    private let area: TicketArea

    public init(api: APIClient, area: TicketArea) {
        self.api = api
        self.area = area
    }

    public func load() async {
        let endpoint = area == .office ? API.countUnreadTickets() : API.countMyUnreadTickets()
        if let out = try? await api.send(endpoint) { unread = out.unread }
    }
}

/// One request: the detail (opening it marks it read), replies, and the actions of its side.
@MainActor
@Observable
public final class TicketDetailModel {
    public let area: TicketArea
    public let ticketID: UUID
    public private(set) var detail: TicketDetailOut?
    public private(set) var busy = false
    public var problem: APIError?
    public var reply = ""
    public var note = ""
    /// Set after a decision or a status change, for a short banner.
    public private(set) var changed = false

    private let api: APIClient
    private var replyUUID = ClientUUID.make("tqm")

    public init(api: APIClient, area: TicketArea, ticketID: UUID) {
        self.api = api
        self.area = area
        self.ticketID = ticketID
    }

    public func load() async {
        let endpoint = area == .office ? API.getTicket(ticketID) : API.getMyTicket(ticketID)
        do {
            detail = try await api.send(endpoint)
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    public var canSend: Bool { !busy && !reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    public func send() async {
        guard canSend else { return }
        let body = TicketMessageIn(clientUuid: replyUUID, body: reply.trimmingCharacters(in: .whitespacesAndNewlines))
        let endpoint = area == .office ? API.replyTicket(ticketID, body) : API.replyMyTicket(ticketID, body)
        await run { try await api.send(endpoint) }
        if problem == nil {
            reply = ""
            replyUUID = ClientUUID.make("tqm")
        }
    }

    /// "אישור" / "דחייה" (managers).
    public func decide(approve: Bool) async {
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        await run { try await api.send(API.decideTicket(ticketID, TicketDecisionIn(approve: approve, note: text.isEmpty ? nil : text))) }
        if problem == nil {
            note = ""
            changed = true
        }
    }

    /// בטיפול / סגור / פתיחה מחדש (managers).
    public func setStatus(_ status: String) async {
        await run { try await api.send(API.updateTicket(ticketID, TicketUpdateIn(status: status))) }
    }

    public func setPriority(_ priority: TicketPriority) async {
        await run { try await api.send(API.updateTicket(ticketID, TicketUpdateIn(priority: priority))) }
    }

    public func assign(_ user: UUID?) async {
        let body = user.map { TicketUpdateIn(assigneeUserId: $0) } ?? TicketUpdateIn(unassign: true)
        await run { try await api.send(API.updateTicket(ticketID, body)) }
    }

    /// The employee withdraws their own request.
    public func withdraw() async {
        await run { try await api.send(API.closeMyTicket(ticketID)) }
    }

    private func run(_ call: () async throws -> TicketDetailOut) async {
        busy = true
        defer { busy = false }
        do {
            detail = try await call()
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }
}

/// "פתח בקשה" (employees): the kind, then only that kind's fields.
@MainActor
@Observable
public final class NewTicketModel {
    public var kind: TicketKind?
    public var title = ""
    public var body = ""
    public var urgent = false
    public var product: UUID?
    /// `count` | `waste` | `returned`.
    public var mode = "count"
    public var quantity = 0
    public var reason: String?
    public private(set) var products: [StationProductOut] = []
    public private(set) var busy = false
    public var problem: APIError?
    public private(set) var opened: TicketDetailOut?

    private let api: APIClient
    private let clientUUID = ClientUUID.make("tq")

    public init(api: APIClient, kind: TicketKind? = nil) {
        self.api = api
        self.kind = kind
    }

    /// The products on my station (for stock and restock requests).
    public func loadProducts() async {
        if let station = try? await api.send(API.getMyStation()) { products = station.products }
    }

    public var blocked: TicketLogic.FormProblem? {
        guard let kind else { return .text }
        return TicketLogic.formProblem(kind: kind, title: title, body: body, product: product, mode: mode,
                                       quantity: quantity, reason: reason)
    }

    public func send() async {
        guard let kind, blocked == nil, !busy else { return }
        busy = true
        defer { busy = false }
        var stock: TicketStockIn?
        var restock: TicketRestockIn?
        if let product, kind == .stockEdit {
            stock = TicketStockIn(productId: product, mode: mode, quantity: max(quantity, 0),
                                  reason: mode == "waste" ? reason : nil)
        }
        if let product, kind == .restock {
            restock = TicketRestockIn(productId: product, quantity: max(quantity, 1))
        }
        do {
            opened = try await api.send(API.openTicket(TicketIn(
                clientUuid: clientUUID, kind: kind,
                title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                body: body.trimmingCharacters(in: .whitespacesAndNewlines),
                priority: urgent ? .urgent : .normal, stock: stock, restock: restock)))
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }
}

import Foundation

extension API {
    // MARK: requests ("בקשות", `app/modules/tickets`, `Models/Tickets.swift`)

    /// The inbox (`ops:manage` or `staff:manage`, my stands): `status` is `active` (default),
    /// `decided`, `all`, or one status; `assigned=me` for mine.
    public static func listTickets(status: String = "active", assignedToMe: Bool = false,
                                   branch: UUID? = nil, kind: TicketKind? = nil) -> Endpoint<TicketsOut> {
        .init(.get, "/v1/tickets", query: [
            q("status", status),
            assignedToMe ? URLQueryItem(name: "assigned", value: "me") : nil,
            q("branch_id", branch?.uuidString.lowercased()),
            q("kind", kind?.rawValue),
        ].compactMap { $0 })
    }
    /// The managers' badge.
    public static func countUnreadTickets() -> Endpoint<TicketUnreadOut> { .init(.get, "/v1/tickets/unread") }
    /// One request in full (marks it read).
    public static func getTicket(_ ticket: UUID) -> Endpoint<TicketDetailOut> {
        .init(.get, "/v1/tickets/\(id(ticket))")
    }
    /// A reply to the employee (an open request becomes בטיפול). 201.
    public static func replyTicket(_ ticket: UUID, _ body: TicketMessageIn) -> Endpoint<TicketDetailOut> {
        .json(.post, "/v1/tickets/\(id(ticket))/messages", body)
    }
    /// Status, priority, who handles it (audited). 409 `ticket-decided`.
    public static func updateTicket(_ ticket: UUID, _ body: TicketUpdateIn) -> Endpoint<TicketDetailOut> {
        .json(.patch, "/v1/tickets/\(id(ticket))", body)
    }
    /// "אישור" / "דחייה": linked requests through their existing decision (stock, money and the
    /// audit follow). 409 `ticket-decided`, 403 `ticket-decide-forbidden`.
    public static func decideTicket(_ ticket: UUID, _ body: TicketDecisionIn) -> Endpoint<TicketDetailOut> {
        .json(.post, "/v1/tickets/\(id(ticket))/decide", body)
    }

    /// The employee's own requests (`station:self`).
    public static func listMyTickets() -> Endpoint<TicketsOut> { .init(.get, "/v1/station/tickets") }
    public static func countMyUnreadTickets() -> Endpoint<TicketUnreadOut> {
        .init(.get, "/v1/station/tickets/unread")
    }
    public static func getMyTicket(_ ticket: UUID) -> Endpoint<TicketDetailOut> {
        .init(.get, "/v1/station/tickets/\(id(ticket))")
    }
    /// "פתח בקשה" (201, idempotent by `client_uuid`).
    public static func openTicket(_ body: TicketIn) -> Endpoint<TicketDetailOut> {
        .json(.post, "/v1/station/tickets", body)
    }
    public static func replyMyTicket(_ ticket: UUID, _ body: TicketMessageIn) -> Endpoint<TicketDetailOut> {
        .json(.post, "/v1/station/tickets/\(id(ticket))/messages", body)
    }
    /// Withdraw (409 `ticket-not-closable` while its linked row waits for a manager).
    public static func closeMyTicket(_ ticket: UUID) -> Endpoint<TicketDetailOut> {
        .init(.post, "/v1/station/tickets/\(id(ticket))/close")
    }
}

import Foundation

// Requests ("בקשות"): the screens' pure helpers, mirroring `components/tickets/logic.ts`. The
// rules live in the API (`app/modules/tickets/logic.py`); these only pick tones and check what
// a new request still needs before it is sent.

public enum TicketTone: Sendable, Hashable { case neutral, success, warning, danger, info }

public enum TicketLogic {
    public static func tone(_ status: TicketStatus) -> TicketTone {
        switch status {
        case .open: .warning
        case .inProgress: .info
        case .approved: .success
        case .rejected: .danger
        case .closed: .neutral
        }
    }

    public static func isActive(_ status: TicketStatus) -> Bool {
        status == .open || status == .inProgress
    }

    /// The inbox filters → the list query (`GET /v1/tickets`).
    public enum InboxFilter: String, Sendable, CaseIterable, Hashable {
        case active, mine, decided, all

        public var status: String { self == .mine ? "active" : rawValue }
        public var assignedToMe: Bool { self == .mine }
    }

    public static let wasteReasons = ["wilted", "broken", "damaged", "stolen", "other"]

    public enum FormProblem: Sendable, Hashable { case text, product, quantity, reason }

    /// What still blocks sending a new request (the API checks the same and more).
    public static func formProblem(
        kind: TicketKind, title: String, body: String, product: UUID?, mode: String, quantity: Int,
        reason: String?
    ) -> FormProblem? {
        let words = body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? title.trimmingCharacters(in: .whitespacesAndNewlines)
            : body.trimmingCharacters(in: .whitespacesAndNewlines)
        switch kind {
        case .stockEdit:
            if product == nil { return .product }
            if mode != "count" && quantity < 1 { return .quantity }
            if mode == "waste" && (reason ?? "").isEmpty { return .reason }
            return nil
        case .restock:
            if product == nil { return .product }
            return quantity < 1 ? .quantity : nil
        case .saleEdit, .shift, .other:
            return words.count < 3 ? .text : nil
        }
    }
}

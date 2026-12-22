import Foundation

// The transfer alert card ("המלצת העברה", the web's `control/TransferAlert.tsx` and
// `TransferAlertPopup.tsx`): which suggestion a new bell entry is about, what "בוצע" sends, and
// both stands' stock before and after it. Pure; the screens only lay it out.
public enum TransferAlert {
    /// The bell entry's link for a transfer suggestion (`stall_ops/transfer_alerts.py`).
    public static let url = "/ops/transfers"

    /// One product type of the card and the stock table: each stand's count and the change "בוצע"
    /// made (0 before it; −quantity at the sender, +quantity at the receiver after it).
    public struct Row: Sendable, Hashable, Identifiable {
        public let line: TransferLineOut
        public let from: Int
        public let to: Int
        public let fromDelta: Int
        public let toDelta: Int
        public var id: UUID { line.productId }
    }

    /// The bell's title names both stands ("המלצת העברה: מחנה 80 ← BIG").
    public static func matches(_ title: String, _ s: StandTransferSuggestionOut) -> Bool {
        let from = s.fromName.trimmingCharacters(in: .whitespaces)
        let to = s.toName.trimmingCharacters(in: .whitespaces)
        guard !from.isEmpty, !to.isEmpty else { return false }
        return title.contains(from) && title.contains(to)
    }

    /// Unread transfer entries of the bell (the link is `/ops/transfers`).
    public static func alerts(_ items: [NotificationOut]) -> [NotificationOut] {
        items.filter { !$0.read && $0.url == url }
    }

    /// The suggestion the newest matching unread entry is about (nil: none, or the suggestion is
    /// gone from the control center already).
    public static func pick(
        _ notifications: [NotificationOut], suggestions: [StandTransferSuggestionOut], closed: Set<UUID> = []
    ) -> StandTransferSuggestionOut? {
        for n in alerts(notifications) where !closed.contains(n.id) {
            if let s = suggestions.first(where: { matches(n.titleHe, $0) }) { return s }
        }
        return nil
    }

    /// The bell entries this suggestion answers (marked read when the card closes).
    public static func notifications(for s: StandTransferSuggestionOut, in items: [NotificationOut]) -> [UUID] {
        alerts(items).filter { matches($0.titleHe, s) }.map(\.id)
    }

    /// "בוצע": every product at its suggested quantity, already moved, one client uuid per
    /// product (the caller keeps them, so a retry returns the same transfers).
    public static func batch(_ s: StandTransferSuggestionOut, clientUUIDs: [UUID: String]) -> StandTransferBatchIn {
        StandTransferBatchIn(
            fromBranchId: s.fromBranchId, toBranchId: s.toBranchId,
            lines: s.items.map { l in
                StandTransferBatchLineIn(
                    clientUuid: clientUUIDs[l.productId] ?? ClientUUID.make("stx"),
                    productId: l.productId,
                    quantity: max(1, l.quantity))
            },
            done: true)
    }

    /// "בוצע" counts only when the API recorded every product as arrived.
    public static func allArrived(_ made: [StandTransferOut], products: [UUID]) -> Bool {
        let arrived = Set(made.filter { $0.status == .accepted }.map(\.productId))
        return !products.isEmpty && products.allSatisfy { arrived.contains($0) }
    }

    /// New uuids for the products whose transfer had been closed (cancelled, undone, expired).
    public static func renewed(_ made: [StandTransferOut]) -> [UUID: String] {
        Dictionary(
            made.filter { $0.status != .accepted }.map { ($0.productId, ClientUUID.make("stx")) },
            uniquingKeysWith: { a, _ in a })
    }

    /// "לא כל ההעברה נרשמה": shown instead of a success.
    public static let incomplete = APIError.problem(
        Problem(type: "urn:epona:problem:transfer-incomplete", title: "", status: 409))

    /// A fresh client uuid per product of the suggestion.
    public static func clientUUIDs(_ s: StandTransferSuggestionOut) -> [UUID: String] {
        Dictionary(s.items.map { ($0.productId, ClientUUID.make("stx")) }, uniquingKeysWith: { a, _ in a })
    }

    /// "המלאי עכשיו": both stands' stock of these products now.
    public static func before(_ s: StandTransferSuggestionOut) -> [Row] {
        s.items.map { Row(line: $0, from: max($0.sourceLeft, 0), to: max($0.receiverLeft, 0), fromDelta: 0, toDelta: 0) }
    }

    /// "המלאי אחרי ההעברה": the sender less the quantity (never below zero), the receiver plus it.
    public static func after(_ s: StandTransferSuggestionOut) -> [Row] {
        s.items.map { l in
            let q = max(1, l.quantity)
            return Row(
                line: l, from: max(l.sourceLeft - q, 0), to: max(l.receiverLeft, 0) + q,
                fromDelta: -q, toDelta: q)
        }
    }
}

import Foundation

// The big red alert (`GET /v1/ops/notifications/urgent`, the web's `ops/UrgentAlerts.tsx`):
// which unread critical alert the banner shows, "1 מתוך N", "להתראה הבאה", and when a poll
// brought one not seen before (one haptic per new alert). Pure; unit-tested in `UrgentTests`.

public struct UrgentDeck: Sendable, Hashable {
    public private(set) var items: [UrgentAlertOut] = []
    public private(set) var index = 0
    /// Every alert id this screen has already announced (vibrated for).
    public private(set) var seen: Set<UUID> = []
    /// Counts the polls that brought at least one alert not seen before: the haptic's trigger.
    public private(set) var arrivals = 0

    public init() {}

    /// The alert on screen, nil when there is none.
    public var current: UrgentAlertOut? {
        items.isEmpty ? nil : items[min(index, items.count - 1)]
    }

    /// "{position} מתוך {total}", 1-based.
    public var position: Int { items.isEmpty ? 0 : min(index, items.count - 1) + 1 }
    public var total: Int { items.count }
    /// "1 מתוך N" and "להתראה הבאה" show only with more than one alert.
    public var hasMore: Bool { items.count > 1 }

    /// A fresh poll. The alert on screen stays on screen while it's still unread (a new one
    /// arriving doesn't jump the banner); otherwise the first one shows. Returns whether the
    /// poll brought an alert not seen before.
    @discardableResult
    public mutating func update(_ new: [UrgentAlertOut]) -> Bool {
        let shown = current?.id
        items = new
        if let shown, let i = new.firstIndex(where: { $0.id == shown }) {
            index = i
        } else {
            index = 0
        }
        let fresh = new.map(\.id).filter { !seen.contains($0) }
        seen.formUnion(fresh)
        if !fresh.isEmpty { arrivals += 1 }
        return !fresh.isEmpty
    }

    /// "להתראה הבאה": the next one, round to the first after the last.
    public mutating func next() {
        guard items.count > 1 else { return }
        index = (min(index, items.count - 1) + 1) % items.count
    }

    /// "ראיתי" / "לטפל עכשיו": the alert leaves the deck at once (marked read on the server);
    /// the one after it shows, or the first when it was the last.
    public mutating func remove(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        let at = min(index, items.count - 1)
        items.remove(at: i)
        if items.isEmpty {
            index = 0
        } else if i < at {
            index = at - 1
        } else if at >= items.count {
            index = 0
        } else {
            index = at
        }
    }

    /// A transfer suggestion's link (`/ops/transfers?from=<id>&to=<id>`, its push and bell entry):
    /// that pair's card shows. False when no alert carries it (the deck stays as it was).
    @discardableResult
    public mutating func focus(from: UUID, to: UUID) -> Bool {
        guard let i = items.firstIndex(where: { $0.transfer?.fromBranchId == from && $0.transfer?.toBranchId == to })
        else { return false }
        index = i
        return true
    }
}

// The urgent alert's transfer card (`UrgentAlertOut.transfer`, the web's `ops/urgent-logic.ts`):
// the "2 חמניות + 1 זר ורוד" line, both stands' counts before and after with the change, what
// "בצע" sends and whether the transfer has arrived. Pure; unit-tested in `UrgentTests`.
public enum UrgentTransferLogic {
    /// One product in the two stand columns: each stand's count and its change (0 before).
    public struct Row: Sendable, Hashable, Identifiable {
        public let line: UrgentTransferLineOut
        public let from: Int
        public let to: Int
        public let fromDelta: Int
        public let toDelta: Int
        public var id: UUID { line.productId }
    }

    /// Where the created transfers stand.
    public enum State: Sendable, Hashable { case pending, arrived, closed }

    /// "2 חמניות + 1 זר ורוד".
    public static func itemsLine(_ tx: UrgentTransferOut, locale: AppLocale) -> String {
        tx.lines.map { "\($0.quantity) \($0.name(locale))" }.joined(separator: " + ")
    }

    /// "מלאי נוכחי לפני העברה".
    public static func before(_ tx: UrgentTransferOut) -> [Row] {
        tx.lines.map { Row(line: $0, from: max($0.fromLeftNow, 0), to: max($0.toLeftNow, 0), fromDelta: 0, toDelta: 0) }
    }

    /// Each stand once the transfer arrives, with the change.
    public static func after(_ tx: UrgentTransferOut) -> [Row] {
        tx.lines.map { l in
            let from = max(l.fromLeftAfter, 0)
            let to = max(l.toLeftAfter, 0)
            return Row(
                line: l, from: from, to: to,
                fromDelta: from - max(l.fromLeftNow, 0), toDelta: to - max(l.toLeftNow, 0))
        }
    }

    /// "בצע": the server's body as is (pending until the receiving stand accepts).
    public static func batch(_ tx: UrgentTransferOut) -> StandTransferBatchIn {
        StandTransferBatchIn(
            fromBranchId: tx.approve.fromBranchId,
            toBranchId: tx.approve.toBranchId,
            lines: tx.approve.lines.map {
                StandTransferBatchLineIn(clientUuid: $0.clientUuid, productId: $0.productId, quantity: $0.quantity)
            },
            done: tx.approve.done ?? false)
    }

    /// `arrived` once every transfer is accepted, `closed` when any ended without arriving,
    /// else `pending` ("נשלחה לדוכן — ממתינה לאישור קבלה").
    public static func state(_ made: [StandTransferOut]) -> State {
        if made.isEmpty { return .pending }
        if made.allSatisfy({ $0.status == .accepted }) { return .arrived }
        if made.contains(where: { [StandTransferStatus.declined, .cancelled, .expired, .ignored].contains($0.status) }) {
            return .closed
        }
        return .pending
    }
}

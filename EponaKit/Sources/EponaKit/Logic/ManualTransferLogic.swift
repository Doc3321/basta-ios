import Foundation

/// Manual transfers between stands ("העברת זרים"): the live before → after and why "העבר" can't
/// be sent yet. Pure; mirrors the web's `components/control/manual-transfer-logic.ts` (the API's
/// `stall_ops/manual_transfer_logic.py` recomputes everything on send).
public enum ManualTransferLogic {
    /// What a stand holds of a product now (0 when none).
    public static func left(_ stand: ManualStandOut?, _ product: UUID) -> Int {
        max(stand?.stock.first { $0.productId == product }?.left ?? 0, 0)
    }

    /// A stepper's value kept within 0…max.
    public static func clamp(_ value: Int, max upper: Int) -> Int {
        Swift.min(Swift.max(value, 0), Swift.max(upper, 0))
    }

    /// The products the sending stand holds, in the catalog's order.
    public static func movable(_ setup: ManualTransferSetupOut?, from: ManualStandOut?) -> [ManualProductOut] {
        guard let setup, let from else { return [] }
        return setup.products.filter { left(from, $0.productId) > 0 }
    }

    public struct After: Hashable, Sendable {
        public let productId: UUID
        public let quantity: Int
        public let fromBefore: Int
        public let fromAfter: Int
        public let toBefore: Int
        public let toAfter: Int
    }

    /// Each chosen product's stand totals before and after (the sender never below 0).
    public static func after(from: ManualStandOut?, to: ManualStandOut?, quantities: [UUID: Int],
                             order: [UUID]) -> [After] {
        order.compactMap { id in
            let asked = quantities[id] ?? 0
            guard asked > 0 else { return nil }
            let fb = left(from, id)
            let tb = left(to, id)
            let q = Swift.min(asked, fb)
            return After(productId: id, quantity: asked, fromBefore: fb, fromAfter: fb - q,
                         toBefore: tb, toAfter: tb + q)
        }
    }

    public static func total(_ quantities: [UUID: Int]) -> Int {
        quantities.values.reduce(0) { $0 + Swift.max($1, 0) }
    }

    /// The choice brought back within what the sending stand holds now.
    public static func clampAll(_ quantities: [UUID: Int], from: ManualStandOut?) -> [UUID: Int] {
        var out: [UUID: Int] = [:]
        for (id, q) in quantities {
            let c = clamp(q, max: left(from, id))
            if c > 0 { out[id] = c }
        }
        return out
    }

    public static func lines(_ quantities: [UUID: Int], order: [UUID]) -> [ManualTransferLineIn] {
        order.compactMap { id in
            let q = quantities[id] ?? 0
            return q > 0 ? ManualTransferLineIn(productId: id, quantity: q) : nil
        }
    }

    /// The receiving stand's day is closed for whoever would receive.
    public static func toClosed(_ to: ManualStandOut?, receiver: ManualReceiverOut?) -> Bool {
        guard let to else { return false }
        if let receiver { return receiver.closed }
        return !to.locks.isEmpty
    }

    public enum Blocker: String, Sendable, CaseIterable {
        case pickFrom, pickTo, same, fromClosed, toClosed, noReceiver, noQty, over
    }

    /// Why "העבר" can't be sent yet (nil when it can); closed days first.
    public static func blocker(from: ManualStandOut?, to: ManualStandOut?, receiver: ManualReceiverOut?,
                               quantities: [UUID: Int]) -> Blocker? {
        guard let from else { return .pickFrom }
        guard let to else { return .pickTo }
        if from.branchId == to.branchId { return .same }
        if from.closedFrom { return .fromClosed }
        if toClosed(to, receiver: receiver) { return .toClosed }
        if receiver == nil { return .noReceiver }
        if total(quantities) == 0 { return .noQty }
        if quantities.contains(where: { $0.value > left(from, $0.key) }) { return .over }
        return nil
    }

    /// The locks to reopen before sending: the sending stand's and the receiver's, each once.
    public static func locksToReopen(from: ManualStandOut?, to: ManualStandOut?,
                                     receiver: ManualReceiverOut?) -> [DayLockOut] {
        var out: [DayLockOut] = []
        func add(_ locks: [DayLockOut]) {
            for l in locks where !out.contains(where: { $0.id == l.id }) { out.append(l) }
        }
        if let from, from.closedFrom { add(from.locks.filter { $0.closedBy != .station }) }
        if let to, toClosed(to, receiver: receiver) { add(to.locks) }
        return out
    }

    /// The receiver for the destination: the one picked, else the stand's default.
    public static func receiver(_ to: ManualStandOut?, picked: UUID?) -> ManualReceiverOut? {
        guard let to else { return nil }
        if let picked { return to.receivers.first { $0.workerId == picked } }
        return to.receiver
    }
}

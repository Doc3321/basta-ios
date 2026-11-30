import Foundation
import Testing
@testable import EponaKit

// "העברת זרים": the live before → after and why "העבר" can't be sent yet, mirroring the web's
// `manual-transfer-logic.test.ts`.

@Suite("Manual transfers")
struct ManualTransferTests {
    private let rose = UUID()
    private let tulip = UUID()
    private let lily = UUID()
    private let dana = ManualReceiverOut(workerId: UUID(), name: "דנה", number: 3, onShift: true, left: 34)

    private func stand(_ name: String, _ stock: [UUID: Int], closedFrom: Bool = false,
                       receiver: ManualReceiverOut? = nil, locks: [DayLockOut] = []) -> ManualStandOut {
        ManualStandOut(branchId: UUID(), name: name, left: stock.values.reduce(0, +),
                       stock: stock.map { ManualStockOut(productId: $0.key, left: $0.value) },
                       closedFrom: closedFrom, receiver: receiver, receivers: receiver.map { [$0] } ?? [],
                       locks: locks)
    }

    @Test func holdsAndClamps() {
        let hadera = stand("חדרה", [rose: 30, tulip: 4], receiver: dana)
        #expect(ManualTransferLogic.left(hadera, rose) == 30)
        #expect(ManualTransferLogic.left(hadera, lily) == 0)
        #expect(ManualTransferLogic.clamp(40, max: 30) == 30)
        #expect(ManualTransferLogic.clamp(-1, max: 30) == 0)
        #expect(ManualTransferLogic.clampAll([rose: 40, lily: 2, tulip: 1], from: hadera) == [rose: 30, tulip: 1])
        let setup = ManualTransferSetupOut(
            day: LocalDate(year: 2026, month: 10, day: 9), stands: [hadera],
            products: [ManualProductOut(productId: tulip, nameHe: "טוליפ"),
                       ManualProductOut(productId: rose, nameHe: "ורד"),
                       ManualProductOut(productId: lily, nameHe: "שושן")])
        #expect(ManualTransferLogic.movable(setup, from: hadera).map(\.productId) == [tulip, rose])
    }

    @Test func beforeAndAfter() {
        let hadera = stand("חדרה", [rose: 30], receiver: dana)
        let main = stand("ראשי", [rose: 3], receiver: dana)
        let after = ManualTransferLogic.after(from: hadera, to: main, quantities: [rose: 5, tulip: 0],
                                              order: [tulip, rose])
        #expect(after == [ManualTransferLogic.After(productId: rose, quantity: 5, fromBefore: 30, fromAfter: 25,
                                                    toBefore: 3, toAfter: 8)])
        #expect(ManualTransferLogic.total([rose: 5, tulip: 2]) == 7)
        #expect(ManualTransferLogic.lines([rose: 5, tulip: 0], order: [tulip, rose])
            == [ManualTransferLineIn(productId: rose, quantity: 5)])
    }

    @Test func blockersClosedDaysFirst() {
        let hadera = stand("חדרה", [rose: 30], receiver: dana)
        let main = stand("ראשי", [rose: 3], receiver: dana)
        #expect(ManualTransferLogic.blocker(from: nil, to: main, receiver: dana, quantities: [:]) == .pickFrom)
        #expect(ManualTransferLogic.blocker(from: hadera, to: nil, receiver: dana, quantities: [:]) == .pickTo)
        #expect(ManualTransferLogic.blocker(from: hadera, to: hadera, receiver: dana, quantities: [rose: 1]) == .same)
        #expect(ManualTransferLogic.blocker(from: hadera, to: main, receiver: nil, quantities: [rose: 1]) == .noReceiver)
        #expect(ManualTransferLogic.blocker(from: hadera, to: main, receiver: dana, quantities: [:]) == .noQty)
        #expect(ManualTransferLogic.blocker(from: hadera, to: main, receiver: dana, quantities: [rose: 31]) == .over)
        #expect(ManualTransferLogic.blocker(from: hadera, to: main, receiver: dana, quantities: [rose: 5]) == nil)

        let lock = DayLockOut(canReopen: true, closedAt: Date(), closedBy: .stand, closerName: "דנה", id: UUID())
        let closedDana = ManualReceiverOut(workerId: dana.workerId, name: "דנה", closed: true)
        let closedMain = stand("ראשי", [rose: 3], receiver: closedDana, locks: [lock])
        #expect(ManualTransferLogic.blocker(from: hadera, to: closedMain, receiver: closedDana,
                                            quantities: [rose: 5]) == .toClosed)
        let closedFrom = stand("חדרה", [rose: 30], closedFrom: true, receiver: dana, locks: [lock])
        #expect(ManualTransferLogic.blocker(from: closedFrom, to: main, receiver: dana, quantities: [rose: 5]) == .fromClosed)
        #expect(ManualTransferLogic.locksToReopen(from: closedFrom, to: closedMain, receiver: closedDana) == [lock])
        #expect(ManualTransferLogic.locksToReopen(from: hadera, to: main, receiver: dana).isEmpty)
    }

    @Test func receiver() {
        let main = stand("ראשי", [rose: 3], receiver: dana)
        #expect(ManualTransferLogic.receiver(main, picked: nil) == dana)
        #expect(ManualTransferLogic.receiver(main, picked: dana.workerId) == dana)
        #expect(ManualTransferLogic.receiver(main, picked: UUID()) == nil)
        #expect(ManualTransferLogic.receiver(nil, picked: nil) == nil)
    }
}

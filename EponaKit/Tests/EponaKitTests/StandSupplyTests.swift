import Foundation
import Testing
@testable import EponaKit

/// The stand supply screen's pure helpers (mirrors `stand-supply-logic.test.ts`).
struct StandSupplyTests {
    @Test func signsMovementsByKind() {
        #expect(StandSupplyLogic.sign("issued") == 1)
        #expect(StandSupplyLogic.sign("transfer_in") == 1)
        #expect(StandSupplyLogic.sign("waste") == -1)
        #expect(StandSupplyLogic.sign("transfer_out") == -1)
        #expect(StandSupplyLogic.sign("counted") == 0)
        #expect(StandSupplyLogic.signed(kind: "returned", quantity: 2) == -2)
        #expect(StandSupplyLogic.signed(kind: "received", quantity: 3) == 3)
        #expect(StandSupplyLogic.signed(kind: "counted", quantity: 7) == 7)
    }

    @Test func breakdownKeepsNonZeroPartsInOrder() {
        let parts = StandSupplyLogic.breakdown([("issued", 30), ("received", 0), ("sold", 10), ("waste", 1)])
        #expect(parts.map(\.kind) == ["issued", "sold", "waste"])
        #expect(parts.map(\.quantity) == [30, 10, 1])
        #expect(StandSupplyLogic.maxOut(0) == 1)
        #expect(StandSupplyLogic.maxOut(7) == 7)
    }

    @Test func picksWhomToGiveStockTo() throws {
        let json = """
        [{"worker_id": "00000000-0000-0000-0000-00000000000a", "name": "א", "on_shift": false, "has_station": false},
         {"worker_id": "00000000-0000-0000-0000-00000000000b", "name": "ב", "on_shift": false, "has_station": true},
         {"worker_id": "00000000-0000-0000-0000-00000000000c", "name": "ג", "on_shift": true, "has_station": true}]
        """
        let workers = try APICoding.decoder().decode([StandSupplyWorkerOut].self, from: Data(json.utf8))
        let b = UUID(uuidString: "00000000-0000-0000-0000-00000000000b")
        #expect(StandSupplyLogic.pickWorker(workers, preferred: b)?.name == "ב")
        #expect(StandSupplyLogic.pickWorker(workers, preferred: nil)?.name == "ג")
        #expect(StandSupplyLogic.pickWorker(Array(workers.prefix(2)), preferred: nil)?.name == "ב")
        #expect(StandSupplyLogic.pickWorker([], preferred: nil) == nil)
    }

    @Test func correctionSendsOnlyChangedLines() throws {
        let json = """
        [{"product_id": "00000000-0000-0000-0000-00000000000a", "name_he": "ורד", "name_en": "Rose", "left": 5, "allocated": 10},
         {"product_id": "00000000-0000-0000-0000-00000000000b", "name_he": "חמנית", "name_en": "", "left": 3, "allocated": 4}]
        """
        let holdings = try APICoding.decoder().decode([StandSupplyHoldingOut].self, from: Data(json.utf8))
        let a = try #require(UUID(uuidString: "00000000-0000-0000-0000-00000000000a"))
        let b = try #require(UUID(uuidString: "00000000-0000-0000-0000-00000000000b"))
        #expect(StandSupplyLogic.correctionLines(holdings, counts: [:]).isEmpty)
        #expect(StandSupplyLogic.correctionLines(holdings, counts: [a: 5]).isEmpty)
        let lines = StandSupplyLogic.correctionLines(holdings, counts: [a: 5, b: 0])
        #expect(lines == [CorrectLineIn(productId: b, left: 0)])
    }

    @Test func standWorkersAddAndRemoveOnlyThisStand() throws {
        let here = try #require(UUID(uuidString: "00000000-0000-0000-0000-0000000000a1"))
        let other = try #require(UUID(uuidString: "00000000-0000-0000-0000-0000000000a2"))
        #expect(StandWorkers.standsWith([other], branch: here, on: true) == [other, here])
        #expect(StandWorkers.standsWith([here, other], branch: here, on: true) == [other, here])
        #expect(StandWorkers.standsWith([here, other], branch: here, on: false) == [other])
        #expect(StandWorkers.standsWith([], branch: here, on: false).isEmpty)
        let json = """
        [{"id": "00000000-0000-0000-0000-00000000000a", "name": "דנה", "active": true, "has_pin": true, "on_shift": false,
          "branch_ids": ["00000000-0000-0000-0000-0000000000a1"], "number": 1, "phone": null},
         {"id": "00000000-0000-0000-0000-00000000000b", "name": "יוסי", "active": true, "has_pin": true, "on_shift": false,
          "branch_ids": ["00000000-0000-0000-0000-0000000000a2"], "number": 2, "phone": null},
         {"id": "00000000-0000-0000-0000-00000000000c", "name": "רון", "active": false, "has_pin": false, "on_shift": false,
          "branch_ids": ["00000000-0000-0000-0000-0000000000a1"], "number": 3, "phone": null},
         {"id": "00000000-0000-0000-0000-00000000000d", "name": "מאיה", "active": false, "has_pin": false, "on_shift": false,
          "branch_ids": [], "number": 4, "phone": null},
         {"id": "00000000-0000-0000-0000-00000000000e", "name": "טל", "active": true, "has_pin": false, "on_shift": false,
          "branch_ids": [], "number": 5, "phone": null}]
        """
        let workers = try APICoding.decoder().decode([ShopWorkerOut].self, from: Data(json.utf8))
        #expect(StandWorkers.assigned(workers, branch: here).map(\.name) == ["דנה", "רון"])
        #expect(StandWorkers.assignable(workers, branch: here).map(\.name) == ["יוסי", "טל"])
    }

    @Test func standResetFillsServerDefaults() throws {
        let empty = try APICoding.decoder().decode(StandResetOut.self, from: Data("{}".utf8))
        #expect(empty.settings == StandResetIO(mode: .off, weekday: 0, hour: 5))
        let weekly = try APICoding.decoder().decode(
            StandResetOut.self, from: Data(#"{"mode": "weekly", "weekday": 4, "hour": 22, "last_at": null}"#.utf8))
        #expect(weekly.settings == StandResetIO(mode: .weekly, weekday: 4, hour: 22))
    }
}

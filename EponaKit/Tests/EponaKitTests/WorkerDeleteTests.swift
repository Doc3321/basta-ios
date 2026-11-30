import Foundation
import Testing
@testable import EponaKit

/// Deleting a worker from their screen: a forgotten open shift and stock still on their station
/// are offered as one-tap fixes (the same DELETE with `close_shift` / `take_back`), never a
/// dead end; any other refusal stays the admin problem.
@MainActor
struct WorkerDeleteTests {
    static let worker = UUID(uuidString: "7c000000-0000-4000-8000-000000000001")!
    static let path = "/v1/stall-ops/workers/7c000000-0000-4000-8000-000000000001"

    static func problem(_ key: String) -> MockTransport.Reply {
        .json(409, #"{"type":"urn:epona:problem:\#(key)","title":"Conflict","status":409}"#)
    }

    @Test func refusalsBecomeFixesThatAreSentTogether() async {
        let t = MockTransport()
        t.on(
            "DELETE", Self.path, Self.problem("worker-on-shift"), Self.problem("worker-holds-stock"),
            .json(200, #"{"worker_id":"7c000000-0000-4000-8000-000000000001","archived":true}"#))
        let model = EmployeeDetailModel(api: makeClient(t), workerID: Self.worker)

        #expect(await model.deleteWorker() == nil)
        #expect(model.deleteFix == .closeShift)
        #expect(model.adminProblem == nil)

        #expect(await model.deleteWorker(adding: .closeShift) == nil)
        #expect(model.deleteFix == .takeBack)

        let out = await model.deleteWorker(adding: .takeBack)
        #expect(out?.archived == true)
        #expect(model.deleteFix == nil)
        let queries = t.requests(to: Self.path).map { $0.url?.query ?? "" }
        #expect(queries == ["", "close_shift=true", "close_shift=true&take_back=true"])
    }

    @Test func otherRefusalsStayTheAdminProblem() async {
        let t = MockTransport()
        t.on("DELETE", Self.path, Self.problem("worker-is-owner"))
        let model = EmployeeDetailModel(api: makeClient(t), workerID: Self.worker)
        #expect(await model.deleteWorker() == nil)
        #expect(model.deleteFix == nil)
        #expect(model.adminProblem?.problem?.key == "worker-is-owner")
    }
}

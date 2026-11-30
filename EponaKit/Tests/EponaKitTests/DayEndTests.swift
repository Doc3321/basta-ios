import Foundation
import Testing
@testable import EponaKit

/// סגירת יום: the same tones and headline as the web (`day-end-logic.test.ts`), and the model's
/// close (one idempotency key per attempt, the override only when a checklist line is open).
struct DayEndTests {
    private static func report(blocked: Bool = false, warnings: String = "[]", checklist: String = "[]") -> String {
        """
        {"day": "2026-10-07", "discrepancies": 0, "discrepancy_agorot": 0, "employees": [],
         "generated_at": "2026-10-07T17:00:00Z", "weekday": 3, "blocked": \(blocked),
         "payments": {"buckets": [], "total_agorot": 0, "transactions": 0, "unresolved": 0,
                      "verified_agorot": 0, "verified_count": 0},
         "summary": {"bit_agorot": 0, "bonuses_agorot": 0, "card_agorot": 0, "cash_agorot": 4000,
                     "discounts_agorot": 0, "expenses_agorot": 0, "goods_agorot": 0, "net_agorot": 4000,
                     "paybox_agorot": 0, "revenue_agorot": 4000, "units": 4, "wages_agorot": 0,
                     "sales_count": 1},
         "warnings": \(warnings), "checklist": \(checklist)}
        """
    }

    private static func closing(status: String = "closed", discrepancies: Int = 0, discrepancy: Int = 0, unverified: Int = 0) -> String {
        """
        {"bit_agorot": 0, "cash_agorot": 4000, "closed_at": "2026-10-07T17:00:00Z", "closed_by_name": "ליאם",
         "day": "2026-10-07", "discrepancies": \(discrepancies), "discrepancy_agorot": \(discrepancy),
         "expenses_agorot": 0, "id": "6f1d1c1e-0000-4000-8000-000000000001", "net_agorot": 4000, "note": null,
         "paybox_agorot": 0, "reopen_reason": null, "reopened_at": null, "reopened_by_name": null,
         "revenue_agorot": 4000, "status": "\(status)", "unverified": \(unverified), "warnings": 0}
        """
    }

    private static let short = #"[{"kind": "cash_short", "severity": "error", "count": 1, "amount_agorot": -4000, "names": ["יוסי"]}]"#
    private static let notClosed = #"[{"kind": "not_closed", "severity": "warning", "count": 1, "amount_agorot": 0, "names": ["דנה"]}]"#
    private static let openTill = #"""
    [{"key": "tills_submitted", "ok": false, "info": false, "count": 1, "amount_agorot": 0, "names": ["דנה"]},
     {"key": "bit_verified", "ok": true, "info": false, "count": 0, "amount_agorot": 0},
     {"key": "expenses_entered", "ok": true, "info": true, "count": 0, "amount_agorot": 0}]
    """#

    private func decode<T: Decodable>(_ type: T.Type, _ text: String) throws -> T {
        try APICoding.decoder().decode(T.self, from: Data(text.utf8))
    }

    @Test func colours() {
        #expect(DayEndLogic.cashTone("ok") == .success)
        #expect(DayEndLogic.cashTone("short") == .danger)
        #expect(DayEndLogic.cashTone("over") == .warning)
        #expect(DayEndLogic.cashTone("open") == .neutral)
        #expect(DayEndLogic.bucketTone("verified") == .success)
        #expect(DayEndLogic.bucketTone("pending") == .warning)
        #expect(DayEndLogic.bucketTone("review") == .warning)
        #expect(DayEndLogic.bucketTone("duplicate") == .danger)
        #expect(DayEndLogic.bucketTone("flagged") == .danger)
        #expect(DayEndLogic.bucketTone("rejected") == .danger)
        #expect(DayEndLogic.bucketTone("none") == .neutral)
    }

    @Test func headlineOrder() throws {
        let blocked = try decode(DayEndReportOut.self, Self.report(blocked: true, warnings: Self.short, checklist: Self.openTill))
        let closed = try decode(DayClosingOut.self, Self.closing())
        let reopened = try decode(DayClosingOut.self, Self.closing(status: "reopened"))
        #expect(DayEndLogic.headline(blocked, closing: nil) == .blocked)
        #expect(DayEndLogic.headline(blocked, closing: closed) == .closed)
        let problem = try decode(DayEndReportOut.self, Self.report(warnings: Self.short))
        #expect(DayEndLogic.headline(problem, closing: reopened) == .problem)
        let check = try decode(DayEndReportOut.self, Self.report(warnings: Self.notClosed))
        #expect(DayEndLogic.headline(check, closing: nil) == .check)
        #expect(DayEndLogic.needsAcknowledge(check))
        let clean = try decode(DayEndReportOut.self, Self.report())
        #expect(DayEndLogic.headline(clean, closing: nil) == .clean)
        #expect(!DayEndLogic.needsAcknowledge(clean))
        #expect(DayEndLogic.openChecks(blocked).map(\.key) == ["tills_submitted"])
        #expect(DayEndLogic.openChecks(clean).isEmpty)
    }

    @Test func historyTones() throws {
        #expect(DayEndLogic.historyTone(try decode(DayClosingOut.self, Self.closing())) == .success)
        #expect(DayEndLogic.historyTone(try decode(DayClosingOut.self, Self.closing(discrepancies: 1, discrepancy: -4000))) == .danger)
        #expect(DayEndLogic.historyTone(try decode(DayClosingOut.self, Self.closing(discrepancies: 1, discrepancy: 500))) == .warning)
        #expect(DayEndLogic.historyTone(try decode(DayClosingOut.self, Self.closing(unverified: 2))) == .warning)
        #expect(DayEndLogic.overrideValid("  דנה תסגור מחר ") && !DayEndLogic.overrideValid("x"))
    }

    @Test @MainActor func closeSendsTheOverrideAndKeepsTheKeyAfterADroppedConnection() async throws {
        let transport = MockTransport()
        let live = #"{"can_close": true, "closing": null, "report": \#(Self.report(blocked: true, warnings: Self.notClosed, checklist: Self.openTill))}"#
        transport.on("GET", "/v1/stall-ops/day-end", .json(200, live))
        transport.on("POST", "/v1/stall-ops/day-end/close", .offline,
                     .json(201, #"{"closing": \#(Self.closing()), "report": \#(Self.report(blocked: true))}"#))
        let model = DayEndModel(api: makeClient(transport))
        await model.load()
        #expect(model.headline == .blocked)

        // No reason yet: nothing is sent.
        #expect(await model.close() == false)
        #expect(transport.requests(to: "/v1/stall-ops/day-end/close").isEmpty)

        model.overrideReason = "דנה תסגור מחר בבוקר"
        #expect(await model.close() == false)  // the first answer: no network
        #expect(model.closeProblem == .network)
        #expect(await model.close())
        let sent = transport.requests(to: "/v1/stall-ops/day-end/close")
        #expect(sent.count == 2)
        let first = json(sent[0]), second = json(sent[1])
        #expect(first["client_uuid"] as? String == second["client_uuid"] as? String)
        #expect(second["override_reason"] as? String == "דנה תסגור מחר בבוקר")
        #expect(second["acknowledge_warnings"] as? Bool == true)
        #expect(second["day"] as? String == "2026-10-07")
        #expect(model.notice == .closed && model.overrideReason.isEmpty)
    }
}

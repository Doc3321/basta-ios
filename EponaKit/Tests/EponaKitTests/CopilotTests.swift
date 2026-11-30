import Foundation
import Testing
@testable import EponaKit

/// The AI helper: the allow-list mirrors the web's `copilot-logic.ts` (and its tests), a confirm
/// tap sends exactly the proposal's endpoint and body, and nothing outside the list leaves.
struct CopilotLogicTests {
    private let id = "6f1d1c1e-0000-4000-8000-0000000000c1"

    @Test func allowsTheExistingFixEndpoints() {
        for path in [
            "/v1/stall-ops/sales/\(id)/edit",
            "/v1/stall-ops/sales/\(id)/cancel",
            "/v1/station/sales/\(id)/correction-requests",
            "/v1/stall-ops/stations/issue",
            "/v1/stall-ops/stations/take-back",
            "/v1/station/waste",
            "/v1/station/restock",
            "/v1/stall-ops/profit/entries",
        ] {
            #expect(CopilotLogic.isAllowed(method: "POST", path: path), "\(path)")
        }
        #expect(CopilotLogic.isAllowed(method: "PATCH", path: "/v1/shop/products/\(id)"))
    }

    @Test func refusesEverythingElse() {
        #expect(!CopilotLogic.isAllowed(method: "DELETE", path: "/v1/shop/products/\(id)"))
        #expect(!CopilotLogic.isAllowed(method: "GET", path: "/v1/station/waste"))
        #expect(!CopilotLogic.isAllowed(method: "post", path: "/v1/station/waste"))
        #expect(!CopilotLogic.isAllowed(method: "POST", path: "/v1/auth/logout"))
        #expect(!CopilotLogic.isAllowed(method: "POST", path: "/v1/stall-ops/sales/not-an-id/edit"))
        #expect(!CopilotLogic.isAllowed(method: "POST", path: "/v1/stall-ops/sales/\(id.uppercased())/edit"))
        #expect(!CopilotLogic.isAllowed(method: "POST", path: "/v1/station/waste?x=1"))
        #expect(!CopilotLogic.isAllowed(method: "POST", path: "/v1/station/waste/"))
        #expect(!CopilotLogic.isAllowed(method: "POST", path: "/v1//station/waste"))
        #expect(!CopilotLogic.isAllowed(method: "POST", path: "https://evil.example/v1/station/waste"))
        #expect(!CopilotLogic.isAllowed(method: "POST", path: "/v1/stall-ops/sales/\(id)/edit/more"))
    }

    @Test func saleItemsShowsThreeLines() throws {
        let sale = try APICoding.decoder().decode(CopilotSaleOut.self, from: Data(CopilotSample.sale(lines: 4).utf8))
        #expect(CopilotLogic.saleItems(sale) == "1 × ורד 1, 2 × ורד 2, 3 × ורד 3…")
        let short = try APICoding.decoder().decode(CopilotSaleOut.self, from: Data(CopilotSample.sale(lines: 2).utf8))
        #expect(CopilotLogic.saleItems(short) == "1 × ורד 1, 2 × ורד 2")
    }

    @Test func guideCopyFallsBackPerMode() {
        #expect(CopilotLogic.guideKey(mode: .manager, topic: "day_end") == "copilot.guide.manager.day_end")
        #expect(CopilotLogic.guideKey(mode: nil, topic: "nope") == "copilot.guide.manager.learn")
        #expect(CopilotLogic.guideKey(mode: .employee, topic: "team") == "copilot.guide.employee.team")
        #expect(CopilotLogic.guideKey(mode: .employee, topic: "profit") == "copilot.guide.employee.my_sales")
        #expect(CopilotLogic.mode(.unknown) == .manager)
    }

    @Test func askNeedsTwoToSixHundredCharacters() {
        #expect(!CopilotLogic.canAsk(" א "))
        #expect(CopilotLogic.canAsk("תן ליוסי 10 ורדים"))
        #expect(!CopilotLogic.canAsk(String(repeating: "א", count: 601)))
    }

    @Test func screensOpenInTheAppElseOnTheWeb() throws {
        let web = try #require(URL(string: "https://app.eponaapp.com"))
        #expect(CopilotLogic.destination(path: "/ops/day-end", officeWeb: web) == .app(.dayEnd))
        #expect(CopilotLogic.destination(path: "/team", officeWeb: web) == .app(.team))
        #expect(CopilotLogic.destination(path: "/station/team", officeWeb: web) == .app(.stationTeam))
        #expect(CopilotLogic.destination(path: "/ops/profit", officeWeb: web) == .app(.hub(.profit)))
        let billing = try #require(URL(string: "https://app.eponaapp.com/settings/billing"))
        #expect(CopilotLogic.destination(path: "/settings/billing", officeWeb: web) == .web(billing))
        #expect(CopilotLogic.destination(path: nil, officeWeb: web) == nil)
        #expect(CopilotLogic.destination(path: "//evil.example/x", officeWeb: web) == nil)
        #expect(CopilotLogic.destination(path: "https://evil.example/x", officeWeb: web) == nil)
    }
}

@MainActor
struct CopilotModelTests {
    @Test func confirmSendsTheProposalAsIs() async throws {
        let t = MockTransport()
        t.on("POST", "/v1/copilot/ask", .json(200, CopilotSample.reply(path: CopilotSample.cancelPath)))
        t.on("POST", CopilotSample.cancelPath, .json(200, #"{"ok":true}"#))
        t.on("GET", "/v1/copilot/checks", .json(200, #"{"mode":"manager","checks":[]}"#))
        let model = CopilotModel(api: makeClient(t))
        await model.ask("דנה רשמה מזומן במקום ביט")
        #expect(json(try #require(t.requests(to: "/v1/copilot/ask").first))["text"] as? String == "דנה רשמה מזומן במקום ביט")
        let action = try #require(model.reply?.actions?.first)
        #expect(model.isAllowed(action))
        #expect(await model.confirm(action))
        let sent = try #require(t.requests(to: CopilotSample.cancelPath).first)
        #expect(sent.httpMethod == "POST")
        #expect(sent.value(forHTTPHeaderField: "x-epona-csrf") == "1")
        let body = json(sent)
        #expect(body["client_uuid"] as? String == "cop-123456789")
        #expect(body["reason"] as? String == "רשום פעמיים")
        #expect((body["quantity"] as? NSNumber)?.intValue == 3)
        #expect(model.notice == .done)
        #expect(model.reply == nil && model.draft.isEmpty && model.completed == 1)
    }

    @Test func aProposalOffTheListIsNeverSent() async throws {
        let t = MockTransport()
        t.on("POST", "/v1/copilot/ask", .json(200, CopilotSample.reply(path: "/v1/auth/logout")))
        let model = CopilotModel(api: makeClient(t))
        await model.ask("צא מהחשבון")
        let action = try #require(model.reply?.actions?.first)
        #expect(!model.isAllowed(action))
        #expect(API.runCopilotAction(action) == nil)
        #expect(await model.confirm(action) == false)
        #expect(t.requests(to: "/v1/auth/logout").isEmpty)
        #expect(model.completed == 0)
    }

    @Test func outOfCreditsIsAPlainNote() async {
        let t = MockTransport()
        t.on("POST", "/v1/copilot/ask", problem(402, "credits-exhausted"))
        let model = CopilotModel(api: makeClient(t))
        model.draft = "איך סוגרים יום?"
        await model.ask()
        #expect(model.outOfCredits)
        #expect(model.reply == nil)
    }

    @Test func aRefusalStaysOnItsCard() async throws {
        let t = MockTransport()
        t.on("POST", "/v1/copilot/ask", .json(200, CopilotSample.reply(path: CopilotSample.cancelPath)))
        t.on("POST", CopilotSample.cancelPath, problem(409, "sale-day-locked"))
        let model = CopilotModel(api: makeClient(t))
        await model.ask("בטל את המכירה")
        let action = try #require(model.reply?.actions?.first)
        #expect(await model.confirm(action) == false)
        #expect(model.actionProblems[action]?.problem?.key == "sale-day-locked")
        #expect(model.reply != nil && model.notice == nil)
    }

    @Test func checksHideOnForbiddenAndReadTheMode() async {
        let t = MockTransport()
        t.on("GET", "/v1/copilot/checks", .json(200, CopilotSample.checks))
        let model = CopilotModel(api: makeClient(t))
        await model.loadChecks()
        #expect(model.mode == .employee)
        #expect(model.foundChecks.map(\.kind) == [.duplicateSale, .receiptsWaiting])
        #expect(model.foundChecks.first?.action?.requestOnly == true)

        let denied = MockTransport()
        denied.on("GET", "/v1/copilot/checks", problem(403, "forbidden"))
        let hidden = CopilotModel(api: makeClient(denied))
        await hidden.loadChecks()
        #expect(hidden.hidden)
    }

    @Test func anUnknownReplyKindStillDecodes() throws {
        let raw = #"{"kind":"something_new","intent":"x","mode":"boss"}"#
        let reply = try APICoding.decoder().decode(CopilotReplyOut.self, from: Data(raw.utf8))
        #expect(reply.kind == .unknown && reply.mode == .unknown)
    }
}

enum CopilotSample {
    static let saleID = "6f1d1c1e-0000-4000-8000-0000000000c1"
    static var cancelPath: String { "/v1/stall-ops/sales/\(saleID)/cancel" }

    static func sale(lines: Int) -> String {
        let items = (1...lines).map { #"{"name":"ורד \#($0)","quantity":\#($0)}"# }.joined(separator: ",")
        return #"{"branch_name":"מחנה 80","id":"\#(saleID)","items":[\#(items)],"method":"cash","sold_at":"2026-10-04T11:05:00Z","total_agorot":4500,"worker_name":"דנה"}"#
    }

    static func reply(path: String) -> String {
        #"""
        {"kind":"action","intent":"sale_cancel","mode":"manager","actions":[
          {"kind":"sale_cancel","http_method":"POST","path":"\#(path)",
           "body":{"client_uuid":"cop-123456789","reason":"רשום פעמיים","quantity":3},
           "sale":\#(sale(lines: 1)),"request_only":false}]}
        """#
    }

    static let checks = #"""
    {"mode":"employee","checks":[
      {"kind":"duplicate_sale","count":1,"sale":{"branch_name":"מחנה 80","id":"6f1d1c1e-0000-4000-8000-0000000000c1","items":[],"method":"bit","sold_at":"2026-10-04T11:05:00Z","total_agorot":4500,"worker_name":null},
       "action":{"kind":"sale_cancel","http_method":"POST","path":"/v1/station/sales/6f1d1c1e-0000-4000-8000-0000000000c1/correction-requests","body":{"client_uuid":"cop-1"},"request_only":true},
       "path":"/station/wallet"},
      {"kind":"receipts_waiting","count":2,"path":"/payments/proofs"}]}
    """#
}

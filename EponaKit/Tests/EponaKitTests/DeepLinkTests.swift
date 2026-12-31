import Foundation
import Testing
@testable import EponaKit

// A tapped push or bell row: every office path the API sends maps to an in-app screen
// (`docs/runbooks/ops-rules.md` → "Notification policy"); unknown or foreign links open the
// notification centre.

@Suite("Push deep links")
struct DeepLinkTests {
    private let worker = UUID(uuidString: "6F1D0C4E-2B7A-4D8E-9A1B-3C5D7E9F1A2B")!
    private let proof = UUID(uuidString: "0A1B2C3D-4E5F-4A6B-8C7D-9E0F1A2B3C4D")!

    @Test func controlCenterAndStations() {
        #expect(DeepLink.route(forWebPath: "/chain") == .controlCenter)
        #expect(DeepLink.route(forWebPath: "/chain/alerts#4f2a") == .controlCenter)
        #expect(DeepLink.route(forWebPath: "/en/chain") == .controlCenter)
        #expect(DeepLink.route(forWebPath: "/station") == .station)
        #expect(DeepLink.route(forWebPath: "/chain").presentation == .tab)
    }

    @Test func appointments() {
        #expect(DeepLink.route(forWebPath: "/appointments") == .calendar)
        #expect(DeepLink.route(forWebPath: "/barber") == .calendar)
        #expect(DeepLink.route(forWebPath: "/appointments").presentation == .tab)
    }

    @Test func employeesByID() {
        let lower = worker.uuidString.lowercased()
        #expect(DeepLink.route(forWebPath: "/ops/employees/\(lower)") == .employee(worker))
        #expect(DeepLink.route(forWebPath: "/ops/employees/not-an-id") == .employees)
        #expect(DeepLink.route(forWebPath: "/ops/employees") == .employees)
        #expect(DeepLink.route(forWebPath: "/ops/employees/\(lower)").presentation == .push)
    }

    @Test func transferHistory() {
        #expect(DeepLink.route(forWebPath: "/ops/transfers/history") == .transferHistory)
        #expect(DeepLink.route(forWebPath: "/en/ops/transfers/history") == .transferHistory)
        #expect(DeepLink.route(forWebPath: "/ops/transfers/history").presentation == .push)
    }

    @Test func manualTransfer() {
        let from = UUID()
        let to = UUID()
        let path = "/ops/transfers/new?from=\(from.uuidString.lowercased())&to=\(to.uuidString.lowercased())"
        #expect(DeepLink.route(forWebPath: "/ops/transfers/new") == .manualTransfer(from: nil, to: nil))
        #expect(DeepLink.route(forWebPath: path) == .manualTransfer(from: from, to: to))
        #expect(DeepLink.route(forWebPath: "/en/ops/transfers/new?from=x") == .manualTransfer(from: nil, to: nil))
        #expect(DeepLink.route(forWebPath: "/ops/transfers/new").presentation == .push)
        #expect(DeepLink.route(forWebPath: "/ops/transfers") == .standTransfers)
    }

    @Test func requestsOpenTheirInboxWithTheRequest() {
        let lower = proof.uuidString.lowercased()
        #expect(DeepLink.route(forWebPath: "/ops/requests") == .requests(open: nil))
        #expect(DeepLink.route(forWebPath: "/ops/requests?open=\(lower)") == .requests(open: proof))
        #expect(DeepLink.route(forWebPath: "/station/requests?open=\(lower)") == .stationRequests(open: proof))
        #expect(DeepLink.route(forWebPath: "/station/requests") == .stationRequests(open: nil))
        #expect(DeepLink.route(forWebPath: "/ops/requests").presentation == .push)
    }

    @Test func shiftPushesOpenTheShiftScreens() {
        // `shift_notify`: assigned / offered / decided → the employee, claimed → the managers.
        #expect(DeepLink.route(forWebPath: "/station/shifts") == .stationShifts)
        #expect(DeepLink.route(forWebPath: "/en/station/shifts") == .stationShifts)
        #expect(DeepLink.route(forWebPath: "/ops/shifts") == .shifts)
        #expect(DeepLink.route(forWebPath: "/ops/shifts?start=2026-10-04") == .shifts)
        #expect(DeepLink.route(forWebPath: "/ops/shifts").presentation == .push)
        #expect(DeepLink.route(forWebPath: "/station/shifts").presentation == .push)
    }

    @Test func transfersClosesAndOps() {
        #expect(DeepLink.route(forWebPath: "/chain/transfers#6f1d") == .hub(.transfers))
        #expect(DeepLink.route(forWebPath: "/ops/closes") == .closes)
        #expect(DeepLink.route(forWebPath: "/ops/supply") == .opsHub)
        #expect(DeepLink.route(forWebPath: "/ops/handovers") == .handovers)
    }

    @Test func dayEndHistoryAndOneClose() {
        let id = UUID()
        #expect(DeepLink.route(forWebPath: "/ops/day-end") == .dayEnd)
        #expect(DeepLink.route(forWebPath: "/en/ops/day-end?day=2026-10-07") == .dayEnd)
        #expect(DeepLink.route(forWebPath: "/ops/day-end/history") == .dayEndHistory)
        #expect(DeepLink.route(forWebPath: "/ops/day-end/\(id.uuidString.lowercased())") == .dayEndClosing(id))
        #expect(DeepLink.route(forWebPath: "/ops/day-end/not-an-id") == .dayEnd)
        #expect(DeepLink.route(forWebPath: "/ops/day-end").presentation == .push)
    }

    @Test func standTransfersOpenTheTransfersScreen() {
        #expect(DeepLink.route(forWebPath: "/ops/transfers") == .standTransfers)
        #expect(DeepLink.route(forWebPath: "/en/ops/transfers") == .standTransfers)
        #expect(DeepLink.route(forWebPath: "/ops/transfers#6f1d") == .standTransfers)
        // A transfer suggestion's push: its card on the urgent alert.
        let from = UUID(uuidString: "7c000000-0000-4000-8000-0000000000b2")!
        let to = UUID(uuidString: "7c000000-0000-4000-8000-0000000000b1")!
        let link = DeepLink.route(forWebPath: "/ops/transfers?from=\(from.uuidString.lowercased())&to=\(to.uuidString.lowercased())")
        #expect(link == .transferAlert(from: from, to: to))
        #expect(link.presentation == .tab)
        #expect(DeepLink.route(forWebPath: "/ops/transfers?from=x&to=y") == .standTransfers)
        #expect(DeepLink.route(forWebPath: "/ops/transfers").presentation == .push)
    }

    @Test func paymentProofsOpenThePhoto() {
        let lower = proof.uuidString.lowercased()
        #expect(DeepLink.route(forWebPath: "/payments/proofs?open=\(lower)") == .proofs(open: proof))
        #expect(DeepLink.route(forWebPath: "/payments/proofs") == .proofs(open: nil))
        #expect(DeepLink.route(forWebPath: "/payments/proofs?open=x") == .proofs(open: nil))
    }

    @Test func insightsAndForecast() {
        #expect(DeepLink.route(forWebPath: "/forecast") == .forecast)
        #expect(DeepLink.route(forWebPath: "/insights") == .forecast)
        #expect(DeepLink.route(forWebPath: "/insights/briefing") == .briefing)
        #expect(DeepLink.route(forWebPath: "/forecast/ordering") == .hub(.ordering))
        #expect(DeepLink.route(forWebPath: "/forecast/factors") == .hub(.factors))
    }

    @Test func ownerInsightsAndReachOpenTheirScreens() {
        // The Thursday "ההזמנה לשבוע הבא מוכנה" push, the accountant report, the day's summary.
        #expect(DeepLink.route(forWebPath: "/ops/supplier-order") == .hub(.supplierOrder))
        #expect(DeepLink.route(forWebPath: "/en/ops/supplier-order") == .hub(.supplierOrder))
        #expect(DeepLink.route(forWebPath: "/ops/accountant") == .hub(.accountant))
        #expect(DeepLink.route(forWebPath: "/ops/day-end") == .dayEnd) // the native End of Day, not the summary
        #expect(DeepLink.route(forWebPath: "/reach") == .hub(.reach))
        #expect(DeepLink.route(forWebPath: "/preorders") == .hub(.preorders))
        #expect(DeepLink.route(forWebPath: "/ops/supplier-order").presentation == .push)
        // The morning stockout alert opens the control center.
        #expect(DeepLink.route(forWebPath: "/chain") == .controlCenter)
    }

    @Test func unknownOrForeignLinksOpenTheNotificationCentre() {
        #expect(DeepLink.route(forWebPath: nil) == .notifications)
        #expect(DeepLink.route(forWebPath: "/") == .notifications)
        #expect(DeepLink.route(forWebPath: "/notifications") == .notifications)
        #expect(DeepLink.route(forWebPath: "/something/new") == .notifications)
        #expect(DeepLink.route(forWebPath: "https://evil.example/chain") == .notifications)
        #expect(DeepLink.route(forWebPath: "//evil.example/chain") == .notifications)
        #expect(DeepLink.route(forWebPath: "/x").presentation == .none)
    }

    @Test func teamFeedForManagersAndEmployees() {
        #expect(DeepLink.route(forWebPath: "/team") == .team)
        #expect(DeepLink.route(forWebPath: "/en/team#post") == .team)
        #expect(DeepLink.route(forWebPath: "/station/team") == .stationTeam)
        #expect(DeepLink.route(forWebPath: "/team").presentation == .push)
        #expect(DeepLink.route(forWebPath: "/station/team").presentation == .push)
    }

    @Test func stockReportsAndSaleCorrectionsOpenTheirScreens() {
        let request = UUID(uuidString: "7f700000-0000-4000-8000-000000000001")!
        #expect(DeepLink.route(forWebPath: "/ops/stock-reports") == .stockReports)
        #expect(DeepLink.route(forWebPath: "/en/ops/stock-reports") == .stockReports)
        #expect(DeepLink.route(forWebPath: "/ops/sale-corrections?open=\(request.uuidString.lowercased())")
            == .saleCorrections(open: request))
        #expect(DeepLink.route(forWebPath: "/ops/sale-corrections") == .saleCorrections(open: nil))
        // The employee's push after a decision (and a receipt to photograph).
        #expect(DeepLink.route(forWebPath: "/station/wallet") == .mySales)
        #expect(DeepLink.route(forWebPath: "/ops/stock-reports").presentation == .push)
    }

    // Paths the API sends in pushes (competitions) and copilot guides: each opens its native
    // screen instead of the notification centre or Safari.
    @Test func screensTheServerLinksTo() {
        #expect(DeepLink.route(forWebPath: "/ops/open-day") == .openDay)
        #expect(DeepLink.route(forWebPath: "/ops/competitions") == .competitions)
        #expect(DeepLink.route(forWebPath: "/ops/rankings") == .rankings)
        #expect(DeepLink.route(forWebPath: "/ops/partners") == .partners)
        #expect(DeepLink.route(forWebPath: "/station/performance") == .performance)
        #expect(DeepLink.route(forWebPath: "/en/station/performance?c=1") == .performance)
        #expect(DeepLink.route(forWebPath: "/station/close") == .stationClose)
        #expect(DeepLink.route(forWebPath: "/station/handover") == .stationClose)
        #expect(DeepLink.route(forWebPath: "/station/restock") == .restock)
        #expect(DeepLink.route(forWebPath: "/station/sell") == .sell)
        #expect(DeepLink.route(forWebPath: "/pos/summary") == .sell)
        #expect(DeepLink.route(forWebPath: "/shop") == .orders)
        #expect(DeepLink.route(forWebPath: "/station/sell").presentation == .tab)
        #expect(DeepLink.route(forWebPath: "/ops/competitions").presentation == .push)
        let web = URL(string: "https://app.eponaapp.com")!
        #expect(CopilotLogic.destination(path: "/ops/open-day", officeWeb: web) == .app(.openDay))
    }
}

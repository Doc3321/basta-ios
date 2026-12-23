import EponaKit
import SwiftUI

/// The screen a push or a bell row opens (`DeepLink.route(forWebPath:)`), inside the caller's
/// navigation. Hub screens the person's role or the business's layout doesn't open fall back to
/// the notification centre (the API checks every call too).
struct DeepLinkDestination: View {
    @Environment(AppModel.self) private var app
    let route: DeepLink
    let scope: BusinessScope

    var body: some View {
        switch route {
        case .employees: ControlDestination(route: .employees, scope: scope)
        case .employee(let id): ControlDestination(route: .employee(id), scope: scope)
        case .closes: ControlDestination(route: .closes, scope: scope)
        case .standTransfers, .transferAlert: ControlDestination(route: .transfers, scope: scope)
        case .manualTransfer(let from, let to):
            ControlDestination(route: .manualTransfer(from: from, to: to), scope: scope)
        case .transferHistory: ControlDestination(route: .transferHistory, scope: scope)
        case .dayEnd: ControlDestination(route: .dayEnd, scope: scope)
        case .dayEndHistory: ControlDestination(route: .dayEndHistory, scope: scope)
        case .dayEndClosing(let id): ControlDestination(route: .dayEndClosing(id), scope: scope)
        case .proofs(let open): ProofsLinkView(model: scope.ops, openID: open)
        case .requests(let open): TicketListView(area: .office, openID: open)
        case .stationRequests(let open): TicketListView(area: .station, openID: open)
        case .shifts: ShiftBoardView()
        case .stationShifts: MyShiftsView()
        case .team, .stationTeam: TeamFeedView()
        case .stockReports: ControlDestination(route: .stockReports, scope: scope)
        case .saleCorrections: ControlDestination(route: .saleCorrections, scope: scope)
        case .mySales: MySalesView()
        case .quote(let id):
            if Set(scope.hub.sections(app.session.capabilities).flatMap { $0.entries }).contains(.quotes) {
                QuoteDetailView(model: scope.quotes, id: id)
            } else {
                NotificationCenterView(scope: scope)
            }
        case .forecast: ForecastView(model: scope.forecast)
        case .briefing: BriefingView(model: scope.briefing).navigationTitle(Text("briefing.title"))
        case .hub(let entry):
            if Set(scope.hub.sections(app.session.capabilities).flatMap { $0.entries }).contains(entry) {
                HubDestination(entry: entry, scope: scope)
            } else {
                NotificationCenterView(scope: scope)
            }
        case .learn: LearnCenterScreen()
        case .presence(let screen): PresenceDestination(screen: screen)
        case .handovers: HandoverTimelineView(model: scope.handovers)
        case .openDay: ControlDestination(route: .openDay(worker: nil, branch: nil), scope: scope)
        case .competitions: CompetitionsView(model: scope.competitions)
        case .rankings: RankingsView(model: scope.ops)
        case .partners: PartnersView()
        case .performance: MeView(model: scope.station)
        // Without a sale/till/orders tab (another role), the till or the board over the tabs.
        case .sell: PosView(model: scope.pos, proofs: scope.proofs)
        case .orders: OrdersBoardView(model: scope.orders)
        case .restock: RestockLinkScreen()
        case .shopWorker(let id): WorkerReportScreen(workerID: id)
        case .stand(let id): ControlDestination(route: .stand(id), scope: scope)
        case .standSupply(let id): ControlDestination(route: .standSupply(id), scope: scope)
        case .stockHub: StockLinkScreen(scope: scope)
        case .workerPreview(let id): WorkerPreviewLinkScreen(workerID: id)
        case .reachCard(let id): ReachCardLinkScreen(branchID: id)
        case .account: AccountSettingsScreen()
        case .controlCenter, .station, .calendar, .opsHub, .notifications:
            NotificationCenterView(scope: scope)
        }
    }
}

/// The payment photos queue with the tapped push's photo open for review.
struct ProofsLinkView: View {
    let model: OpsModel
    let openID: UUID?
    @State private var open: OpenProof?

    struct OpenProof: Identifiable, Hashable {
        let id: UUID
    }

    var body: some View {
        ProofQueueView(model: model)
            .background(Backdrop())
            .navigationTitle(Text("ops.proofs"))
            .sheet(item: $open) { p in ProofReviewSheet(model: model, proofID: p.id) }
            .task { if open == nil, let openID { open = OpenProof(id: openID) } }
    }
}

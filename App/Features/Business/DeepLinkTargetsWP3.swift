import EponaKit
import SwiftUI

// Native targets for office links the AI helper, the bell and pushes open (WP3), so none of them
// falls back to Safari: `/ops/preview[/<worker>]`, `/reach/card/<stand>`, `/ops/stock`.

/// `/ops/preview[/<worker id>]`: the worker view. With a known worker it opens their screens at
/// once; otherwise (or when that worker isn't active) the list to pick one.
struct WorkerPreviewLinkScreen: View {
    @Environment(AppModel.self) private var app
    let workerID: UUID?

    var body: some View { WorkerPreviewLinkHost(api: app.api, workerID: workerID) }
}

private struct WorkerPreviewLinkHost: View {
    @State private var model: WorkerPreviewPickModel
    let workerID: UUID?

    init(api: APIClient, workerID: UUID?) {
        _model = State(initialValue: WorkerPreviewPickModel(api: api))
        self.workerID = workerID
    }

    var body: some View {
        Group {
            if let worker = model.worker(workerID) {
                WorkerPreviewView(worker: worker)
            } else {
                list
            }
        }
        .task { if !model.loaded { await model.load() } }
    }

    private var list: some View {
        List {
            Section {
                Text("menu.previewHint").font(.footnote).foregroundStyle(BrandColor.inkMuted)
            }
            if let problem = model.problem {
                Section { ProblemBanner(error: problem) { Task { await model.load() } } }
            }
            Section("menu.chooseWorker") {
                if !model.loaded {
                    ProgressView().frame(maxWidth: .infinity)
                } else if model.workers.isEmpty {
                    Text("menu.noWorkers").foregroundStyle(BrandColor.inkMuted)
                }
                ForEach(model.workers) { w in
                    NavigationLink {
                        WorkerPreviewView(worker: w)
                    } label: {
                        HStack {
                            Text(verbatim: w.name)
                            Spacer()
                            if w.onShift { ToneBadge(text: Text("status.onShift"), tone: .success) }
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Backdrop())
        .navigationTitle(Text("menu.openAsWorker"))
        .refreshable { await model.load() }
    }
}

/// `/reach/card/<stand id>`: the stands' "loved it?" cards with that stand's card open (QR,
/// link, share; the printable A6 card is the same QR shared as an image).
struct ReachCardLinkScreen: View {
    @Environment(AppModel.self) private var app
    let branchID: UUID

    var body: some View { ReachCardLinkHost(api: app.api, branchID: branchID) }
}

private struct ReachCardLinkHost: View {
    @State private var model: StandReachModel
    @State private var card: CardTarget?
    @State private var opened = false
    let branchID: UUID

    struct CardTarget: Identifiable, Hashable {
        let id: UUID
    }

    init(api: APIClient, branchID: UUID) {
        _model = State(initialValue: StandReachModel(api: api))
        self.branchID = branchID
    }

    var body: some View {
        StandReachView(model: model)
            .sheet(item: $card) { c in StandQrSheet(model: model, branchID: c.id) }
            .task(id: model.reach?.stands.count) {
                // Once the stands are read: open the linked stand's card (only once).
                guard !opened, let reach = model.reach else { return }
                opened = true
                if reach.stands.contains(where: { $0.branchId == branchID }) {
                    card = CardTarget(id: branchID)
                }
            }
    }
}

/// `/ops/stock` without the stand layout's stock tab: the stands list (each with its supply
/// screen) for whoever manages stands, else today's stock.
struct StockLinkScreen: View {
    @Environment(AppModel.self) private var app
    let scope: BusinessScope

    var body: some View {
        if app.session.capabilities.manageStands {
            StandsManagerScreen()
        } else {
            HubDestination(entry: .stock, scope: scope)
        }
    }
}

import EponaKit
import SwiftUI
import UIKit

/// Lets the API client (built before `AppModel` exists) report a 401 back to it.
private final class UnauthorizedRelay: @unchecked Sendable {
    private let lock = NSLock()
    private var handler: (@MainActor @Sendable () -> Void)?

    func set(_ handler: @escaping @MainActor @Sendable () -> Void) {
        lock.withLock { self.handler = handler }
    }

    func fire() {
        let h = lock.withLock { handler }
        guard let h else { return }
        Task { @MainActor in h() }
    }
}

/// The app's composition root: environment, Keychain, API client, offline queue, session,
/// theme, lock, feature flags, and the per-business models.
@MainActor
@Observable
final class AppModel {
    let environment: AppEnvironment
    let store: any SecureStore
    let api: APIClient
    private(set) var queue: OfflineQueue
    /// Payment proof photos wait in their own sealed file so a large photo never holds up the
    /// sales behind it (same Keychain key, cleared with the rest on sign-out).
    private(set) var proofQueue: OfflineQueue
    let session: SessionModel
    let theme = Theme()
    let lock = AppLock()
    let push: PushRegistrar
    /// "How is Basta AI working for you?" at good moments (`RatingPrompt`).
    let rating: RatingPrompt
    /// Stand presence on employees' phones (consent first, open shifts only).
    let presenceTracker: PresenceTracker
    /// The App Store, for the business's own plan.
    let plans = AppStorePlans()
    private(set) var flags: FeatureFlags
    /// Models for the business the session is in; rebuilt when it changes.
    private(set) var scope: BusinessScope?
    /// Where a tapped push (or a bell row) asked to go; `MainTabView` switches tab or presents
    /// the screen and clears it.
    var pendingRoute: DeepLink?
    /// A sign-in flow a universal link opened (invite, reset, verify email): a sheet over
    /// whatever shows (`AuthLinkSheet`, `AppModel.handle(universalLink:)`).
    var authLink: AuthLink?
    private let images = NSCache<NSString, UIImage>()

    init() {
        let environment = Preferences.environment
        let store = KeychainStore()
        let relay = UnauthorizedRelay()
        let transport = URLSessionTransport(environment: environment, store: store)
        let api = APIClient(
            environment: environment,
            transport: transport,
            locale: {
                ReviewAccount.englishForced || Bundle.main.preferredLocalizations.first?.hasPrefix("en") == true
                    ? "en" : "he"
            },
            onUnauthenticated: { relay.fire() })
        let queue = AppModel.makeQueue(store: store)
        let proofQueue = AppModel.makeQueue(store: store, name: "proof-queue.sealed")
        // The session's own sign-out clears the queues; `resetAfterSignOut` then starts new ones
        // with a new key.
        let queueRef = QueueRef()
        queueRef.queue = queue
        queueRef.proofs = proofQueue
        self.environment = environment
        self.store = store
        self.api = api
        self.queue = queue
        self.proofQueue = proofQueue
        self.queueRef = queueRef
        self.flags = Preferences.flags
        self.push = PushRegistrar(api: api)
        self.rating = RatingPrompt(api: api)
        self.presenceTracker = PresenceTracker(api: api)
        self.session = SessionModel(api: api, store: store, onSignOut: {
            try? await queueRef.queue?.clear()
            try? await queueRef.proofs?.clear()
        })
        relay.set { [weak self] in self?.handleUnauthorized() }
        presenceTracker.modelProvider = { [weak self] in self?.scope?.presence }
    }

    private let queueRef: QueueRef
    /// One automatic switch per missing business, so a refused switch never loops.
    private var noBusinessRetried = false
    /// A 401 is being handled: the others that follow it change nothing.
    private var expiring = false

    private final class QueueRef {
        var queue: OfflineQueue?
        var proofs: OfflineQueue?
    }

    private static func makeQueue(store: any SecureStore, name: String = "offline-queue.sealed") -> OfflineQueue {
        let storage: any QueueStorage = (try? FileQueueStorage(name: name)) ?? MemoryQueueStorage()
        return OfflineQueue(storage: storage, cipher: QueueCipher.load(from: store))
    }

    var fmt: Fmt { Fmt(locale: .current) }

    /// A push's office path → the in-app destination (`DeepLink`, pure in EponaKit).
    func open(webPath: String?) {
        pendingRoute = DeepLink.route(forWebPath: webPath)
    }

    /// The account was deleted (`POST /v1/auth/account/delete`): the API already revoked every
    /// session, so wipe everything local exactly like a sign-out.
    func accountDeleted() async {
        if flags.businessAppPush { await push.unregister() }
        await session.expire()
        resetAfterSignOut()
    }

    /// Debug builds only (Settings → Developer): flip a flag for a screen that waits on an API.
    func setFlags(_ flags: FeatureFlags) {
        self.flags = flags
        Preferences.saveFlags(flags)
    }

    // MARK: session lifecycle

    func start() async {
        noBusinessRetried = false
        plans.listen { [weak self] purchase in
            // Of another business, or signed out: `refreshPlan` sends it when that business opens.
            guard let self, self.session.phase == .signedIn, self.session.capabilities.managePlan,
                  purchase.business == self.session.business?.id
            else { return }
            _ = try? await PlanSync.send(purchase, api: self.api)
        }
        await session.restore()
        await didChangeBusiness()
    }

    /// After sign-in, a business switch or a restore: theme, models, push.
    func didChangeBusiness() async {
        await reclaimUnsent()
        if session.phase == .signedIn, session.business == nil, !noBusinessRetried,
           let first = session.businesses.first {
            // The session's business is gone (a partner removed, a business suspended): open
            // another of this person's businesses instead of waiting on the splash forever.
            noBusinessRetried = true
            await session.switchBusiness(slug: first.slug)
        }
        guard session.phase == .signedIn, let business = session.business else {
            scope = nil
            return
        }
        noBusinessRetried = false
        if scope?.businessID != business.id {
            // Another business: its stand (if any) is armed again when the station loads.
            presenceTracker.stop()
            // Logos and photos are cached by path, and the paths repeat between businesses.
            images.removeAllObjects()
            scope = BusinessScope(app: self, businessID: business.id)
        }
        let tenant = try? await api.send(API.getCurrentTenant())
        if tenant != nil { session.markOnline() }
        theme.apply(tenant, environment: environment)
        if flags.businessAppPush { await push.refreshIfAuthorized() }
        // What this Apple Account pays for this business (nothing for almost everyone).
        if session.capabilities.managePlan {
            await PlanSync.refresh(plans, business: business.id, api: api)
        }
    }

    enum SwitchOutcome {
        case done
        /// This many writes could not be sent yet: still in the business they belong to.
        case unsent(Int)
        case failed(APIError)
    }

    /// Moves to another business: sales waiting on the phone go out first (after the switch the
    /// server would take them as the other business's), then the till's stand, worker and shift go.
    @discardableResult
    func switchBusiness(_ slug: String) async -> SwitchOutcome {
        guard slug != session.business?.slug else { return .done }
        let unsent = await BusinessSwitch.sendWaiting([queue, proofQueue], using: api)
        await scope?.pos.flush()
        await scope?.proofs.flush()
        if unsent > 0 { return .unsent(unsent) }
        await session.switchBusiness(slug: slug)
        if let problem = session.problem {
            session.problem = nil
            return .failed(problem)
        }
        store.remove(SecureKey.device)
        await didChangeBusiness()
        return .done
    }

    /// Signed in again after a 401 that left unsent sales: the same person goes back to the
    /// business they belong to; someone else never sends or sees them.
    private func reclaimUnsent() async {
        guard session.phase == .signedIn, let me = session.me, let owner = session.unsentOwner else { return }
        if owner.user != me.user.id {
            try? await queue.clear()
            try? await proofQueue.clear()
        } else if let back = session.businesses.first(where: { $0.id == owner.business }), back.id != session.business?.id {
            await session.switchBusiness(slug: back.slug)
            session.problem = nil
        }
        // Last: a second call meanwhile waits for the same answer instead of opening the till early.
        session.forgetUnsentOwner()
    }

    func signOut() async {
        if flags.businessAppPush { await push.unregister() }
        await session.signOut()
        resetAfterSignOut()
    }

    private func handleUnauthorized() {
        guard session.phase == .signedIn, !expiring else { return }
        expiring = true
        Task {
            let sales = await queue.all
            let photos = await proofQueue.all
            await session.expire(keepUnsent: !sales.isEmpty || !photos.isEmpty)
            resetAfterSignOut()
            expiring = false
        }
    }

    private func resetAfterSignOut() {
        presenceTracker.signOut()
        scope = nil
        images.removeAllObjects()
        FileStore.clear()
        queue = AppModel.makeQueue(store: store)
        queueRef.queue = queue
        proofQueue = AppModel.makeQueue(store: store, name: "proof-queue.sealed")
        queueRef.proofs = proofQueue
        theme.apply(nil, environment: environment)
        (api.transport as? URLSessionTransport)?.cookies.clear()
    }

    // MARK: images behind the session

    func image(_ path: String) async -> UIImage? {
        if let hit = images.object(forKey: path as NSString) { return hit }
        let request = api.request(for: Endpoint<NoContent>(.get, path))
        guard let result = try? await api.raw(request), let image = UIImage(data: result.0) else { return nil }
        images.setObject(image, forKey: path as NSString)
        return image
    }

    /// A signed file link the API returned (`/api/v1/files/<id>/content?exp=…&sig=…`, relative
    /// to the office host; product and worker photos), loaded through the session transport and
    /// kept in memory only, like `SignedPhoto`.
    func signedImage(_ path: String) async -> UIImage? {
        if let hit = images.object(forKey: path as NSString) { return hit }
        guard let url = URL(string: path, relativeTo: environment.officeWeb)?.absoluteURL,
              let result = try? await api.raw(URLRequest(url: url)),
              let image = UIImage(data: result.0)
        else { return nil }
        images.setObject(image, forKey: path as NSString)
        return image
    }
}

/// Per-business models, so switching business starts clean.
@MainActor
final class BusinessScope {
    let businessID: UUID
    let chain: ChainTodayModel
    let alerts: AlertsModel
    let orders: OrdersBoardModel
    let pos: PosModel
    let ask: AskModel
    let forecast: ForecastModel
    let briefing: BriefingModel
    let reports: ReportsModel
    let portfolio: PortfolioModel
    /// Stand employees: their station, close of day, performance.
    let station: StationModel
    /// Managers: the live board, supply queue, closes, payment proof review, totals.
    let ops: OpsModel
    /// Payment proof photos at the till.
    let proofs: PaymentProofModel
    /// Stand presence: consent, the status line, the readings.
    let presence: StationPresenceModel
    /// The Business hub (More): which entries the business switched on, and the bell.
    let hub: BusinessHubModel
    let inbox: InboxModel
    /// The big red banner: unread critical alerts above every tab.
    let urgent: UrgentAlertsModel
    // Operations.
    let transfers: TransfersModel
    let supplySplit: SupplySplitModel
    let factors: FactorsModel
    let rules: RulesModel
    let stallToday: StallTodayModel
    /// The workers' menu and combinations, the ordering plan, decisions' value.
    let menu: MenuEditorModel
    let stock: StockModel
    let markdowns: MarkdownsModel
    let ordering: SupplyOrderModel
    let decisions: DecisionsModel
    /// Managers: shift handovers and competitions (Stands).
    let handovers: HandoverTimelineModel
    let competitions: CompetitionsModel
    /// The stand control center (home for stand-only businesses), employees, day opening, and
    /// the employee's receipt and incoming transfers.
    let control: ControlCenterModel
    let employees: EmployeesModel
    let receipt: StationReceiptModel
    /// The products for the stand layout's owner views ("+ מוצר חדש", photos).
    let products: ProductsModel
    // Marketing.
    let broadcasts: BroadcastsModel
    let campaigns: CampaignsModel
    // Sales and finance.
    let quotes: QuotesModel
    let invoices: InvoicesModel
    let subscriptions: SubscriptionsModel
    let giftCards: GiftCardsModel
    let waOrdering: WaOrderingModel
    let audit: AuditModel
    let exports: ExportsModel
    /// Requests ("בקשות"): the managers' and the employee's unread badges.
    let officeTickets: TicketBadgeModel
    let stationTickets: TicketBadgeModel

    init(app: AppModel, businessID: UUID) {
        self.businessID = businessID
        let api = app.api
        let locale: @MainActor () -> AppLocale = { .current }
        chain = ChainTodayModel(api: api)
        alerts = AlertsModel(api: api)
        orders = OrdersBoardModel(api: api)
        pos = PosModel(api: api, queue: app.queue, store: app.store, locale: locale, business: businessID)
        ask = AskModel(api: api, locale: locale)
        forecast = ForecastModel(api: api, locale: locale)
        briefing = BriefingModel(api: api)
        reports = ReportsModel(api: api)
        portfolio = PortfolioModel(api: api)
        station = StationModel(api: api, queue: app.queue)
        ops = OpsModel(api: api)
        proofs = PaymentProofModel(api: api, queue: app.proofQueue)
        presence = StationPresenceModel(api: api)
        hub = BusinessHubModel(api: api)
        inbox = InboxModel(api: api)
        urgent = UrgentAlertsModel(api: api)
        transfers = TransfersModel(api: api)
        supplySplit = SupplySplitModel(api: api)
        factors = FactorsModel(api: api)
        rules = RulesModel(api: api)
        stallToday = StallTodayModel(api: api)
        menu = MenuEditorModel(api: api)
        stock = StockModel(api: api)
        markdowns = MarkdownsModel(api: api, locale: locale)
        ordering = SupplyOrderModel(api: api)
        decisions = DecisionsModel(api: api)
        handovers = HandoverTimelineModel(api: api)
        competitions = CompetitionsModel(api: api)
        control = ControlCenterModel(api: api)
        employees = EmployeesModel(api: api)
        receipt = StationReceiptModel(api: api)
        products = ProductsModel(api: api)
        broadcasts = BroadcastsModel(api: api, locale: locale)
        campaigns = CampaignsModel(api: api)
        quotes = QuotesModel(api: api)
        invoices = InvoicesModel(api: api)
        subscriptions = SubscriptionsModel(api: api)
        giftCards = GiftCardsModel(api: api)
        waOrdering = WaOrderingModel(api: api)
        audit = AuditModel(api: api)
        exports = ExportsModel(api: api)
        officeTickets = TicketBadgeModel(api: api, area: .office)
        stationTickets = TicketBadgeModel(api: api, area: .station)
    }

    /// A product was added, edited, deleted or restored, or got its photo: the till, the menu,
    /// today's stock (when it was loaded) and the control center's cards show it at once (the
    /// day opening and the worker screens load their lists when opened, and follow
    /// `products.revision`).
    func productsChanged() async {
        await pos.reloadCatalog()
        await menu.load()
        if !stock.rows.isEmpty { await stock.load() }
    }
}

/// Non-sensitive preferences (UserDefaults): the lock switch and, in debug builds, the
/// environment and feature flags. Anything sensitive is in the Keychain.
enum Preferences {
    /// v2: overrides saved by older builds (staging, which has no public host yet) are dropped,
    /// so a debug build opens on the configuration's own environment.
    static let environmentKey = "debug.environment.v2"

    static var environment: AppEnvironment {
        let bundled = AppEnvironment.fromBundle(Bundle.main.object(forInfoDictionaryKey: "EPONA_ENV") as? String)
        #if DEBUG
        if let raw = UserDefaults.standard.string(forKey: Preferences.environmentKey), let env = AppEnvironment(rawValue: raw) {
            return env
        }
        #endif
        return bundled
    }

    static func setEnvironment(_ env: AppEnvironment) {
        #if DEBUG
        UserDefaults.standard.set(env.rawValue, forKey: Preferences.environmentKey)
        #endif
    }

    static var flags: FeatureFlags {
        #if DEBUG
        if let data = UserDefaults.standard.data(forKey: "debug.flags"),
           let flags = try? JSONDecoder().decode(FeatureFlags.self, from: data) {
            return flags
        }
        #endif
        return .live
    }

    static func saveFlags(_ flags: FeatureFlags) {
        #if DEBUG
        if let data = try? JSONEncoder().encode(flags) { UserDefaults.standard.set(data, forKey: "debug.flags") }
        #endif
    }
}

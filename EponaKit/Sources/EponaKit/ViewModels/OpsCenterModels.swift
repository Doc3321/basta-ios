import Foundation
import Observation

/// Downloaded files (PDFs, exports) go to a private temp folder, with complete file protection,
/// only for QuickLook and the share sheet; sign-out clears it.
public enum FileStore {
    public static var folder: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("epona-files", isDirectory: true)
    }

    public static func write(_ file: DownloadedFile) throws -> URL {
        let dir = folder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(file.filename)
        #if os(iOS)
        try file.data.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try file.data.write(to: url, options: [.atomic])
        #endif
        return url
    }

    public static func clear() {
        try? FileManager.default.removeItem(at: folder)
    }
}

/// Which Business entries the business has switched on (`GET /v1/app-features`). nil until
/// read, or when it couldn't be: the hub then shows every entry the role allows.
@MainActor
@Observable
public final class BusinessHubModel {
    public private(set) var features: Set<String>?
    /// The business's type ("hair"...); nil until `loadType` read it.
    public private(set) var type: String?
    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        if let list = try? await api.send(API.listAppFeatures()) {
            features = BusinessHub.enabledKeys(list)
        }
    }

    /// True once the server answered. A failure leaves the layout as it is.
    public func loadType() async -> Bool {
        guard let out = try? await api.send(API.getOnboarding()) else { return false }
        type = out.businessType?.key
        return true
    }

    public func sections(_ caps: Capabilities) -> [HubGroup] {
        BusinessHub.sections(caps, features: features)
    }
}

/// The notification centre (`/v1/ops/notifications`): the bell's unread count (polled while the
/// app is open), the list, mark one / all read.
@MainActor
@Observable
public final class InboxModel {
    public private(set) var items: [NotificationOut] = []
    public private(set) var unread = 0
    public private(set) var loaded = false
    public var problem: APIError?
    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        do {
            let out = try await api.send(API.listOpsNotifications())
            items = out.items
            unread = out.unread
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
        loaded = true
    }

    public func refreshUnread() async {
        if let out = try? await api.send(API.countOpsNotifications()) { unread = out.unread }
    }

    public func watchUnread(every interval: Duration = .seconds(60)) async {
        while !Task.isCancelled {
            await refreshUnread()
            try? await Task.sleep(for: interval)
        }
    }

    public func markRead(_ item: NotificationOut) async {
        guard !item.read, let i = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[i].read = true
        unread = max(0, unread - 1)
        do { _ = try await api.send(API.readOpsNotification(item.id)) } catch {
            items[i].read = false
            unread += 1
            problem = APIError.from(error)
        }
    }

    /// Notifications whose transfer was made from the bell (the button turns into "done").
    public private(set) var acted: Set<UUID> = []
    public private(set) var acting: UUID?

    /// The bell's one-tap transfer (`action.kind == .transfer`): moves the stock through the
    /// alert's transfer (`POST /v1/ops/alerts/{id}/transfer`), after the screen's confirmation.
    @discardableResult
    public func transfer(_ item: NotificationOut) async -> Bool {
        guard let action = item.action, action.kind == .transfer, let alert = action.alertId,
              acting == nil else { return false }
        acting = item.id
        defer { acting = nil }
        do {
            _ = try await api.send(API.transferFromOpsAlert(alert, TransferIn(quantity: action.quantity)))
            acted.insert(item.id)
            problem = nil
            await markRead(item)
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    public func markAllRead() async {
        let before = items
        let count = unread
        for i in items.indices { items[i].read = true }
        unread = 0
        do { _ = try await api.send(API.readAllOpsNotifications()) } catch {
            items = before
            unread = count
            problem = APIError.from(error)
        }
    }
}

/// What "בצע" made from an urgent alert's transfer card, and when.
public struct UrgentTransferResult: Sendable, Hashable {
    public let tx: UrgentTransferOut
    public var made: [StandTransferOut]
    public let at: Date

    /// Arrived only when the API returned every line as arrived.
    public var state: UrgentTransferLogic.State {
        let state = UrgentTransferLogic.state(made)
        return state == .arrived && made.count < tx.lines.count ? .closed : state
    }
}

/// The big red alert above every office screen (`GET /v1/ops/notifications/urgent`): the
/// caller's unread critical alerts of the last day, polled every 30 s while the app is in front.
/// "ראיתי" and "לטפל עכשיו" mark the notification read (`POST /v1/ops/notifications/{id}/read`).
@MainActor
@Observable
public final class UrgentAlertsModel {
    public private(set) var deck = UrgentDeck()
    public private(set) var busy = false
    public var problem: APIError?
    private let api: APIClient

    /// After "בצע": the transfer card's result ("ההעברה בוצעה"), kept until it's closed.
    public private(set) var result: UrgentTransferResult?
    /// "בצע" / "אשר הגעה" on their way (both buttons disabled).
    public private(set) var sending = false
    /// A transfer suggestion's link waiting for the alert to arrive in a poll.
    private var pendingFocus: (from: UUID, to: UUID)?

    public init(api: APIClient) { self.api = api }

    public var current: UrgentAlertOut? { deck.current }

    /// One poll; a failed one keeps what's on screen (the alert also went out by push and SMS).
    public func load() async {
        if let out = try? await api.send(API.listUrgentNotifications()) {
            deck.update(out.items)
            if let f = pendingFocus, deck.focus(from: f.from, to: f.to) { pendingFocus = nil }
        }
    }

    /// A transfer suggestion's push or bell entry (`DeepLink.transferAlert`): its card shows,
    /// now or as soon as a poll brings it.
    public func focus(from: UUID, to: UUID) async {
        if deck.focus(from: from, to: to) { return }
        pendingFocus = (from, to)
        await load()
    }

    /// "בצע": sends the server's batch body (idempotent by its client uuids); the alert is
    /// handled (marked read) and the card shows the result. False with `problem` set.
    @discardableResult
    public func send(_ alert: UrgentAlertOut) async -> Bool {
        guard let tx = alert.transfer, !sending else { return false }
        sending = true
        defer { sending = false }
        do {
            let made = try await api.send(API.createStallTransferBatch(UrgentTransferLogic.batch(tx)))
            result = UrgentTransferResult(tx: tx, made: made, at: Date())
            problem = nil
            deck.remove(alert.id)
            _ = try? await api.send(API.readOpsNotification(alert.id))
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// "אשר הגעה": a manager confirms the stock arrived (`POST /transfers/{id}/complete`) for
    /// every transfer still waiting.
    public func confirmArrival() async {
        guard var r = result, !sending else { return }
        sending = true
        defer { sending = false }
        problem = nil
        for (i, t) in r.made.enumerated() where t.status == .pending {
            do {
                r.made[i] = try await api.send(API.completeStallTransfer(t.id))
            } catch {
                problem = APIError.from(error)
                break
            }
        }
        result = r
    }

    /// The result card closed.
    public func closeResult() {
        result = nil
        problem = nil
    }

    public func watch(every interval: Duration = .seconds(30)) async {
        while !Task.isCancelled {
            await load()
            try? await Task.sleep(for: interval)
        }
    }

    public func next() { deck.next() }

    /// Marks the alert read and takes it off the banner. False (and the alert back on the next
    /// poll) when the server refused.
    @discardableResult
    public func dismiss(_ alert: UrgentAlertOut) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            _ = try await api.send(API.readOpsNotification(alert.id))
            deck.remove(alert.id)
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}

/// Smart transfers: live suggestions (`/v1/ops/rebalance`) and the alerts that carry one, each a
/// one-tap transfer after a confirmation. Stock moves only through the shop's transfer service.
@MainActor
@Observable
public final class TransfersModel {
    public private(set) var suggestions: [SuggestionOut] = []
    public private(set) var alerts: [OpsAlertOut] = []
    public private(set) var loaded = false
    public private(set) var busy = false
    public private(set) var lastMoved: Int?
    public var problem: APIError?
    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    /// Alerts with a transfer still to make, minus the ones the live list already shows.
    public var alertSuggestions: [OpsAlertOut] {
        let live = Set(suggestions.map(\.id))
        return alerts.filter { a in
            guard let s = a.suggestion, !a.acted else { return false }
            return !live.contains(s.id)
        }
    }

    public func load() async {
        do {
            async let live = api.send(API.listRebalanceSuggestions())
            async let raised = api.send(API.listOpsAlerts(openOnly: true, withTransfer: true))
            suggestions = try await live.suggestions
            alerts = (try? await raised.alerts) ?? []
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
        loaded = true
    }

    /// Moves the suggestion (`quantity` for the first move, nil = as suggested).
    @discardableResult
    public func transfer(_ suggestion: SuggestionOut, quantity: Int? = nil) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            let out = try await api.send(API.makeRebalanceTransfer(suggestion, quantity: quantity))
            lastMoved = out.quantity
            suggestions.removeAll { $0.id == suggestion.id }
            return true
        } catch {
            let failure = APIError.from(error)
            if failure.problem?.key == "ops-suggestion-stale" { suggestions.removeAll { $0.id == suggestion.id } }
            problem = failure
            return false
        }
    }

    @discardableResult
    public func transfer(alert: OpsAlertOut) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            let out = try await api.send(API.transferFromOpsAlert(alert.id))
            lastMoved = out.quantity
            if let i = alerts.firstIndex(where: { $0.id == alert.id }) { alerts[i].acted = true }
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// "לא עכשיו": marks the raised alert handled (`POST /v1/ops/alerts/{id}/resolve`), so its
    /// suggestion leaves the list here and on the web. An alert already gone (404) leaves too.
    @discardableResult
    public func dismiss(alert: OpsAlertOut) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            _ = try await api.send(API.resolveOpsAlert(alert.id))
            alerts.removeAll { $0.id == alert.id }
            problem = nil
            return true
        } catch {
            let failure = APIError.from(error)
            if failure.problem?.status == 404 { alerts.removeAll { $0.id == alert.id } }
            problem = failure
            return false
        }
    }
}

/// The supply split: an incoming quantity of one product spread across the stands by forecast
/// minus stock, in bunches, saved as a draft; "apply" adds each share to that day's stock.
@MainActor
@Observable
public final class SupplySplitModel {
    public private(set) var products: [PosCatalogItem] = []
    public private(set) var plans: [SupplyPlanOut] = []
    public private(set) var plan: SupplyPlanOut?
    public private(set) var busy = false
    public var problem: APIError?
    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        do {
            async let catalog = api.send(API.getPosCatalog(branch: nil))
            async let saved = api.send(API.listOpsSupplyPlans())
            products = try await catalog.items
            plans = (try? await saved.plans) ?? []
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    @discardableResult
    public func split(product: UUID, total: Int, bunch: Int, day: LocalDate) async -> Bool {
        guard !busy else { return false }
        guard total > 0 else { return false }
        busy = true
        defer { busy = false }
        do {
            let out = try await api.send(API.splitOpsSupply(SupplyIn(productId: product, day: day, total: total, bunch: max(1, bunch))))
            plan = out
            plans.insert(out, at: 0)
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    @discardableResult
    public func apply(_ target: SupplyPlanOut) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            let out = try await api.send(API.applyOpsSupplyPlan(target.id))
            if plan?.id == out.id { plan = out }
            if let i = plans.firstIndex(where: { $0.id == out.id }) { plans[i] = out }
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    public func show(_ target: SupplyPlanOut?) { plan = target }
}

/// Learned factors (`/v1/ops/factors`): best day/hour/stand, weather and discount effects, the
/// backtest; "ללמוד מחדש" refits now (`chain:manage`).
@MainActor
@Observable
public final class FactorsModel {
    public private(set) var factors: FactorsOut?
    public private(set) var loaded = false
    public private(set) var fitting = false
    public var problem: APIError?
    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        do {
            factors = try await api.send(API.getOpsFactors())
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
        loaded = true
    }

    /// Learns the factors again from the latest days and shows the new result.
    @discardableResult
    public func refit() async -> Bool {
        guard !fitting else { return false }
        fitting = true
        defer { fitting = false }
        do {
            factors = try await api.send(API.fitOpsFactors())
            problem = nil
            loaded = true
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}

/// The rules list with the on/off switch and the main threshold; advanced editing (scope,
/// channels, quiet hours, new rules) stays on the web.
@MainActor
@Observable
public final class RulesModel {
    public private(set) var data: RulesOut?
    public private(set) var saving: Set<UUID> = []
    public var problem: APIError?
    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public var canManage: Bool { data?.canManage ?? false }
    public var rules: [RuleOut] { (data?.rules ?? []).sorted { $0.position < $1.position } }

    public func type(of rule: RuleOut) -> RuleTypeOut? { data?.catalog.first { $0.key == rule.type } }

    public func load() async {
        do {
            data = try await api.send(API.listOpsRules())
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    public func setEnabled(_ rule: RuleOut, _ on: Bool) async {
        await save(rule, RuleLogic.toggled(rule, on: on))
    }

    public func setValue(_ rule: RuleOut, _ param: ParamOut, _ value: Double) async {
        await save(rule, RuleLogic.withValue(rule, param, value))
    }

    private func save(_ rule: RuleOut, _ body: RuleIn) async {
        _ = await update(rule, body)
    }

    // MARK: the full editor (web `/chain/rules`)

    /// Catalogue types a new rule can be made from (the ones this business can run).
    public var addable: [RuleTypeOut] { (data?.catalog ?? []).filter(\.available) }
    public private(set) var busy = false
    /// Stands and employees for a rule limited to some of them (loaded when the editor opens).
    public private(set) var branches: [BranchOut] = []
    public private(set) var workers: [ShopWorkerOut] = []
    public private(set) var preview: OpsPreviewOut?
    public private(set) var lastRun: OpsRunOut?

    /// Saves the whole rule (`PUT`); true when it went through.
    @discardableResult
    public func update(_ rule: RuleOut, _ body: RuleIn) async -> Bool {
        saving.insert(rule.id)
        defer { saving.remove(rule.id) }
        do {
            let out = try await api.send(API.updateOpsRule(rule.id, body))
            replace(out)
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// "כלל חדש": a rule of a catalogue type with its defaults; returns it for the editor.
    @discardableResult
    public func create(_ type: RuleTypeOut) async -> RuleOut? {
        guard !busy else { return nil }
        busy = true
        defer { busy = false }
        do {
            let out = try await api.send(API.createOpsRule(RuleIn(type: type)))
            if var d = data {
                d.rules.append(out)
                data = d
            }
            problem = nil
            return out
        } catch {
            problem = APIError.from(error)
            return nil
        }
    }

    @discardableResult
    public func delete(_ rule: RuleOut) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            _ = try await api.send(API.deleteOpsRule(rule.id))
            if var d = data {
                d.rules.removeAll { $0.id == rule.id }
                data = d
            }
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// "בדיקה על אתמול" for the editor's current state (saved or not).
    public func test(_ body: RuleIn) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        preview = nil
        do {
            preview = try await api.send(API.previewOpsRule(PreviewIn(rule: body)))
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    public func clearPreview() { preview = nil }

    /// "לבדוק עכשיו": one pass of every rule now.
    public func runNow() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            lastRun = try await api.send(API.runOpsRules())
            problem = nil
            await load()
        } catch {
            problem = APIError.from(error)
        }
    }

    /// The pickers for a limited scope; failures leave them empty (the ids field still works).
    public func loadScopeOptions() async {
        if branches.isEmpty { branches = (try? await api.send(API.listShopBranches())) ?? [] }
        if workers.isEmpty { workers = ((try? await api.send(API.listShopWorkers())) ?? []).filter(\.active) }
    }

    private func replace(_ out: RuleOut) {
        if var d = data, let i = d.rules.firstIndex(where: { $0.id == out.id }) {
            d.rules[i] = out
            data = d
        }
    }
}

/// The audit log (`audit:read`): filters by action prefix and range, paged by `next_before`.
@MainActor
@Observable
public final class AuditModel {
    public private(set) var rows: [OpsAuditRowOut] = []
    public private(set) var actions: [String] = []
    public private(set) var nextBefore: Date?
    public private(set) var loading = false
    public var action: String?
    public var range: ExportRange = .week
    public var problem: APIError?
    private let api: APIClient
    private let today: @MainActor () -> LocalDate

    public init(api: APIClient, today: @escaping @MainActor () -> LocalDate = { JerusalemTime.today() }) {
        self.api = api
        self.today = today
    }

    public func load() async {
        loading = true
        defer { loading = false }
        let dates = range.dates(today: today())
        do {
            let out = try await api.send(API.listOpsAudit(action: action, start: dates.start, end: dates.end))
            rows = out.rows
            if actions.isEmpty || action == nil { actions = out.actions }
            nextBefore = out.nextBefore
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    public func loadMore() async {
        guard let before = nextBefore, !loading else { return }
        loading = true
        defer { loading = false }
        let dates = range.dates(today: today())
        do {
            let out = try await api.send(API.listOpsAudit(action: action, start: dates.start, end: dates.end, before: before))
            rows += out.rows
            nextBefore = out.nextBefore
        } catch {
            problem = APIError.from(error)
        }
    }
}

/// Report exports: request one (built in the background), watch its status, share the file.
@MainActor
@Observable
public final class ExportsModel {
    public private(set) var jobs: [ExportJobOut] = []
    public private(set) var busy = false
    public var problem: APIError?
    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public var waiting: Bool { jobs.contains { $0.waiting } }

    public func load() async {
        do {
            jobs = try await api.send(API.listOpsExports()).jobs
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    /// Polls every few seconds while a job is still being built.
    public func watch(every interval: Duration = .seconds(4)) async {
        while !Task.isCancelled {
            if waiting { await load() }
            try? await Task.sleep(for: interval)
        }
    }

    @discardableResult
    public func request(_ body: OpsExportIn) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            let job = try await api.send(API.createOpsExport(body))
            jobs.insert(job, at: 0)
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// The finished file in the private temp folder, for the share sheet.
    public func file(_ job: ExportJobOut) async -> URL? {
        do {
            let file = try await api.download(API.downloadOpsExport(job.id), fallbackName: job.filename ?? "export.\(job.format)")
            return try FileStore.write(file)
        } catch {
            problem = APIError.from(error)
            return nil
        }
    }
}

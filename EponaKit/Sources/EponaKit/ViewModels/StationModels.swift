import Foundation
import Observation

/// What happened to a write: answered, waiting in the encrypted queue, or refused for good.
public enum WriteOutcome<R: Sendable>: Sendable {
    case sent(R)
    case queued
    case refused(APIError)
}

public enum Writes {
    /// Sends a write; with no answer (or a 5xx / 429) it waits in the encrypted offline queue
    /// with its idempotency key, like the web's `sendOrQueue`. A 4xx is the API's answer.
    public static func sendOrQueue<R>(
        _ api: APIClient, _ queue: OfflineQueue, _ endpoint: Endpoint<R>, id: String,
        kind: QueuedWrite.Kind, summary: String = "", afterWaiting: Bool = false
    ) async -> WriteOutcome<R> {
        if afterWaiting, await queue.pendingCount > 0 {
            // The day's end never overtakes the sales kept on this phone (the server would put
            // them on the next business day): they go first, or it waits behind them.
            _ = await queue.flush(using: api)
            if await queue.pendingCount > 0 {
                do {
                    try await queue.enqueue(.from(endpoint, id: id, kind: kind, summary: summary))
                    return .queued
                } catch {
                    return .refused(.network)
                }
            }
        }
        do {
            return .sent(try await api.send(endpoint))
        } catch {
            let failure = APIError.from(error)
            guard failure.isTransient else { return .refused(failure) }
            do {
                try await queue.enqueue(.from(endpoint, id: id, kind: kind, summary: summary))
                return .queued
            } catch {
                return .refused(.network)
            }
        }
    }
}

/// Photos for stall operations (waste, the till, the Z report, receipts): `POST /v1/files`
/// with purpose `stall_photo`. Online only; the screen shows the slot's progress and a retry.
public struct PhotoUploader: Sendable {
    public let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func upload(_ jpeg: Data, purpose: String = "stall_photo") async throws(APIError) -> FileOut {
        try await api.send(API.uploadFile(jpeg, purpose: purpose))
    }
}

/// One photo slot on a form: empty → uploading → done (the file id) / failed (retry).
public struct PhotoSlot: Sendable, Equatable {
    public enum State: Sendable, Equatable {
        case empty, uploading, done(UUID), failed(APIError)
    }

    public var state: State = .empty
    /// The local JPEG, shown at once while it uploads (and kept for a retry).
    public var jpeg: Data?
    /// When the camera took it (EXIF DateTimeOriginal, read on the phone before upload).
    public var takenAt: Date?

    public init() {}

    public var fileID: UUID? {
        if case .done(let id) = state { return id }
        return nil
    }

    public var isUploading: Bool { state == .uploading }
}

/// The employee's own station today (`GET /v1/station`): supplied / sold / left per product,
/// waste and returns with a photo, supply requests and their status, performance, wallet and
/// the leaderboard. The API resolves the worker from the session, never from the request.
@MainActor
@Observable
public final class StationModel {
    public private(set) var station: StationOut?
    public private(set) var requests: [SupplyRequestOut] = []
    public private(set) var performance: PerformanceOut?
    public private(set) var wallet: WalletOut?
    public private(set) var leaderboard: StallLeaderboardOut?
    public private(set) var competitions: [StationCompetitionOut] = []
    /// A colleague handing me the stand (the home's banner).
    public private(set) var incomingHandover: HandoverOut?
    /// "My goal today" (`GET /v1/station/goal`); nil when nothing applies.
    public private(set) var goal: DailyGoalOut?
    /// Pre-orders to hand over today at my stands (`GET /v1/station/preorders`).
    public private(set) var preorders: [StationPreorderOut] = []
    /// The order whose "נאסף" is on its way.
    public private(set) var collecting: UUID?
    /// "נרשם שההזמנה נאספה", for a short confirmation.
    public var collectedNotice = false
    public private(set) var loading = false
    public private(set) var busy = false
    public private(set) var queuedWrites = 0
    public var problem: APIError?
    public var period: StallPeriod = .week
    public var walletPeriod: StallPeriod = .week

    private let api: APIClient
    private let queue: OfflineQueue
    private let uploader: PhotoUploader

    public init(api: APIClient, queue: OfflineQueue) {
        self.api = api
        self.queue = queue
        self.uploader = PhotoUploader(api: api)
    }

    public var products: [StationProductOut] { station?.products ?? [] }
    public var openRequests: [SupplyRequestOut] {
        requests.filter { [.pending, .approved, .partial].contains($0.state) && $0.receivedAt == nil }
    }

    public func load() async {
        loading = true
        defer { loading = false }
        _ = await queue.flush(using: api)
        queuedWrites = await queue.pendingCount
        do {
            station = try await api.send(API.getMyStation())
            requests = try await api.send(API.listMySupplyRequests())
            problem = nil
            let pending = (try? await api.send(API.listPendingHandovers(branch: station?.branchId))) ?? []
            incomingHandover = HandoverMath.split(pending, me: station?.workerId).incoming
        } catch {
            problem = APIError.from(error)
        }
        await loadGoal()
        await loadPreorders()
    }

    /// Quietly, while the station is open: the stock list (left/sold/supplied) follows sales and
    /// transfers made elsewhere; no answer keeps it as it was, never an error.
    /// Reports kept offline go out here too, so they never wait for the next time it's opened.
    public func refreshStation() async {
        if await queue.pendingCount > 0 { _ = await queue.flush(using: api) }
        queuedWrites = await queue.pendingCount
        if let out = try? await api.send(API.getMyStation()) {
            station = out
            if problem == .network { problem = nil }
        }
    }

    /// Quietly: no goal, or no answer, keeps the card as it was.
    public func loadGoal() async {
        if let out = try? await api.send(API.getStationGoal()) { goal = out.goal }
    }

    /// Quietly empty when the business has no pre-orders (or the call isn't allowed).
    public func loadPreorders() async {
        if let out = try? await api.send(API.listMyPreorders()) { preorders = out.orders }
    }

    /// Waiting first, by pickup time; collected ones after.
    public var preordersToHand: [StationPreorderOut] {
        preorders.sorted { a, b in
            if a.collected != b.collected { return !a.collected }
            return (a.windowStart ?? 0, a.number) < (b.windowStart ?? 0, b.number)
        }
    }

    public var preordersWaiting: Int { preorders.filter { !$0.collected }.count }

    /// "נאסף": once only on the server; the list comes back fresh. Never a POS sale.
    @discardableResult
    public func collect(_ order: StationPreorderOut) async -> Bool {
        guard collecting == nil, !order.collected else { return false }
        collecting = order.orderId
        defer { collecting = nil }
        do {
            preorders = try await api.send(API.collectMyPreorder(order.orderId)).orders
            collectedNotice = true
            problem = nil
            station = (try? await api.send(API.getMyStation())) ?? station
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    public func loadMe() async {
        do {
            async let perf = api.send(API.getMyPerformance())
            async let board = api.send(API.getStationLeaderboard(period: period))
            performance = try await perf
            leaderboard = try await board
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
        await loadCompetitions()
    }

    /// The wallet: today's takings, and the estimate for `walletPeriod`. A slower answer for the
    /// period picked before never replaces the one on screen.
    public func loadWallet() async {
        let asked = walletPeriod
        do {
            let out = try await api.send(API.getMyWallet(period: asked))
            guard asked == walletPeriod else { return }
            wallet = out
            problem = nil
        } catch {
            guard asked == walletPeriod else { return }
            problem = APIError.from(error)
        }
    }

    /// The competitions I'm in (`/v1/station/competitions`); quietly empty when none or not
    /// allowed, like the web's card.
    public func loadCompetitions() async {
        if let list = try? await api.send(API.listMyCompetitions()) { competitions = list }
    }

    public enum StockKind: Sendable { case waste, returned }

    /// Waste (reason required) or a return, with an optional photo. The photo uploads first
    /// (online); the line itself is queued when there's no answer.
    @discardableResult
    public func record(
        _ kind: StockKind, product: UUID, quantity: Int, reason: String?, note: String?, photo: Data?
    ) async -> Bool {
        guard quantity > 0, !busy else { return false }
        busy = true
        defer { busy = false }
        var photoID: UUID?
        if let photo {
            do {
                photoID = try await uploader.upload(photo).id
            } catch {
                problem = error
                return false
            }
        }
        let key = ClientUUID.make(kind == .waste ? "waste" : "return")
        let body = StockLineIn(
            productId: product, quantity: quantity, reason: reason?.isEmpty == true ? nil : reason,
            note: note?.isEmpty == true ? nil : note, photoId: photoID, clientUuid: key)
        let endpoint = kind == .waste ? API.recordMyWaste(body) : API.recordMyReturn(body)
        switch await Writes.sendOrQueue(api, queue, endpoint, id: key, kind: .station, summary: "\(quantity)") {
        case .sent(let out):
            station = out
            problem = nil
            return true
        case .queued:
            queuedWrites = await queue.pendingCount
            return true
        case .refused(let error):
            problem = error
            return false
        }
    }

    /// Asks the managers for more stock (pushed to everyone with `supply:manage` at the branch).
    @discardableResult
    public func requestSupply(product: UUID, quantity: Int, note: String?) async -> Bool {
        guard quantity > 0, !busy else { return false }
        busy = true
        defer { busy = false }
        let key = ClientUUID.make("supply")
        let endpoint = API.requestSupply(SupplyRequestIn(productId: product, quantity: quantity, note: note?.isEmpty == true ? nil : note, clientUuid: key))
        switch await Writes.sendOrQueue(api, queue, endpoint, id: key, kind: .supply, summary: "\(quantity)") {
        case .sent(let out):
            requests.insert(out, at: 0)
            return true
        case .queued:
            queuedWrites = await queue.pendingCount
            return true
        case .refused(let error):
            problem = error
            return false
        }
    }

    /// The approved units arrived: they go on the station as `received`.
    public func confirmReceived(_ request: SupplyRequestOut, quantity: Int? = nil) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let out = try await api.send(API.confirmSupplyReceived(request.id, SupplyReceivedIn(quantity: quantity)))
            replace(out)
            // No answer keeps the station on screen: the stock follows on the next refresh.
            station = (try? await api.send(API.getMyStation())) ?? station
        } catch {
            problem = APIError.from(error)
        }
    }

    public func cancel(_ request: SupplyRequestOut) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            replace(try await api.send(API.cancelSupplyRequest(request.id)))
        } catch {
            problem = APIError.from(error)
        }
    }

    private func replace(_ r: SupplyRequestOut) {
        if let i = requests.firstIndex(where: { $0.id == r.id }) { requests[i] = r } else { requests.insert(r, at: 0) }
    }
}

/// Close my day (סגירת קופה): products left pre-filled with what the ledger expects, money per
/// method, the till and Z-report photos, expenses with receipts, then the server's result with
/// the gaps. The preview mirrors `stall_ops/logic.py::close_station`; the API decides.
@MainActor
@Observable
public final class CloseDayModel {
    public struct ExpenseDraft: Sendable, Equatable, Identifiable {
        public let id: String
        public var amountAgorot: Int
        public var category: String
        public var note: String
        public var receipt = PhotoSlot()

        public init(amountAgorot: Int, category: String, note: String = "", id: String = ClientUUID.make("expense")) {
            self.id = id
            self.amountAgorot = amountAgorot
            self.category = category
            self.note = note
        }
    }

    public enum Phase: Sendable, Equatable {
        case editing, submitting
        /// The server's frozen close.
        case done(CloseOut)
        /// No answer: the close waits in the encrypted queue (same `client_uuid` on replay).
        case queued
    }

    public enum PhotoKind: Sendable { case till, zReport }

    public var lines: [CloseCountLine]
    /// What was typed per method; nothing typed = no value (`amounts` says what that means).
    public var reported: [CloseMethod: Int] = [:]
    public var expenses: [ExpenseDraft] = []
    public var note = ""
    public var till = PhotoSlot()
    public var zReport = PhotoSlot()
    /// "צלם את הקופה" (optional): the photo, the server's count, and whether it is on its way.
    public private(set) var cashPhoto: Data?
    public private(set) var cashCount: CashCountOut?
    public private(set) var countingCash = false
    public var cashProblem: APIError?
    public private(set) var phase: Phase = .editing
    public var problem: APIError?

    public private(set) var station: StationOut
    /// One key for this close, kept across retries and the offline replay.
    public let clientUUID: String
    private let api: APIClient
    private let queue: OfflineQueue
    private let uploader: PhotoUploader
    private let locale: AppLocale

    public init(station: StationOut, api: APIClient, queue: OfflineQueue, locale: AppLocale, clientUUID: String = ClientUUID.make("close")) {
        self.station = station
        self.locale = locale
        self.api = api
        self.queue = queue
        self.uploader = PhotoUploader(api: api)
        self.clientUUID = clientUUID
        lines = station.products.map {
            CloseCountLine(productId: $0.productId, name: $0.name(locale: locale.rawValue), expected: $0.expected)
        }
    }

    /// The same open day at the same stand: what was counted and typed here still holds.
    public func continues(_ now: StationOut) -> Bool {
        guard now.day == station.day, now.branchId == station.branchId else { return false }
        switch phase {
        case .editing, .submitting, .queued: return !now.isClosed || phase != .editing
        // Closed from here, and reopened by a manager since: start over.
        case .done: return now.isClosed
        }
    }

    /// Sales, stock or expenses since the form was opened: what is expected moves, and a count
    /// nobody touched moves with it; a count that was changed by hand stays.
    public func follow(_ now: StationOut) {
        if phase == .queued, now.isClosed, let close = now.close {
            // The close that waited on the phone went through.
            station = now
            phase = .done(close)
            return
        }
        guard phase == .editing, now != station else { return }
        station = now
        lines = now.products.map { p in
            var line = CloseCountLine(productId: p.productId, name: p.name(locale: locale.rawValue), expected: p.expected)
            if let old = lines.first(where: { $0.productId == p.productId }), old.counted != old.expected { line.counted = old.counted }
            return line
        }
    }

    /// The close that waited was refused when it went out (the day changed, a manager closed it):
    /// back to the form with the reason, everything typed still there.
    public func checkQueued() async {
        guard phase == .queued, let refused = await queue.refused.first(where: { $0.id == clientUUID }) else { return }
        try? await queue.dismiss(clientUUID)
        phase = .editing
        problem = .problem(Problem(type: "urn:epona:problem:\(refused.failure ?? "invalid")", title: "", status: 409))
    }

    /// A photo is on this form but not on the server: closing now goes without it.
    public var photosFailed: Bool {
        ([till, zReport] + expenses.map(\.receipt)).contains {
            if case .failed = $0.state { return true }
            return false
        }
    }

    // MARK: preview

    public var missingUnits: Int { CloseMath.missingTotal(lines) }
    public var shortages: [CloseCountLine] { CloseMath.shortages(lines) }
    /// Expenses already recorded today plus the ones on this form, all paid from the till.
    public var expensesAgorot: Int {
        station.expenses.reduce(0) { $0 + $1.amountAgorot } + expenses.reduce(0) { $0 + $1.amountAgorot }
    }
    public var expected: [CloseMethod: Int] {
        CloseMath.expected(sales: station.byMethod, floatAgorot: station.openingFloatAgorot, expensesAgorot: expensesAgorot)
    }
    /// What the close reports: blank cash is 0, blank Bit / PayBox / card is as recorded.
    public var amounts: [CloseMethod: Int] { CloseMath.amounts(typed: reported, expected: expected) }
    public var gaps: [CloseMethod: Int] { CloseMath.gaps(expected: expected, reported: amounts) }
    /// Cash is expected and nobody counted it yet.
    public var cashUntyped: Bool { reported[.cash] == nil && (expected[.cash] ?? 0) > 0 }
    /// The methods the screen asks about: the card only on a day that has card money.
    public var methods: [CloseMethod] { CloseMethod.allCases.filter { $0 != .card || (expected[.card] ?? 0) > 0 } }

    public var uploading: Bool {
        till.isUploading || zReport.isUploading || countingCash || expenses.contains { $0.receipt.isUploading }
    }

    /// Expenses typed on this form, not saved yet (the cash count subtracts them too).
    public var pendingExpensesAgorot: Int { expenses.reduce(0) { $0 + $1.amountAgorot } }

    // MARK: cash counted from a photo

    /// Uploads the photo (`stall_photo`) and asks the server to count it against the cash
    /// expected now. Online only; the close keeps the count with `cash_count_id`.
    public func countCash(jpeg: Data) async {
        guard !countingCash else { return }
        cashPhoto = jpeg
        cashCount = nil
        cashProblem = nil
        countingCash = true
        defer { countingCash = false }
        do {
            let file = try await uploader.upload(jpeg)
            cashCount = try await api.send(API.countMyCash(CashCountIn(
                photoId: file.id, branchId: station.branchId, pendingExpensesAgorot: pendingExpensesAgorot)))
        } catch {
            cashProblem = APIError.from(error)
        }
    }

    /// "השתמש בסכום": the counted total goes into the cash field (still editable).
    @discardableResult
    public func useCashCount() -> Int? {
        guard let count = cashCount else { return nil }
        reported[.cash] = count.totalAgorot
        return count.totalAgorot
    }

    public func setCount(_ product: UUID, _ counted: Int) {
        guard let i = lines.firstIndex(where: { $0.productId == product }) else { return }
        lines[i].counted = max(0, counted)
    }

    // MARK: photos

    public func attach(_ kind: PhotoKind, jpeg: Data, takenAt: Date?) async {
        var slot = PhotoSlot()
        slot.jpeg = jpeg
        slot.takenAt = takenAt
        slot.state = .uploading
        set(kind, slot)
        slot.state = await upload(jpeg)
        // A newer photo was taken meanwhile: this answer isn't its.
        guard (kind == .till ? till : zReport).jpeg == jpeg else { return }
        set(kind, slot)
    }

    public func retry(_ kind: PhotoKind) async {
        var slot = kind == .till ? till : zReport
        guard let jpeg = slot.jpeg else { return }
        slot.state = .uploading
        set(kind, slot)
        slot.state = await upload(jpeg)
        // A newer photo was taken meanwhile: this answer isn't its.
        guard (kind == .till ? till : zReport).jpeg == jpeg else { return }
        set(kind, slot)
    }

    public func attachReceipt(_ expense: String, jpeg: Data) async {
        guard let i = expenses.firstIndex(where: { $0.id == expense }) else { return }
        expenses[i].receipt.jpeg = jpeg
        expenses[i].receipt.state = .uploading
        let state = await upload(jpeg)
        if let j = expenses.firstIndex(where: { $0.id == expense }), expenses[j].receipt.jpeg == jpeg { expenses[j].receipt.state = state }
    }

    private func set(_ kind: PhotoKind, _ slot: PhotoSlot) {
        switch kind {
        case .till: till = slot
        case .zReport: zReport = slot
        }
    }

    private func upload(_ jpeg: Data) async -> PhotoSlot.State {
        do {
            return .done(try await uploader.upload(jpeg).id)
        } catch {
            return .failed(error)
        }
    }

    // MARK: submit

    public var body: CloseIn {
        CloseIn(
            clientUuid: clientUUID,
            counts: lines.map { CloseCountIn(productId: $0.productId, counted: $0.counted) },
            reported: CloseReportedIn(amounts),
            expenses: expenses.map {
                ExpenseIn(amountAgorot: $0.amountAgorot, category: $0.category, note: $0.note.isEmpty ? nil : $0.note,
                          photoId: $0.receipt.fileID, clientUuid: $0.id)
            },
            tillPhotoId: till.fileID, zPhotoId: zReport.fileID, photoExifAt: till.takenAt,
            note: note.isEmpty ? nil : note,
            cashCountId: cashCount?.id)
    }

    public func submit() async {
        guard phase == .editing, !uploading else { return }
        phase = .submitting
        problem = nil
        switch await Writes.sendOrQueue(api, queue, API.closeMyDay(body), id: clientUUID, kind: .close, summary: "close", afterWaiting: true) {
        case .sent(let close):
            phase = .done(close)
        case .queued:
            phase = .queued
        case .refused(let error):
            problem = error
            phase = .editing
        }
    }
}

/// "בקשת מלאי" (`/v1/station/restock`): pick several products and quantities, send once. The
/// server decides where each comes from; the result lists the stand transfers and the outside part.
/// Mirrors the web's `components/stall-ops/Restock.tsx` (quantities 0…1000, at most 40 lines).
@MainActor
@Observable
public final class RestockModel {
    public nonisolated static let maxQuantity = 1000
    public nonisolated static let maxLines = 40

    public private(set) var options: RestockOut?
    public private(set) var result: RestockResultOut?
    public private(set) var loading = false
    public private(set) var sending = false
    /// Saved offline; it goes out with the queue.
    public private(set) var queued = false
    public var problem: APIError?
    public var note = ""
    public private(set) var quantities: [UUID: Int] = [:]

    private let api: APIClient
    private let queue: OfflineQueue
    private let branch: UUID?
    /// One key per request being built, so a retry after a dropped answer never asks twice.
    private var clientUUID = ClientUUID.make("restock")

    public init(api: APIClient, queue: OfflineQueue, branch: UUID? = nil) {
        self.api = api
        self.queue = queue
        self.branch = branch
    }

    public func load() async {
        loading = true
        defer { loading = false }
        do {
            options = try await api.send(API.getRestockOptions(branch: branch))
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    public func quantity(_ product: UUID) -> Int { quantities[product] ?? 0 }

    public func change(_ product: UUID, by delta: Int) {
        set(product, quantity(product) + delta)
    }

    public func set(_ product: UUID, _ value: Int) {
        let clamped = Self.clamp(value)
        if clamped == 0 {
            quantities[product] = nil
        } else if quantities[product] != nil || quantities.count < Self.maxLines {
            quantities[product] = clamped
        }
    }

    public nonisolated static func clamp(_ value: Int) -> Int { max(0, min(maxQuantity, value)) }

    /// The site's order: what ran out today, then what's left (least first), then the rest.
    public nonisolated static func ordered(_ rows: [RestockProductOut]) -> [RestockProductOut] {
        func group(_ r: RestockProductOut) -> Int { r.held <= 0 && r.soldToday > 0 ? 0 : r.held > 0 ? 1 : 2 }
        return rows.enumerated().sorted { a, b in
            let (x, y) = (group(a.element), group(b.element))
            if x != y { return x < y }
            if x == 1, a.element.held != b.element.held { return a.element.held < b.element.held }
            return a.offset < b.offset
        }.map(\.element)
    }

    /// The lines to send, in the list's order.
    public var lines: [RestockLineIn] {
        (options?.products ?? []).compactMap { p in
            quantities[p.productId].map { RestockLineIn(productId: p.productId, quantity: $0) }
        }
    }

    public var units: Int { quantities.values.reduce(0, +) }
    public var canSend: Bool { !lines.isEmpty && !sending && result == nil && !queued }

    @discardableResult
    public func send() async -> Bool {
        guard !sending else { return false }
        guard canSend else { return false }
        sending = true
        defer { sending = false }
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = RestockIn(lines: lines, clientUuid: clientUUID, branchId: options?.branchId ?? branch,
                             note: trimmed.isEmpty ? nil : String(trimmed.prefix(300)))
        switch await Writes.sendOrQueue(api, queue, API.requestRestock(body), id: clientUUID, kind: .supply, summary: "\(units)") {
        case .sent(let out):
            result = out
            problem = nil
            return true
        case .queued:
            queued = true
            return true
        case .refused(let error):
            problem = error
            return false
        }
    }

    /// Start a new request after one was sent.
    public func reset() {
        quantities = [:]
        note = ""
        result = nil
        queued = false
        clientUUID = ClientUUID.make("restock")
    }
}

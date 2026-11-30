import Foundation
import Observation

// View models for the employee tools (voice and photo sale, daily goals), the owner insights
// (supplier order, accountant report, voice summary) and customer reach (stand QR cards,
// pre-orders). Every write is the person's own tap; nothing here records a sale.

// MARK: voice sale

/// "מכירה בקול": the sentence (dictated on the phone or typed) → `POST /v1/pos/voice-sale` →
/// proposed lines the seller adds to the cart with a tap.
@MainActor
@Observable
public final class VoiceSaleModel {
    public var text = ""
    public private(set) var result: VoiceSaleOut?
    public private(set) var busy = false
    public var problem: APIError?

    private let api: APIClient
    private let branch: UUID?
    private let worker: String?

    public init(api: APIClient, branch: UUID?, worker: String?) {
        self.api = api
        self.branch = branch
        self.worker = worker
    }

    public var canUnderstand: Bool {
        !busy && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Typing again throws the old reading away.
    public func edited() { result = nil }

    public func understand() async {
        let sentence = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sentence.isEmpty, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            result = try await api.send(API.parseVoiceSale(VoiceSaleIn(text: sentence, branchId: branch), worker: worker))
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }
}

// MARK: photo sale

/// "זיהוי בתמונה": the photo (`stall_photo`) → `POST /v1/pos/photo-sale` → up to three
/// products; only a tap adds one.
@MainActor
@Observable
public final class PhotoSaleModel {
    public enum Phase: Sendable, Equatable { case idle, uploading, working, done }

    public private(set) var phase: Phase = .idle
    public private(set) var photo: Data?
    public private(set) var candidates: [PhotoCandidate] = []
    public var problem: APIError?

    private let api: APIClient
    private let branch: UUID?
    private let worker: String?

    public init(api: APIClient, branch: UUID?, worker: String?) {
        self.api = api
        self.branch = branch
        self.worker = worker
    }

    public var working: Bool { phase == .uploading || phase == .working }

    public func identify(jpeg: Data) async {
        guard !working else { return }
        photo = jpeg
        candidates = []
        problem = nil
        phase = .uploading
        do {
            let file = try await api.send(API.uploadFile(jpeg, purpose: "stall_photo"))
            phase = .working
            candidates = try await api.send(API.identifyPhotoSale(PhotoSaleIn(fileId: file.id, branchId: branch), worker: worker)).candidates
        } catch {
            problem = APIError.from(error)
        }
        phase = .done
    }
}

// MARK: the owner's daily goals

@MainActor
@Observable
public final class GoalSettingsModel {
    public enum Who: String, Sendable, Hashable, CaseIterable { case worker, stand }

    public private(set) var goals: [DailyGoalSettingOut] = []
    public private(set) var workers: [ShopWorkerOut] = []
    public private(set) var stands: [BranchOut] = []
    public private(set) var loading = false
    public private(set) var busy = false
    public var problem: APIError?
    /// "היעד נשמר" / "היעד הוסר".
    public var notice: String?

    // The form.
    public var who: Who = .worker
    public var target: UUID?
    public var metric: GoalMetric = .units
    public var amount = ""
    public var reward = ""

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        loading = goals.isEmpty
        defer { loading = false }
        do {
            goals = try await api.send(API.listDailyGoals())
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
        if let list = try? await api.send(API.listShopWorkers()) { workers = list.filter { $0.active && $0.archived != true } }
        if let list = try? await api.send(API.listShopBranches()) {
            stands = list.filter { ($0.active ?? true) && $0.archivedAt == nil }
        }
    }

    /// The typed goal: units as a whole number, sales in agorot; nil when not a positive value.
    public var value: Int? {
        let text = amount.trimmingCharacters(in: .whitespacesAndNewlines)
        let v = metric == .sales ? Money.parse(text) : Int(text)
        guard let v, v > 0, v <= 100_000_000 else { return nil }
        return v
    }

    public var canSave: Bool { target != nil && value != nil && !busy }

    public func edit(_ goal: DailyGoalSettingOut) {
        who = goal.workerId != nil ? .worker : .stand
        target = goal.workerId ?? goal.branchId
        metric = goal.metric == .sales ? .sales : .units
        amount = goal.metric == .sales ? CashCountRules.shekelsText(goal.target) : String(goal.target)
        reward = goal.reward ?? ""
    }

    @discardableResult
    public func save() async -> Bool {
        guard let target, let value, !busy else { return false }
        busy = true
        defer { busy = false }
        let body = who == .worker
            ? DailyGoalIn(worker: target, metric: metric, target: value, reward: reward)
            : DailyGoalIn(branch: target, metric: metric, target: value, reward: reward)
        do {
            let saved = try await api.send(API.setDailyGoal(body))
            goals.removeAll { $0.id == saved.id }
            goals.insert(saved, at: 0)
            amount = ""
            reward = ""
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    @discardableResult
    public func remove(_ goal: DailyGoalSettingOut) async -> Bool {
        do {
            _ = try await api.send(API.deleteDailyGoal(goal.id))
            goals.removeAll { $0.id == goal.id }
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}

// MARK: the weekly supplier order

/// "הזמנה שבועית מהספק": next week's order (editable quantities), the supplier's name and phone,
/// and the WhatsApp message built on the phone from the edited list (Epona sends nothing).
@MainActor
@Observable
public final class SupplierOrderModel {
    public private(set) var order: SupplierOrderOut?
    public var edits: [UUID: Int] = [:]
    public var supplierName = ""
    public var supplierPhone = ""
    public private(set) var saving = false
    public var problem: APIError?
    public var supplierSaved = false

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        do {
            let out = try await api.send(API.getSupplierOrder())
            order = out
            supplierName = out.supplier.name ?? ""
            supplierPhone = out.supplier.phone.map { Bidi.strip(PhoneText.format($0)) } ?? ""
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    public var quantities: [UUID: Int] {
        SupplierOrderText.quantities(order?.lines ?? [], edits: edits)
    }

    public func quantity(_ product: UUID) -> Int { quantities[product] ?? 0 }

    public func setQuantity(_ product: UUID, _ value: Int) { edits[product] = max(0, min(100_000, value)) }

    public var totalUnits: Int { SupplierOrderText.total(quantities) }

    @discardableResult
    public func saveSupplier() async -> Bool {
        guard !saving else { return false }
        saving = true
        defer { saving = false }
        do {
            let saved = try await api.send(API.setOrderSupplier(OrderSupplierIn(name: supplierName, phone: supplierPhone)))
            supplierName = saved.name ?? ""
            supplierPhone = saved.phone.map { Bidi.strip(PhoneText.format($0)) } ?? ""
            if let o = order {
                order = SupplierOrderOut(
                    business: o.business, confidence: o.confidence, end: o.end, lines: o.lines, start: o.start,
                    supplier: saved, unitEn: o.unitEn, unitHe: o.unitHe, units: o.units)
            }
            supplierSaved = true
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}

// MARK: the weekly accountant report

@MainActor
@Observable
public final class AccountantModel {
    public private(set) var report: AccountantOut?
    public var email = ""
    public private(set) var busy = false
    public var problem: APIError?
    public enum Notice: Sendable, Equatable { case saved, cleared, sending }
    public var notice: Notice?

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        do {
            let out = try await api.send(API.getAccountantReport())
            report = out
            email = out.email ?? ""
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    /// Saves the typed email; `clear` (or an empty field) stops the weekly emails.
    @discardableResult
    public func save(clear: Bool = false) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            let out = try await api.send(API.setAccountantEmail(AccountantIn(email: clear ? nil : email)))
            report = out
            email = out.email ?? ""
            notice = out.email == nil ? .cleared : .saved
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// "שלח את השבוע שעבר עכשיו" (409 `accountant-email-missing` without an email).
    @discardableResult
    public func sendNow() async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            report = try await api.send(API.sendAccountantReport())
            notice = .sending
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// The last report's file (xlsx) in the private temp folder, for QuickLook / the share sheet.
    public func file() async -> URL? {
        guard let last = report?.last, AccountantStatus(last.status) == .done else { return nil }
        do {
            let f = try await api.download(API.downloadOpsExport(last.jobId), fallbackName: last.filename ?? "accountant-week.xlsx")
            return try FileStore.write(f)
        } catch {
            problem = APIError.from(error)
            return nil
        }
    }
}

// MARK: the evening voice summary

@MainActor
@Observable
public final class DayVoiceModel {
    public var day: LocalDate
    public private(set) var summary: DayVoiceOut?
    public private(set) var loading = false
    public var problem: APIError?

    private let api: APIClient

    public init(api: APIClient, day: LocalDate = JerusalemTime.today()) {
        self.api = api
        self.day = day
    }

    public func load() async {
        loading = true
        defer { loading = false }
        do {
            summary = try await api.send(API.getDayVoice(day: day))
            problem = nil
        } catch {
            summary = nil
            problem = APIError.from(error)
        }
    }
}

// MARK: "loved it?" QR per stand

@MainActor
@Observable
public final class StandReachModel {
    public private(set) var reach: StandsReachOut?
    public private(set) var making: UUID?
    public var problem: APIError?
    /// "נוצר קישור חדש" after a rotate.
    public var rotated = false

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        do {
            reach = try await api.send(API.listStandReach())
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    /// Makes the stand's card link, or (`rotate`) retires the old one.
    @discardableResult
    public func makeLink(_ stand: StandReachOut, rotate: Bool = false) async -> StandReachOut? {
        guard making == nil else { return nil }
        making = stand.branchId
        defer { making = nil }
        do {
            let out = try await api.send(API.makeStandLoveLink(stand.branchId, rotate: rotate))
            if let r = reach {
                reach = StandsReachOut(
                    broadcastsOn: r.broadcastsOn, business: r.business, logoUrl: r.logoUrl,
                    stands: r.stands.map { $0.branchId == out.branchId ? out : $0 })
            }
            rotated = rotate
            problem = nil
            return out
        } catch {
            problem = APIError.from(error)
            return nil
        }
    }
}

// MARK: pre-orders

@MainActor
@Observable
public final class PreordersModel {
    public private(set) var list: PreordersOut?
    public private(set) var detail: [UUID: PreorderOut] = [:]
    public private(set) var stands: [BranchOut] = []
    public private(set) var products: [ShopProductCreatedOut] = []
    public private(set) var busy = false
    public private(set) var collecting: UUID?
    public var problem: APIError?

    private let api: APIClient

    public init(api: APIClient) { self.api = api }

    public func load() async {
        do {
            list = try await api.send(API.listPreorders())
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    public func open(_ campaign: UUID) async {
        do {
            detail[campaign] = try await api.send(API.getPreorder(campaign))
            problem = nil
        } catch {
            problem = APIError.from(error)
        }
    }

    /// The stands and products for the setup form.
    public func loadSetup() async {
        if let b = try? await api.send(API.listShopBranches()) {
            stands = b.filter { ($0.active ?? true) && $0.archivedAt == nil }
        }
        if let p = try? await api.send(API.listShopProducts()) { products = p.filter { !$0.archived } }
    }

    /// Opens (no `campaign`) or edits a campaign; the list reloads after.
    @discardableResult
    public func save(_ body: PreorderIn, campaign: UUID? = nil) async -> PreorderOut? {
        guard !busy else { return nil }
        busy = true
        defer { busy = false }
        do {
            let out = try await api.send(campaign.map { API.updatePreorder($0, body) } ?? API.createPreorder(body))
            detail[out.id] = out
            problem = nil
            await load()
            return out
        } catch {
            problem = APIError.from(error)
            return nil
        }
    }

    @discardableResult
    public func setOpen(_ campaign: UUID, open: Bool) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            detail[campaign] = try await api.send(API.setPreorderStatus(campaign, open: open))
            problem = nil
            await load()
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }

    /// "סימון שנאסף" from the office (once only on the server; no station ledger rows).
    @discardableResult
    public func collect(_ order: PreorderOrderOut) async -> Bool {
        guard collecting == nil, order.collectedAt == nil else { return false }
        collecting = order.orderId
        defer { collecting = nil }
        do {
            let out = try await api.send(API.collectPreorder(order.orderId, branch: order.branchId))
            detail[out.id] = out
            problem = nil
            return true
        } catch {
            problem = APIError.from(error)
            return false
        }
    }
}
